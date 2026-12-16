"""Offline Unix acceptance test. The installer, hub, CLI and SQLite are real.
Only download, service manager, Tailscale and model processes are doubles.
The hub must be built with --features test-serve, which trusts the login header
that Tailscale Serve would have written.
"""
from pathlib import Path
import hashlib, json, os, platform, shutil, signal, socket, subprocess, sys, tempfile, time
from http.client import HTTPConnection

sys.dont_write_bytecode = True
from branding import read_brand

brand = read_brand()
slug = brand["slug"]
repo = Path(__file__).resolve().parents[1]
binary = Path(sys.argv[1]).resolve() if len(sys.argv)>1 else repo/"target/debug/modori"
assert binary.is_file()
shim = r'''
import json, os, pathlib, plistlib, shutil, signal, subprocess, sys
args=sys.argv[1:]
name=pathlib.Path(sys.argv[0]).name
root=pathlib.Path.home()
pid=root/"pid"
seen=root/"seen"
route=root/"route"
if name=="curl":
    assert args[-1].endswith("@SLUG@") and args[-2]=="-o" and args[-3].startswith("https://test.invalid/")
    shutil.copyfile(root/"download",args[-1])
elif name=="tailscale":
    if (root/"offline").exists(): sys.exit(1)
    if args==["status","--json"]:
        print(json.dumps({"BackendState":"Running","Self":{"DNSName":"example.test.ts.net.","UserID":1},"User":{"1":{"LoginName":"owner@example.invalid"}}}))
    elif args==["serve","status","--json"]:
        print(route.read_text() if route.exists() else "{}")
    elif args[-1]=="off":
        assert args[1]=="--https="+os.environ["MODORI_PORT"]
        route.unlink()
    else:
        if (root/"refuse").exists(): sys.exit(1)
        assert args[:2]==["serve","--bg"]
        port=args[2].split("=")[1]
        assert args[3]=="http://127.0.0.1:"+port
        route.write_text(json.dumps({"Web":{"example.test.ts.net:"+port:{"Handlers":{"/":{"Proxy":args[3]}}}},"TCP":{port:{"HTTPS":True}}}))
elif name in ("launchctl","systemctl"):
    if "daemon-reload" in args: sys.exit(0)
    if "print" in args: sys.exit(int(not pid.exists()))
    if "bootout" in args or "disable" in args:
        os.kill(int(pid.read_text()),signal.SIGTERM)
        pid.unlink()
    else:
        if name=="launchctl":
            data=plistlib.loads(pathlib.Path(args[-1]).read_bytes())
            assert data["Label"]=="app.@SLUG@.hub"
            cmd=data["ProgramArguments"]
        else:
            assert "enable" in args and "--user" in args
            unit=root/".config/systemd/user/@SLUG@-hub.service"
            assert "Restart=on-failure" in unit.read_text()
            cmd=[str(root/".local/bin/@SLUG@"),"serve"]
        p=subprocess.Popen(cmd,env={"PATH":os.environ["PATH"],"HOME":str(root)},stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,start_new_session=True)
        pid.write_text(str(p.pid))
else:
    prompt=sys.stdin.read()
    assert "Aster" in prompt and "channelId" in prompt
    count=int(seen.read_text()) if seen.exists() else 0
    assert "schedules.json" in prompt and pathlib.Path.cwd().name=="workspace"
    # The AI works without asking from the first turn. Its own settings stay as they are.
    full={"claude":["--permission-mode","bypassPermissions"],"codex":["--sandbox","danger-full-access"],"omo":["--permission-preset","full-access"]}.get(name)
    if full: assert args[args.index(full[0])+1]==full[1]
    if name=="omo":
        assert args[:3]==["-p","--mode","json"] and not any(a.startswith("--no-") for a in args) and "--session-id" in args
        session=args[args.index("--session-id")+1]
        if count: assert session==(root/"session").read_text()
        (root/"session").write_text(session)
    elif name=="claude":
        assert "-p" in args and not {"--tools","--strict-mcp-config"}&set(args)
        if count: assert args[-2:]==["--resume","session1"]
    elif name=="codex":
        assert args[0]=="exec" and "--json" in args
        if count: assert args[-3:]==["resume","session1","-"]
    else: assert name=="custom"
    seen.write_text(str(count+1))
    result=["reply",json.dumps({"action":"ask","options":["yes"],"question":"ok?"}),json.dumps({"action":"react","emoji":"👍"}),"event reply","","schedule reply"][count]
    if count==4:
        sys.exit("stopped before finishing")
    if name=="claude": print(json.dumps({"result":result,"session_id":"session1"}))
    elif name=="codex":
        print(json.dumps({"type":"thread.started","thread_id":"session1"}))
        print(json.dumps({"type":"item.completed","item":{"type":"agent_message","text":result}}))
    elif name=="omo":
        print(json.dumps({"type":"message_end","message":{"role":"assistant","content":[{"type":"text","text":result}],"stopReason":"stop"}}))
    else: print(result)
'''.replace('@SLUG@',slug)

