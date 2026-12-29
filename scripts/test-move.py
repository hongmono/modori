#!/usr/bin/env python3
"""One folder in the home: install, update, move from the former place, and go back.

The hubs are real: 1.0.0 is built from the last release that used ~/.local/share, 1.1.0
and 1.2.0 from this folder. The service, its files, the database and the in-app update
are real too. Stand-ins are launchctl, tailscale and GitHub, and every home
is a temporary folder. Needs OpenSSL 3, the Cargo cache and the tag. macOS only.
"""
import base64
import contextlib
import hashlib
import importlib.util
import json
import os
import re
import shutil
import signal
import socket
import sqlite3
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from http.client import HTTPConnection
from pathlib import Path

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[1]
FORMER = "v0.3.1"
UNIT = "Library/LaunchAgents/app.modori.hub.plist"
OLD, NEW = ".local/share/modori", ".modori"
SHIM = r'''
import json, os, pathlib, plistlib, re, signal, subprocess, sys
args, name = sys.argv[1:], pathlib.Path(sys.argv[0]).name
marks = pathlib.Path(sys.argv[0]).parent.parent / "marks"
home, pid, route = pathlib.Path.home(), marks / "pid", marks / "route"
with (marks / "calls").open("a") as log: log.write(name + " " + " ".join(args) + "\n")
if name == "tailscale":
    if args == ["status", "--json"]:
        print(json.dumps({"BackendState": "Running", "Self": {"DNSName": "example.test.ts.net.", "UserID": 1},
                          "User": {"1": {"LoginName": "owner@example.invalid"}}}))
    elif args == ["serve", "status", "--json"]:
        print(route.read_text() if route.exists() else "{}")
    elif args[-1] == "off":
        route.unlink()
    else:
        port = args[2].split("=")[1]
        route.write_text(json.dumps({"Web": {"example.test.ts.net:" + port: {"Handlers": {"/": {"Proxy": args[3]}}}}, "TCP": {port: {"HTTPS": True}}}))
elif "print" in args:
    sys.exit(int(not pid.exists()))
elif "bootout" in args:
    if pid.exists():
        try: os.kill(int(pid.read_text()), signal.SIGTERM)
        except ProcessLookupError: pass
        pid.unlink()
else:
    run = plistlib.loads(pathlib.Path(args[-1]).read_bytes())["ProgramArguments"]
    trouble = marks / "trouble"
    if trouble.exists() and "/.modori/" in run[0]:
        if trouble.read_text() == "crash":
            os.kill(os.getppid(), signal.SIGKILL)
            sys.exit(1)
        run = ["/bin/sleep", "60"]
    p = subprocess.Popen(run, env={"PATH": os.environ["PATH"], "HOME": str(home)}, stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=(marks / "hub.log").open("ab"), start_new_session=True)
    pid.write_text(str(p.pid))
'''


