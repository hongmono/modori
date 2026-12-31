"""Isolated, offline acceptance test with real worker processes and a throwaway key.
Substitute the release origin and public key only in a temporary source copy.
"""
import hashlib
import json
import os
import platform
from pathlib import Path
from http.client import HTTPConnection
import runpy
import shutil
import socket
import sqlite3
import subprocess
import tempfile
import time
import base64

repo = Path(__file__).resolve().parents[1]
signer = runpy.run_path(str(repo/"scripts/sign-hub-update.py"))
kit = runpy.run_path(str(repo/"scripts/test-public-release.py"))


def test(base):
    project = base/"src"
    shutil.copytree(repo/"crates", project/"crates", ignore=shutil.ignore_patterns("target"))
    shutil.copytree(repo/"app/assets/character", project/"app/assets/character")
    shutil.copytree(repo/"skills", project/"skills")
    shutil.copytree(repo/"docs", project/"docs")
    shutil.copytree(repo/"hub/examples", project/"hub/examples")
    for f in ("Cargo.toml", "Cargo.lock", "branding.json"):
        shutil.copy(repo/f,project/f)
    private = subprocess.check_output(["openssl","genpkey","-algorithm","ED25519"])
    public = base64.b64encode(subprocess.check_output(["openssl","pkey","-pubout","-outform","DER"],input=private)[-32:]).decode()
    module=project/"crates/modori-hub/src/update.rs"
    src=module.read_text()
    brand=json.loads((project/"branding.json").read_text())
    brand.update(hubReleases="example/hub",hubUpdateKey=public)
    (project/"branding.json").write_text(json.dumps(brand))
    src=src[:src.index("async fn download(")]+'''
async fn download(path:&str, limit:usize)->Result<Vec<u8>>{
    sleep(POLL).await;
    let data=fs::read(home()?.join("release").join(path.rsplit('/').next().unwrap()))?;
    ensure!(data.len()<=limit);
    Ok(data)
}
'''+src[src.index("async fn latest("):]
    module.write_text(src)
    release=base/"release"
    release.mkdir()
    asset=brand["slug"]+"-macos"+("-arm64" if platform.machine() in ("arm64","aarch64") else "-x64")
    binary=base/"installed"
    for v,dest in [("1.0.0",binary),("1.1.0",release/asset)]:
        kit["set_hub_version"](project,v)
        env=dict(os.environ,CARGO_TARGET_DIR=str(base/"target"),CARGO_PROFILE_DEV_DEBUG="0")
        subprocess.run(["cargo","build","--offline","--locked","-q","-p","modori-hub","--features","test-serve"],cwd=project,env=env,check=True)
        shutil.copy(base/"target/debug/modori",dest)
    def publish(v):
        for name in signer["ASSETS"]:
            if name!=asset: (release/name).write_bytes(b"unused")
        (release/"SHA256SUMS").write_text("".join(hashlib.sha256((release/name).read_bytes()).hexdigest()+"  "+name+"\n" for name in signer["ASSETS"]))
        data=signer["manifest"]("v"+v,release)
        (release/"hub-update.json").write_bytes(signer["sign"](data,private,public))
    publish("1.1.0")
    digest=lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
    asset_hash=digest(release/asset)
    with socket.socket() as sock:
        sock.bind(("127.0.0.1",0))
        port=sock.getsockname()[1]
    state=base/"data"
    env=dict(HOME=str(base),MODORI_HOME=str(state),MODORI_PORT=str(port),MODORI_OWNER="owner@test.invalid",
             MODORI_ENGINE="external",MODORI_UPDATES="1",PATH="/usr/bin:/bin")
    plan=base/"jobs.json"
    plan.write_text(json.dumps([
        dict(id="mock-watch",argv=["/bin/sleep","240"],env={},cwd=str(base)),
        dict(id="mock-timer",argv=["/bin/echo","fixture"],stdout=str(base/"calls"),env={},cwd=str(base),interval=600)
    ]))
    plan.chmod(0o600)
    (state/"state").mkdir(parents=True)
    env["MODORI_SUPERVISOR"]=str(plan)
    def call(body=None,path="hub-update",code=200):
        conn=HTTPConnection("127.0.0.1",port,timeout=2)
        try:
            conn.request("GET" if body is None else "POST","/v1/"+path,json.dumps(body) if body else None,
                         {"Tailscale-User-Login":"owner@test.invalid","X-Modori-App":"1"})
            res=conn.getresponse()
            assert res.status==code,(res.status,code)
            return json.loads(res.read())
        finally: conn.close()
    # A request that is not complete yet counts as work.
    def busy():
        work=socket.create_connection(("127.0.0.1",port))
        work.sendall(b"POST /v1/rooms/chat/send HTTP/1.1\r\nHost: 127.0.0.1\r\nTailscale-User-Login: owner@test.invalid\r\n"
                     b"X-Modori-App: 1\r\nContent-Length: 100\r\n\r\n{")
        time.sleep(.3)
        return work
    def wait(phase):
        for _ in range(180):
            try:
                result=call()
                if result["phase"]==phase: return result
            except (OSError,ConnectionError): pass
            time.sleep(.1)
        raise AssertionError(phase)
    # What the assistant runs must be the version that is running, not the one first installed.
    def command(expected):
        assert digest(state/"bin"/brand["slug"])==expected
    def start():
        return subprocess.Popen([binary,"serve"],env=env)
    msg={"text":"before restart","clientId":"22a17c5d-df5c-40f2-9129-7cd3dc9b0ca1"}
    proc=start()
    try:
        first=wait("idle")
        assert first["version"]=="1.0.0" and first["latest"]=="1.1.0"
        command(digest(binary))
        for _ in range(60):
            if (base/"mock-watch.pid").exists():break
            time.sleep(.1)
        watcher=(base/"mock-watch.pid").read_text()
        with sqlite3.connect(base/"schedule.sqlite") as db:
            db.execute("UPDATE jobs SET next=unixepoch()")
        entry=dict(id="req_test1234",thread="mcp:1234",text="one",at="2026-12-15T00:00:00Z",host="mac",hostname="example",cwd="/tmp")
        assert call(entry,"session-requests")["ok"]
        call({"version":"0.0.1"},code=409)
        work=busy()
        call({"version":"1.1.0"})
        call({"version":"1.1.0"},code=409)
        wait("draining")
        sent=call(msg,"rooms/chat/send")
        time.sleep(1.5)
        assert call()["phase"]=="draining"
        work.close()
        assert wait("completed")["version"]=="1.1.0"
        command(asset_hash)
        assert sent==call(msg,"rooms/chat/send")
        assert (base/"mock-watch.pid").read_text()==watcher
        assert call(entry,"session-requests")["duplicate"]
        assert len((state/"state/modori-requests.jsonl").read_text().splitlines())==1
        assert (base/"calls").read_text()=="fixture\n"
        (release/asset).write_bytes(b"cannot start this executable")
        publish("1.2.0")
        proc.terminate()
        proc.wait(timeout=4)
        time.sleep(.5)
        proc=start()
        assert wait("completed")["latest"]=="1.2.0"
        # The update still comes when the hub was stopped while it waited.
        work=busy()
        call({"version":"1.2.0"})
        wait("draining")
        proc.terminate()
        proc.wait(timeout=4)
        work.close()
        time.sleep(.5)
        proc=start()
        assert wait("rolledBack")["version"]=="1.1.0"
        command(asset_hash)
        assert sent==call(msg,"rooms/chat/send")
        with sqlite3.connect(state/"hub.sqlite") as db:
            for table in ("messages","deliveries"):
                assert db.execute("SELECT count(*) FROM "+table).fetchone()==(1,)
        assert (base/"calls").read_text()=="fixture\n"
        print("Verified signed restart, persistence, rollback, single message and delivery")
    finally:
        proc.terminate()
        proc.wait(timeout=5)
        for _ in range(80):
            if not (base/"mock-watch.pid").exists():break
            time.sleep(.1)
        assert not (base/"mock-watch.pid").exists()

with tempfile.TemporaryDirectory(prefix="hub-test-",dir="/tmp") as tmp:
    test(Path(tmp))