def check_surfaces(home, port, env, api, wait_for):
    # Use real local APIs with no account, browser, paid key or external calls.
    avatar = json.loads(subprocess.check_output([
        "/usr/bin/curl", "-fsS", "--noproxy", "*", "-H", "Tailscale-User-Login: owner@example.invalid",
        "-H", "X-Modori-App: 1", "-F", "file=@"+str(repo/"app/assets/character/idle.png"),
        f"http://127.0.0.1:{port}/v1/profile/avatar",
    ],env=env))["avatar"]
    assert not api("character")["enabled"]
    api("character", {"action":"import","reference":avatar})
    wait_for(lambda: not api("character")["busy"])
    candidate = api("character")["preview"]
    assert candidate
    assert api("character", {"action":"apply","id":candidate})["current"] == candidate
    assert api("character", {"action":"reset"})["current"] is None
    html = "<h1>Test</h1>"
    document = json.loads(subprocess.check_output([
        "/usr/bin/curl", "-fsS", "--noproxy", "*", "--unix-socket", str(home/".local/share"/slug/"engine.sock"),
        "-H", "Content-Type: application/json", "--data", json.dumps({"title":"Test","html":html}),
        "http://localhost/spaces/create-html",
    ],env=env))
    key = document["id"]
    assert key in [s["id"] for s in api("spaces")["spaces"]]
    assert any(s["id"]==key for e in api("capabilities")["extensions"] for s in e["surfaces"])
    assert api(f"spaces/{key}/html") == html