def load(path):
    spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Computer:
    """A home folder with a login service of its own."""

    def __init__(self, base, name):
        self.base = base / name
        self.home, self.marks, tools = (self.base / x for x in ("home", "marks", "tools"))
        for folder in (self.home, self.marks, tools):
            folder.mkdir(parents=True)
        for tool in ("launchctl", "tailscale"):
            (tools / tool).write_text(f"#!{sys.executable} -B\n{SHIM}")
            (tools / tool).chmod(0o700)
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            self.port = probe.getsockname()[1]
        assert self.port not in (17861, 17862)
        self.env = {"HOME": str(self.home), "PATH": f"{tools}:/usr/bin:/bin", "TMPDIR": str(self.base),
                    "MODORI_PORT": str(self.port), "MODORI_ENGINE": "external"}

    def run(self, program, *args, code=0, **env):
        done = subprocess.run([program, *args], env={**self.env, **env}, capture_output=True, text=True, timeout=90)
        assert done.returncode == code, (args, done.returncode, done.stdout, done.stderr, self.log())
        return done.stdout + done.stderr

    def log(self):
        log = self.marks / "hub.log"
        return log.read_text()[-2000:] if log.exists() else ""

    def status(self, program):
        return json.loads(self.run(program, "hub", "status", "--json"))

    def api(self, path, body=None):
        conn = HTTPConnection("127.0.0.1", self.port, timeout=10)
        try:
            conn.request("POST" if body else "GET", "/v1/" + path, json.dumps(body) if body else None,
                         {"Tailscale-User-Login": "owner@example.invalid", "X-Modori-App": "1"})
            reply = conn.getresponse()
            assert reply.status == 200, reply.status
            return json.loads(reply.read())
        finally:
            conn.close()

    def messages(self):
        return [m["text"] for m in self.api("rooms/chat/messages")["messages"]]

    def wait(self, what, ready, seconds=30):
        for _ in range(seconds * 10):
            with contextlib.suppress(OSError, AssertionError):
                if ready():
                    return
            time.sleep(.1)
        raise AssertionError((what, self.log()))

    def update(self, version):
        self.wait("the new version is seen", lambda: self.api("hub-update").get("latest") == version)
        self.api("hub-update", {"version": version})
        self.wait("updated", lambda: self.api("hub-update")["version"] == version and self.api("hub-update")["phase"] == "completed")

    def restart(self, program):
        for action in ("stop", "start"):
            self.run(program, "hub", action, "--json")

    def files(self):
        """Everything in the home folder that holds still, with content and permissions."""
        moving = re.compile(r"hub\.sqlite|hub\.log|engine\.sock|management\.lock|launcher\.lock|/bin/modori$|hub-updates/")
        out = {}
        for path in sorted(self.home.rglob("*")):
            name = str(path.relative_to(self.home))
            if not moving.search(name) or name == ".local/bin/modori":
                out[name] = (oct(path.lstat().st_mode), sha(path.read_bytes()) if path.is_file() and not path.is_symlink() else None)
        return out

    def list(self):
        return sorted(str(p.relative_to(self.home)) for p in self.home.rglob("*"))

    def close(self):
        pid = self.marks / "pid"
        if pid.exists():
            with contextlib.suppress(ProcessLookupError):
                os.kill(int(pid.read_text()), signal.SIGTERM)


def lived_in(pc, former):
    """An installation of the former version with what its user made."""
    key = pc.home / ".config/modori/soniox.key"
    key.parent.mkdir(parents=True)
    key.write_text("made-up-key\n")
    pc.run(former, "install")
    work = pc.home / OLD / "workspace"
    own = pc.home / ".local/bin/modori"
    (work / "programs/tool").mkdir(parents=True)
    script = work / "programs/tool/run.sh"
    script.write_text(f"#!/bin/sh\ncat {work}/data/x.json\n{own} send done\necho ~/.local/share/modori-hub\n")
    script.chmod(0o755)
    (work / "memory/note.md").write_text(f"# Files\n\nThey are in ~/{OLD}/workspace/files.\n")
    settings = pc.home / OLD / "settings.json"
    saved = json.loads(settings.read_text())
    settings.write_text(json.dumps({**saved, "workspace": str(work), "voice": {"terms": ["Modori"]}}, indent=2))
    pc.restart(own)
    pc.api("rooms/chat/send", {"text": "before"})
    assert pc.api("capabilities")["voice"] is True
    with contextlib.closing(sqlite3.connect(pc.home / OLD / "hub.sqlite", timeout=10)) as db, db:
        db.execute("INSERT INTO works(id,title,program,folder,room,message,state,begun,created,updated)"
                   " VALUES('work-1','t','claude',?,'chat','m','done','2026-01-01','2026-01-01','2026-01-01')", [str(work)])
    return own


def same(before, after):
    changed = {k: (before.get(k), after.get(k)) for k in before.keys() | after.keys() if before.get(k) != after.get(k)}
    assert not changed, changed