def check(engine):
    with tempfile.TemporaryDirectory(dir="/tmp",prefix="modori-") as name:
        home=Path(name)
        tools=home/".local/bin"
        tools.mkdir(parents=True)
        for service in ("curl","launchctl","systemctl","tailscale",engine):
            path=tools/service
            path.write_text("#!"+sys.executable+"\n"+shim)
            path.chmod(0o700)
        with socket.socket() as probe:
            probe.bind(("127.0.0.1",0))
            port=probe.getsockname()[1]
        assert port not in (17861,17862)
        env=dict(HOME=name,PATH=str(tools)+":/usr/bin:/bin",MODORI_NAME="Aster",MODORI_PORT=str(port))
        data=home/".local/share"/slug
        if engine=="custom":
            data.mkdir(parents=True)
            (data/"settings.json").write_text(json.dumps({"engine":"custom","executable":str(tools/engine)}))
        (home/"download").write_bytes(binary.read_bytes())
        script=(repo/"scripts/install-kit.sh").read_text().replace("@BASE@","https://test.invalid")
        script=script.replace("@SLUG@",slug).replace("@PRODUCT@",brand["nameEn"])
        checksum=hashlib.sha256(binary.read_bytes()).hexdigest()
        for label in ("MAC_ARM","MAC_X64","LINUX_X64","LINUX_ARM"):
            script=script.replace("@"+label+"@",checksum)
        def install(code):
            p=subprocess.run(["sh"],input=script,text=True,env=env,capture_output=True,timeout=30)
            assert p.returncode==code,p.stderr
            return p.stdout
        def cli(*args):
            return subprocess.check_output([tools/slug,*args],text=True,env=env)
        def api(path, body=None):
            conn=HTTPConnection("127.0.0.1",port,timeout=5)
            try:
                conn.request("POST" if body else "GET","/v1/"+path,json.dumps(body) if body else None,{"Tailscale-User-Login":"owner@example.invalid","X-Modori-App":"1"})
                r=conn.getresponse()
                assert r.status==200,r.status
                return r.read().decode() if path.endswith("/html") else json.loads(r.read())
            finally: conn.close()
        def wait_for(method,seconds=5):
            for _ in range(seconds*40):
                if method():return
                time.sleep(.025)
            raise AssertionError("delivery timed out")
        try:
            (home/"download").write_bytes(b"bad")
            install(1)
            assert not (tools/slug).exists()
            shutil.copyfile(binary,home/"download")
            result=install(0)
            assert "https://example.test.ts.net:"+str(port) in result and len(result.splitlines())>10
            assert (tools/slug).exists()
            assert api("profile")["name"]=="Aster"
            assert api("profile")["color"]==brand["color"]
            assert brand["nameEn"] in result and brand["name"] in result
            assert [e["id"] for e in api("capabilities")["extensions"]]==["alerts","library"]
            assert [e["enabled"] for e in api("capabilities")["extensions"]]==[False,True]
            assert not (home/".claude").exists() and not (home/".codex").exists()
            workspace=data/"workspace"
            for folder in (".agents",".claude"):
                skill=workspace/folder/"skills/assistant-extension"
                assert (skill/"SKILL.md").is_file() and (skill/"references/extensions.md").is_file()
            (workspace/"memory/note.md").write_text("# Coffee\n\nLight roast")
            assert api("memories")["items"][0]["title"]=="Coffee"
            assert api("memory?file=note.md")["body"].endswith("Light roast")
            shutil.copyfile(skill/"examples/ledger.json",workspace/"screens/ledger.json")
            assert api("screens/ledger")["title"]=="가계부"
            api("screens/ledger/actions",{"action":"add","values":{"amount":"8500"}})
            assert [c["id"] for c in api("rooms")["channels"]]==["chat","alerts"]
            if engine=="claude":
                check_surfaces(home, port, env, api, wait_for)
            assert json.loads(cli("status"))["available"]
            install(1)
            page=lambda:api("rooms/chat/messages")["messages"]
            send=lambda text:api("rooms/chat/send",{"text":text})
            send("hello")
            wait_for(lambda:page()[0]["text"]=="reply")
            assert page()[1].get("receivedAt")
            if engine!="custom": assert json.loads(cli("status"))["hasSession"]
            send("ask")
            wait_for(lambda:"question" in page()[0])
            api("rooms/chat/answer",{"messageId":page()[0]["id"],"indices":[0]})
            wait_for(lambda:"👍" in page()[0]["reactions"])
            # A program in the working folder starts, and stops with its file.
            ticks=workspace/"data/ticks"
            (workspace/"programs/ticker").mkdir(parents=True)
            (workspace/"programs/ticker/main.py").write_text("import os,time\nwhile True:\n open(os.environ['MODORI_DATA']+'/ticks','a').write('x')\n time.sleep(.1)\n")
            (workspace/"extensions/ticker.json").write_text(json.dumps({"name":"Ticker","program":{"run":[sys.executable,"main.py"],"deliver":"none"}}))
            wait_for(ticks.exists,20)
            (workspace/"extensions/ticker.json").unlink()
            def quiet():
                size=ticks.stat().st_size
                time.sleep(.5)
                return size==ticks.stat().st_size
            wait_for(quiet,1)
            cli("event",'{"name":"sample"}')
            wait_for(lambda:page()[0]["text"]=="event reply")
            # Work that started is reported, never repeated.
            send("fail")
            wait_for(lambda:"끝까지 되지" in page()[0].get("text",""))
            time.sleep(1.5)
            assert (home/"seen").read_text()=="5"
            soon=time.strftime("%Y-%m-%dT%H:%M:%S",time.localtime(time.time()+2))
            (workspace/"schedules.json").write_text(json.dumps([{"id":"soon","title":"Soon","prompt":"go","at":soon}]))
            assert json.loads(cli("schedules"))["problems"]==[]
            assert api("schedules")["items"][0]["title"]=="Soon"
            wait_for(lambda:page()[0].get("text")=="schedule reply",25)
            assert api("schedules")["items"]==[]
            sent=json.loads(cli("send","test"))
            cli("react",sent["id"],"👍")
            cli("ask","question","yes","no")
            assert page()[0]["question"]["options"]==["yes","no"]
            route=home/"route"
            original=route.read_text()
            route.write_text(original.replace("127.0.0.1","localhost"))
            assert subprocess.run([tools/slug,"uninstall"],env=env,capture_output=True).returncode!=0
            assert route.exists()
            route.write_text(original)
            cli("uninstall")
            assert not route.exists() and not (tools/slug).exists()
            assert (data/"hub.sqlite").exists()
            print(platform.system(),engine,"install, relay, CLI, conflict and uninstall passed")
        finally:
            if (home/"pid").exists():
                try: os.kill(int((home/"pid").read_text()),signal.SIGTERM)
                except ProcessLookupError: pass