def check_moved(pc, version):
    launcher = pc.home / NEW / "launcher/modori"
    assert not (pc.home / OLD).exists() and not (pc.home / ".local/bin/modori").exists()
    assert not (pc.home / ".config/modori").exists()
    assert (pc.home / NEW / "secrets/soniox.key").read_text() == "made-up-key\n"
    assert (pc.home / NEW / "secrets/soniox.key").stat().st_mode & 0o077 == 0
    state = pc.status(launcher)
    assert state["installed"] and state["running"] and state["version"] == version and state["url"].endswith(str(pc.port)), state
    assert pc.messages() == ["before"] and pc.api("capabilities")["voice"] is True
    work = pc.home / NEW / "workspace"
    script = work / "programs/tool/run.sh"
    assert script.read_text() == f"#!/bin/sh\ncat {work}/data/x.json\n{launcher} send done\necho ~/.local/share/modori-hub\n"
    assert script.stat().st_mode & 0o777 == 0o755
    assert f"~/{NEW}/workspace/files." in (work / "memory/note.md").read_text()
    assert json.loads((pc.home / NEW / "settings.json").read_text())["workspace"] == str(work)
    unit = (pc.home / UNIT).read_text()
    assert str(launcher) in unit and OLD not in unit
    assert not (pc.home / NEW / "moving").exists()
    pc.restart(launcher)
    assert pc.messages() == ["before"]
    return launcher


def main(base):
    kit = load(REPO / "scripts/test-public-release.py")
    github = kit.GitHub(base / "github")
    key = subprocess.check_output(["openssl", "genpkey", "-algorithm", "ED25519"])
    (base / "key.pem").write_bytes(key)
    public = base64.b64encode(subprocess.check_output(["openssl", "pkey", "-pubout", "-outform", "DER"], input=key)[-32:]).decode()
    former = base / "former"
    former.mkdir()
    subprocess.run(["tar", "-x", "-C", former], input=subprocess.check_output(["git", "archive", FORMER], cwd=REPO), check=True)

    # Kept, because a first build takes minutes.
    target = REPO / "target/test-move"

    def build(version, repo):
        source = base / "source"
        shutil.rmtree(source, ignore_errors=True)
        source.mkdir()
        kit.REPO = repo
        kit.copy_source(source, version, public, kit.NEW, github.base, False)
        env = dict(os.environ, MODORI_RELEASE_VERSION=version, CARGO_TARGET_DIR=str(target), CARGO_PROFILE_DEV_DEBUG="0")
        subprocess.run(["cargo", "build", "--offline", "--locked", "-q", "-p", "modori-hub", "--features", "test-serve"], cwd=source, env=env, check=True)
        dest = base / f"hub-{version}"
        shutil.copy(target / "debug/modori", dest)
        return dest

    hub0, hub1, hub2 = build("1.0.0", former), build("1.1.0", REPO), build("1.2.0", REPO)
    print("built", flush=True)

    def publish(version, hub):
        data = hub.read_bytes()
        payload = json.dumps({"product": "modori", "protocol": 1, "storage": 1, "version": version,
                              "assets": {kit.HOST: {"size": len(data), "sha256": sha(data)}}}).encode()
        (base / "payload").write_bytes(payload)
        signature = subprocess.check_output(["openssl", "pkeyutl", "-sign", "-rawin", "-inkey", base / "key.pem", "-in", base / "payload"])
        folder = github.root / kit.NEW / f"v{version}"
        folder.mkdir(parents=True)
        (folder / kit.HOST).write_bytes(data)
        (folder / "hub-update.json").write_text(json.dumps(
            {"manifest": base64.b64encode(payload).decode(), "signature": base64.b64encode(signature).decode()}))
        github.state[kit.NEW][f"v{version}"] = {"draft": False}
        github.latest[kit.NEW] = f"v{version}"

    def fresh(pc):
        (pc.home / "Documents").mkdir()
        before = pc.list()
        pc.run(hub2, "install")
        pc.api("rooms/chat/send", {"text": "hello"})
        made = [x for x in pc.list() if x not in before]
        outside = [x for x in made if x.split("/")[0] != NEW]
        parents = [str(p) for p in Path(UNIT).parents if str(p) != "."]
        assert outside == sorted([*parents, UNIT]), outside
        launcher = pc.home / NEW / "launcher/modori"
        assert "exists already" not in pc.run(hub2, "install", code=1)
        key = pc.home / NEW / "secrets/soniox.key"
        assert pc.api("capabilities")["voice"] is False
        key.parent.mkdir(exist_ok=True)
        key.write_text("made-up-key")
        assert pc.api("capabilities")["voice"] is True
        pc.restart(launcher)
        assert "retained" in pc.run(launcher, "uninstall")
        left = [x for x in pc.list() if x not in before and x.split("/")[0] != NEW]
        assert left == sorted(parents) and not launcher.parent.exists() and (pc.home / NEW / "hub.sqlite").exists()
        # What an earlier installation left there is used again.
        pc.run(hub2, "install")
        assert pc.messages() == ["hello"]
        return "Home before: " + ", ".join(before) + "\n  Home after a new installation, new outside ~/.modori: " + ", ".join(outside) \
            + "\n  New in ~/.modori: " + ", ".join(sorted({x.split("/")[1] for x in made if x.startswith(NEW + "/")}))

    def updated_only(pc):
        own = lived_in(pc, hub0)
        launcher, unit = own.read_bytes(), (pc.home / UNIT).read_bytes()
        for number in range(3):
            leftover = pc.home / OLD / "hub-updates" / sha(b"%d" % number)
            leftover.mkdir()
            (leftover / "hub").write_bytes(b"old")
            os.utime(leftover, (1e9 + number, 1e9 + number))
        kept = lambda: {p.name for p in (pc.home / OLD / "hub-updates").iterdir() if p.is_dir()}
        pc.update("1.1.0")
        pc.wait("old versions go", lambda: kept() == {sha(hub1.read_bytes()), sha(b"2")})
        return own, launcher, unit, kept

    def updated_twice(pc, state):
        own, launcher, unit, kept = state
        # The hub remembers the latest version for 15 minutes. A restart asks again.
        pc.restart(own)
        pc.update("1.2.0")
        pc.wait("only two versions stay", lambda: kept() == {sha(hub1.read_bytes()), sha(hub2.read_bytes())})
        pc.restart(own)
        assert pc.status(own)["version"] == "1.2.0" and pc.messages() == ["before"]
        assert own.read_bytes() == launcher and (pc.home / UNIT).read_bytes() == unit
        assert not (pc.home / NEW).exists() and pc.api("capabilities")["voice"] is True
        route = (pc.marks / "route").read_bytes()
        assert f"Moved to {pc.home / NEW}" in pc.run(hub2, "install")
        assert (pc.marks / "route").read_bytes() == route
        check_moved(pc, "1.2.0")
        return "The former launcher ran 1.1.0 and 1.2.0 in the former folder, two versions stay, then it moved"

    def moved(pc):
        lived_in(pc, hub0)
        calls = pc.marks / "calls"
        calls.write_text("")
        pc.run(hub2, "install")
        # The address stays on the tailnet all the time.
        assert "off" not in calls.read_text() and "--bg" not in calls.read_text()
        launcher = check_moved(pc, "1.2.0")
        pc.run(hub2, "install", code=1)
        with contextlib.closing(sqlite3.connect(pc.home / NEW / "hub.sqlite")) as db:
            assert db.execute("SELECT count(*) FROM works").fetchone() == (1,)
        pc.run(launcher, "uninstall")
        assert not (pc.marks / "route").exists() and not (pc.home / UNIT).exists()
        return "Installing again moved everything, with working paths, and uninstall works there"

    def put_back(pc):
        own = lived_in(pc, hub0)
        before, route = pc.files(), (pc.marks / "route").read_bytes()
        (pc.marks / "trouble").write_text("silent")
        assert "earlier place" in pc.run(hub2, "install", code=1)
        same(before, pc.files())
        assert (pc.marks / "route").read_bytes() == route
        assert pc.messages() == ["before"] and pc.status(own)["running"]
        pc.restart(own)
        (pc.marks / "trouble").unlink()
        pc.run(hub2, "install")
        check_moved(pc, "1.2.0")
        return "A hub that did not start in the new place went back byte for byte, and moved at the next try"

    def cut_off(pc):
        own = lived_in(pc, hub0)
        before = pc.files()
        (pc.marks / "trouble").write_text("crash")
        pc.run(hub2, "install", code=-signal.SIGKILL)
        assert (pc.home / NEW / "moving/journal.json").exists() and not (pc.home / OLD).exists()
        assert json.loads(pc.run(hub2, "hub", "start", "--json"))["running"]
        same(before, pc.files())
        assert pc.messages() == ["before"] and pc.status(own)["running"]
        pc.run(hub2, "install", code=-signal.SIGKILL)
        (pc.marks / "trouble").unlink()
        pc.run(hub2, "install")
        check_moved(pc, "1.2.0")
        return "A move that was cut off went back or on when the command ran again"

    def refused(pc):
        own = lived_in(pc, hub0)
        before, pid = pc.files(), (pc.marks / "pid").read_text()
        (pc.home / NEW).mkdir()
        assert "exists already" in pc.run(hub2, "install", code=1)
        assert list((pc.home / NEW).iterdir()) == []
        (pc.home / NEW).rmdir()
        for name in ("MODORI_HOME", "MODORI_DB"):
            pc.run(hub2, "install", code=1, **{name: str(pc.home / "own")})
        same(before, pc.files())
        assert (pc.marks / "pid").read_text() == pid and pc.messages() == ["before"]
        pc.run(own, "hub", "stop", "--json")
        elsewhere = pc.base / "elsewhere"
        (pc.home / OLD).rename(elsewhere)
        image = pc.base / "disk.dmg"
        subprocess.run(["hdiutil", "create", "-quiet", "-size", "100m", "-fs", "APFS", "-volname", "modori-test", image], check=True)
        (pc.home / OLD).mkdir()
        subprocess.run(["hdiutil", "attach", "-quiet", "-nobrowse", "-mountpoint", pc.home / OLD, image], check=True)
        try:
            shutil.copytree(elsewhere, pc.home / OLD, dirs_exist_ok=True, symlinks=True, ignore=shutil.ignore_patterns("engine.sock", ".fseventsd", ".Trashes"))
            pc.run(own, "hub", "start", "--json")
            assert "another disk" in pc.run(hub2, "install", code=1)
            assert pc.messages() == ["before"] and not (pc.home / NEW).exists()
            pc.run(own, "hub", "stop", "--json")
        finally:
            subprocess.run(["hdiutil", "detach", "-quiet", "-force", pc.home / OLD], check=True)
        (pc.home / OLD).rmdir()
        (pc.home / OLD).symlink_to(elsewhere)
        pc.run(own, "hub", "start", "--json")
        assert "is a link or on another disk" in pc.run(hub2, "install", code=1)
        assert pc.messages() == ["before"] and not (pc.home / NEW).exists()
        # Without an installed service only the data moves.
        pc.run(own, "uninstall")
        (pc.home / OLD).unlink()
        elsewhere.rename(pc.home / OLD)
        pc.run(hub2, "install")
        check_moved(pc, "1.2.0")
        return "An existing folder, another disk, a link and a chosen folder were refused; data of an uninstalled hub moved"

    publish("1.1.0", hub1)
    parts = {"fresh": fresh, "updated": updated_only, "moved": moved, "back": put_back, "cut": cut_off, "refused": refused}
    computers = {name: Computer(base, name) for name in parts}
    try:
        with ThreadPoolExecutor(len(parts)) as pool:
            jobs = {name: pool.submit(part, computers[name]) for name, part in parts.items()}
            state = jobs["updated"].result()
            publish("1.2.0", hub2)
            jobs["updated"] = pool.submit(updated_twice, computers["updated"], state)
            failed = [name for name in parts if jobs[name].exception()]
            for name in parts:
                if name not in failed:
                    print("ok " + jobs[name].result(), flush=True)
            for name in failed:
                print("failed:", name, repr(jobs[name].exception())[:3000], flush=True)
            assert not failed, failed
    finally:
        for pc in computers.values():
            pc.close()
    print("one folder, move and way back passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="mv-", dir="/tmp") as folder:
        main(Path(folder).resolve())