def desktop():
    # Invoke a real bundle helper by absolute path with the app closed between commands.
    import fcntl
    with tempfile.TemporaryDirectory(dir="/tmp",prefix="modori app ") as name:
        home=Path(name)
        bundle=home/(brand["nameEn"]+".app/Contents/Helpers/modori-hub")
        bundle.parent.mkdir(parents=True)
        shutil.copy2(binary,bundle)
        tools=home/"bin"
        tools.mkdir()
        for shim_name in ["launchctl","systemctl","tailscale"]:
            tool=tools/shim_name
            tool.write_text("#!"+sys.executable+"\n"+shim)
            tool.chmod(0o700)
        # The GUI's PATH has no AI CLI. A user-installed CLI must still be found.
        local=home/".local/bin"
        local.mkdir(parents=True)
        (local/"claude").write_text("#!/bin/sh\nexit 1\n")
        (local/"claude").chmod(0o700)
        data=home/".local/share"/slug
        route=home/"route"
        with socket.socket() as probe:
            probe.bind(("127.0.0.1",0))
            port=probe.getsockname()[1]
            assert port not in (17861,17862)
            env=dict(HOME=name,PATH=str(tools)+":/usr/bin:/bin",MODORI_PORT=str(port))
            def call(action,error=None,**overrides):
                p=subprocess.run([bundle,"hub",action,"--json"],env={**env,**overrides},
                                 text=True,capture_output=True,timeout=40)
                assert p.returncode==int(error is not None),(action,p.returncode,p.stdout,p.stderr)
                assert len(p.stdout.splitlines())==1 and not p.stderr
                assert "owner@example.invalid" not in p.stdout and str(home) not in p.stdout
                info=json.loads(p.stdout)
                assert set(info)=={"ok","installed","running","engine","version","url","engines","error","message"}
                assert info["ok"]==(not error) and info["error"]==error and bool(info["message"])==bool(error),info
                assert "claude" in info["engines"] and info["version"]
                return info
            empty=call("status")
            assert not empty["installed"] and not data.exists() and not route.exists()
            call("start","invalid_config")
            call("install","conflict")
        try:
            with (data/"management.lock").open("a") as lock:
                fcntl.flock(lock,fcntl.LOCK_EX)
                call("install","busy")
            call("install","engine_required",MODORI_ENGINE="missing")
            (home/"offline").touch()
            call("install","tailscale_required")
            (home/"offline").unlink()
            (home/"refuse").touch()
            call("install","tailscale_required")
            assert not (home/"pid").exists() and not (local/slug).exists()
            (home/"refuse").unlink()
            active=call("install")
            assert active["installed"] and active["running"] and active["engine"]=="claude"
            assert active["url"]==f"https://example.test.ts.net:{port}"
            assert active==call("status")==call("start")
            call("install","conflict")
            unit=home/(f"Library/LaunchAgents/app.{slug}.hub.plist" if platform.system()=="Darwin" else f".config/systemd/user/{slug}-hub.service")
            content=unit.read_bytes()
            unit.write_bytes(content+b" ")
            call("stop","conflict")
            unit.write_bytes(content)
            assert route.exists()
            original=route.read_text()
            route.write_text(original.replace("127.0.0.1","localhost"))
            call("uninstall","conflict")
            route.write_text(original)
            subprocess.check_call([local/slug,"send","retained"],env=env,stdout=subprocess.DEVNULL)
            stopped=call("stop")
            assert stopped["installed"] and not stopped["running"] and stopped["url"] is None
            assert not unit.exists() and not route.exists() and not (home/"pid").exists()
            assert stopped==call("status")==call("stop")
            assert (local/slug).exists() and (data/"hub.sqlite").exists()
            assert active==call("start")
            conn=HTTPConnection("127.0.0.1",port,timeout=5)
            conn.request("GET","/v1/rooms/chat/messages",headers={"Tailscale-User-Login":"owner@example.invalid"})
            assert json.loads(conn.getresponse().read())["messages"][0]["text"]=="retained"
            conn.close()
            assert empty==call("uninstall")==call("uninstall")==call("status")
            assert (data/"hub.sqlite").exists() and not (local/slug).exists()
            assert not unit.exists() and not route.exists()
            print(platform.system(),"desktop lifecycle, ownership, rollback and retention passed")
        finally:
            if (home/"pid").exists():
                try: os.kill(int((home/"pid").read_text()),signal.SIGTERM)
                except ProcessLookupError: pass

desktop()
for adapter in ["claude","codex","omo","custom"]:
    check(adapter)
