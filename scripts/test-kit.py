"""Offline Unix acceptance test. The installer, hub, CLI and SQLite are real.
Only download, service manager, Tailscale and model processes are doubles.
The hub must be built with --features test-serve, which trusts the login header
that Tailscale Serve would have written.
"""
from pathlib import Path
import contextlib, hashlib, json, os, shutil, signal, socket, sqlite3, subprocess, sys, tempfile, time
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
elif name=="launchctl":
    if "print" in args: sys.exit(int(not pid.exists()))
    if "bootout" in args:
        os.kill(int(pid.read_text()),signal.SIGTERM)
        pid.unlink()
    else:
        data=plistlib.loads(pathlib.Path(args[-1]).read_bytes())
        assert data["Label"]=="app.@SLUG@.hub"
        p=subprocess.Popen(data["ProgramArguments"],env={"PATH":os.environ["PATH"],"HOME":str(root)},stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,start_new_session=True)
        pid.write_text(str(p.pid))
elif name in ("claude-agent-acp","codex-acp","pi-acp") or name=="agy" and args[:1]==["acp"]:
    # The hub speaks ACP with each CLI: Antigravity itself, the others through their adapter.
    command=os.environ.get("PI_ACP_PI_COMMAND","")
    engine={"claude-agent-acp":"claude","codex-acp":"codex","agy":"agy"}.get(name) or ("omo" if command.endswith("omo-acp") else "pi")
    # The AI works without asking from the first turn. Its own settings stay as they are.
    full={"claude":"bypassPermissions","codex":"agent-full-access"}.get(engine)
    if engine=="agy": assert args[:2]==["acp","--dangerously-skip-permissions"] and args[2].startswith("--add-dir=") and len(args)==3
    if engine=="claude": assert os.environ["CLAUDE_CODE_EXECUTABLE"].endswith("/claude")
    if engine=="codex": assert os.environ["CODEX_PATH"].endswith("/codex")
    if engine=="pi": assert command.endswith("/pi")
    if engine=="omo": assert "--permission-preset full-access" in pathlib.Path(command).read_text()
    def out(v):
        v["jsonrpc"]="2.0"
        print(json.dumps(v),flush=True)
    mode=None
    for line in sys.stdin:
        v=json.loads(line)
        m=v.get("method")
        if m=="initialize": out({"id":v["id"],"result":{"protocolVersion":1,"agentCapabilities":{"loadSession":True}}})
        elif m in ("session/new","session/load"):
            assert pathlib.Path(v["params"]["cwd"]).name=="workspace" and pathlib.Path.cwd().name=="workspace"
            if engine=="claude": assert v["params"]["_meta"]["claudeCode"]["options"]=={"settingSources":["user"],"permissionMode":"bypassPermissions"}
            # Only the room's own conversation is continued.
            if m=="session/load": assert v["params"]["sessionId"]=="session1"
            modes={"currentModeId":"default","availableModes":[{"id":"default"},{"id":full}]} if full else None
            out({"id":v["id"],"result":{"sessionId":"session1","modes":modes} if m=="session/new" else {"modes":modes}})
        elif m=="session/set_mode":
            mode=v["params"]["modeId"]
            out({"id":v["id"],"result":{}})
        elif m=="session/prompt":
            assert mode==full
            prompt=v["params"]["prompt"][0]["text"]
            assert "Aster" in prompt and "channelId" in prompt
            assert "schedules.json" in prompt
            count=int(seen.read_text()) if seen.exists() else 0
            seen.write_text(str(count+1))
            result=["reply",json.dumps({"action":"ask","options":["yes"],"question":"ok?"}),json.dumps({"action":"react","emoji":"👍"}),"event reply","","schedule reply"][count]
            if count==4:
                sys.exit("stopped before finishing")
            out({"method":"session/update","params":{"sessionId":"session1","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":result}}}})
            out({"id":v["id"],"result":{"stopReason":"end_turn"}})
        elif m and "id" in v: out({"id":v["id"],"error":{"code":-32601,"message":"Method not found"}})
elif name in ("claude","codex","omo","pi","agy"):
    # The CLI itself is only asked whether it is signed in.
    sys.exit(1)
else:
    # A custom program: the prompt on standard input, the reply on standard output.
    prompt=sys.stdin.read()
    assert name=="custom" and "Aster" in prompt and "channelId" in prompt
    count=int(seen.read_text()) if seen.exists() else 0
    assert "schedules.json" in prompt and pathlib.Path.cwd().name=="workspace"
    seen.write_text(str(count+1))
    result=["reply",json.dumps({"action":"ask","options":["yes"],"question":"ok?"}),json.dumps({"action":"react","emoji":"👍"}),"event reply","","schedule reply"][count]
    if count==4:
        sys.exit("stopped before finishing")
    print(result)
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
        "/usr/bin/curl", "-fsS", "--noproxy", "*", "--unix-socket", str(home/("."+slug)/"engine.sock"),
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
        adapter={"claude":"claude-agent-acp","codex":"codex-acp","omo":"pi-acp","pi":"pi-acp"}.get(engine)
        for service in ("curl","launchctl","tailscale",engine)+((adapter,) if adapter else ()):
            path=tools/service
            path.write_text("#!"+sys.executable+"\n"+shim)
            path.chmod(0o700)
        with socket.socket() as probe:
            probe.bind(("127.0.0.1",0))
            port=probe.getsockname()[1]
        assert port not in (17861,17862)
        env=dict(HOME=name,PATH=str(tools)+":/usr/bin:/bin",MODORI_NAME="Aster",MODORI_PORT=str(port))
        data=home/("."+slug)
        launcher=data/"launcher"/slug
        # An installation from before the assistant: its AI keeps working as it did.
        data.mkdir(parents=True)
        (data/"settings.json").write_text(json.dumps({"engine":"custom","executable":str(tools/engine)} if engine=="custom" else {}))
        (home/"download").write_bytes(binary.read_bytes())
        script=(repo/"scripts/install-kit.sh").read_text().replace("@BASE@","https://test.invalid")
        script=script.replace("@SLUG@",slug).replace("@PRODUCT@",brand["nameEn"])
        checksum=hashlib.sha256(binary.read_bytes()).hexdigest()
        for label in ("MAC_ARM","MAC_X64"):
            script=script.replace("@"+label+"@",checksum)
        def install(code):
            p=subprocess.run(["sh"],input=script,text=True,env=env,capture_output=True,timeout=30)
            assert p.returncode==code,p.stderr
            return p.stdout
        def cli(*args):
            return subprocess.check_output([launcher,*args],text=True,env=env)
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
            assert not launcher.exists()
            shutil.copyfile(binary,home/"download")
            result=install(0)
            assert "https://example.test.ts.net:"+str(port) in result and len(result.splitlines())>10
            assert launcher.exists()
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
            # The assistant switches it by command, also what the owner turned off in an earlier app.
            row=lambda:json.loads(cli("watchers"))["items"][0]
            assert api("watchers",{"id":row()["id"],"enabled":False})["ok"]
            wait_for(lambda:not row()["running"] and not row()["enabled"])
            cli("watchers",row()["id"],"on")
            wait_for(lambda:row()["running"] and row()["enabled"],10)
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
            assert subprocess.run([launcher,"uninstall"],env=env,capture_output=True).returncode!=0
            assert route.exists()
            route.write_text(original)
            cli("uninstall")
            assert not route.exists() and not launcher.exists()
            assert (data/"hub.sqlite").exists()
            print(engine,"install, relay, CLI, conflict and uninstall passed")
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
        for shim_name in ["launchctl","tailscale"]:
            tool=tools/shim_name
            tool.write_text("#!"+sys.executable+"\n"+shim)
            tool.chmod(0o700)
        # Nothing is fetched here. The hub says in the chat that it could not.
        for tool,body in {"node":"echo v24.0.0","npm":"exit 1"}.items():
            (tools/tool).write_text("#!/bin/sh\n"+body+"\n")
            (tools/tool).chmod(0o700)
        # The GUI's PATH has no AI CLI. A user-installed CLI must still be found.
        local=home/".local/bin"
        local.mkdir(parents=True)
        (local/"claude").write_text("#!/bin/sh\nexit 1\n")
        (local/"claude").chmod(0o700)
        data=home/("."+slug)
        launcher=data/"launcher"/slug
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
            assert not (home/"pid").exists() and not launcher.exists()
            (home/"refuse").unlink()
            active=call("install")
            assert active["installed"] and active["running"] and active["engine"]=="pi"
            settings=json.loads((data/"settings.json").read_text())
            assert settings["foreman"] and settings["assistant"]
            def said():
                with contextlib.closing(sqlite3.connect(data/"hub.sqlite")) as db:
                    return [json.loads(m) for (m,) in db.execute("SELECT data FROM messages ORDER BY seq")]
            for _ in range(200):
                if any("question" in m for m in said()): break
                time.sleep(.05)
            assert ["다시 시도"] in [m.get("question",{}).get("options") for m in said()],said()
            assert active["url"]==f"https://example.test.ts.net:{port}"
            assert active==call("status")==call("start")
            call("install","conflict")
            unit=home/f"Library/LaunchAgents/app.{slug}.hub.plist"
            content=unit.read_bytes()
            unit.write_bytes(content+b" ")
            call("stop","conflict")
            unit.write_bytes(content)
            assert route.exists()
            original=route.read_text()
            route.write_text(original.replace("127.0.0.1","localhost"))
            call("uninstall","conflict")
            route.write_text(original)
            subprocess.check_call([launcher,"send","retained"],env=env,stdout=subprocess.DEVNULL)
            stopped=call("stop")
            assert stopped["installed"] and not stopped["running"] and stopped["url"] is None
            assert not unit.exists() and not route.exists() and not (home/"pid").exists()
            assert stopped==call("status")==call("stop")
            assert launcher.exists() and (data/"hub.sqlite").exists()
            assert active==call("start")
            conn=HTTPConnection("127.0.0.1",port,timeout=5)
            conn.request("GET","/v1/rooms/chat/messages",headers={"Tailscale-User-Login":"owner@example.invalid"})
            assert "retained" in [m["text"] for m in json.loads(conn.getresponse().read())["messages"]]
            conn.close()
            assert empty==call("uninstall")==call("uninstall")==call("status")
            assert (data/"hub.sqlite").exists() and not launcher.exists()
            assert not unit.exists() and not route.exists()
            print("desktop lifecycle, ownership, rollback and retention passed")
        finally:
            if (home/"pid").exists():
                try: os.kill(int((home/"pid").read_text()),signal.SIGTERM)
                except ProcessLookupError: pass

# Speaks ACP like each CLI does while it stays running: Antigravity itself, the
# others as their adapter. The CLI itself only says whether it is signed in.
fake=r'''
import json, os, pathlib, sys, time
args=sys.argv[1:]
name=pathlib.Path(sys.argv[0]).name
root=pathlib.Path.home()
if args==["auth","status"]: print(json.dumps({"loggedIn":True,"email":"private@example.invalid"})); sys.exit()
if args==["login","status"]: print("Not logged in",file=sys.stderr); sys.exit(1)
command=os.environ.get("PI_ACP_PI_COMMAND","")
engine={"claude-agent-acp":"claude","codex-acp":"codex","agy":"agy"}.get(name) or ("omo" if command.endswith("omo-acp") else "pi" if name=="pi-acp" else None)
if engine is None or engine=="agy" and args[:1]!=["acp"]: sys.exit(1)
session=engine+"1"
state={"loaded":None,"n":0,"mode":None}
# Codex as the assistant only answers in its read-only mode.
modes={"currentModeId":"agent","availableModes":[{"id":x} for x in ("read-only","agent","agent-full-access")]} if engine=="codex" else None
def log_mode(mode): state["mode"]=mode
def log(**v):
    with (root/"runs").open("a") as f: f.write(json.dumps({"name":engine,"pid":os.getpid(),"args":args,"loaded":state["loaded"],"mode":state["mode"],**v})+"\n")
def out(v):
    v["jsonrpc"]="2.0"
    print(json.dumps(v),flush=True)
def read():
    line=sys.stdin.readline()
    if not line: sys.exit()
    return json.loads(line)
def prompt():
    # The next message, as text. Protocol traffic is answered on the way.
    while True:
        v=read()
        m=v.get("method")
        if m=="initialize": out({"id":v["id"],"result":{"protocolVersion":1,"agentCapabilities":{"loadSession":True}}})
        elif m=="session/new": out({"id":v["id"],"result":{"sessionId":session,"modes":modes}})
        elif m=="session/set_mode": log_mode(v["params"]["modeId"]); out({"id":v["id"],"result":{}})
        elif m=="session/load":
            if (root/"forgot").exists():
                (root/"forgot").unlink()
                out({"id":v["id"],"error":{"code":-32002,"message":"Resource not found"}})
            else:
                assert v["params"]["sessionId"]==session
                state["loaded"]=session
                out({"id":v["id"],"result":{"modes":modes}})
        elif m=="session/prompt": return v["id"],v["params"]["prompt"][0]["text"]
        else: raise AssertionError(v)
def permit(command):
    state["n"]+=1; key=state["n"]
    out({"id":key,"method":"session/request_permission","params":{"sessionId":session,
        "toolCall":{"toolCallId":"t%d"%key,"kind":"execute","title":"Run","rawInput":{"command":command}},
        "options":[{"optionId":"yes","kind":"allow_once","name":"Allow"},{"optionId":"no","kind":"reject_once","name":"Reject"}]}})
    v=read(); assert v["id"]==key and "method" not in v
    return v["result"]["outcome"].get("optionId")=="yes"
def reply(id,text,error=None):
    if error: return out({"id":id,"error":{"code":-32003,"message":error}})
    out({"method":"session/update","params":{"sessionId":session,"update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":text}}}})
    out({"id":id,"result":{"stopReason":"end_turn"}})
while True:
    id,text=prompt()
    log(prompt=text)
    said=text.split("Event: ")[1]
    # A message sent during a turn comes as the next turn.
    if "while you were working" in text: reply(id,"later "+json.loads(said)["text"])
    elif "LIMIT" in said: reply(id,"","usage limit")
    elif "CRASH" in said: sys.exit(1)
    elif "PERMIT" in said: reply(id,"allowed" if permit("touch secret.txt") else "refused")
    elif "SLOW" in said:
        time.sleep(1.5)
        reply(id,"slow done")
    else: reply(id,engine+" answer")
'''
ADAPTERS={"claude":"claude-agent-acp","codex":"codex-acp","omo":"pi-acp","pi":"pi-acp"}

def switching():
    # The owner changes the engine in the app. The conversation goes with it.
    with tempfile.TemporaryDirectory(dir="/tmp",prefix="modori-") as name:
        home=Path(name)
        tools=home/".local/bin"
        tools.mkdir(parents=True)
        for tool,code in {"launchctl":shim,"tailscale":shim,"claude":fake,"codex":fake,"claude-agent-acp":fake,"codex-acp":fake}.items():
            (tools/tool).write_text("#!"+sys.executable+"\n"+code.replace("@SLUG@",slug))
            (tools/tool).chmod(0o700)
        with socket.socket() as probe:
            probe.bind(("127.0.0.1",0))
            port=probe.getsockname()[1]
        assert port not in (17861,17862)
        env=dict(HOME=name,PATH=str(tools)+":/usr/bin:/bin",MODORI_PORT=str(port))
        def call(path,body=None):
            conn=HTTPConnection("127.0.0.1",port,timeout=15)
            try:
                conn.request("POST" if body else "GET","/v1/"+path,json.dumps(body) if body else None,{"Tailscale-User-Login":"owner@example.invalid","X-Modori-App":"1"})
                r=conn.getresponse()
                return r.status,json.loads(r.read() or "null")
            finally: conn.close()
        runs=lambda:[json.loads(x) for x in (home/"runs").read_text().splitlines()] if (home/"runs").exists() else []
        def send(text,engine,answer=None):
            count=len(runs())
            assert call("rooms/chat/send",{"text":text})[0]==200
            for _ in range(400):
                last=call("rooms/chat/messages")[1]["messages"][0]
                if len(runs())>count and last["author"]=="engine" and last["text"].endswith(answer or engine+" answer"): break
                time.sleep(.025)
            else: raise AssertionError("no answer")
            # The handover is recorded just before the answer is posted.
            run=runs()[-1]
            assert run["name"]==engine and len(runs())==count+1
            return run
        record="continuing a conversation"
        try:
            subprocess.run([binary,"install"],env={**env,"MODORI_ENGINE":"claude"},check=True,capture_output=True,timeout=40)
            # A new installation has the assistant.
            assert json.loads((home/("."+slug)/"settings.json").read_text())["assistant"] is True
            state=call("engines")[1]
            assert state["current"]=="claude" and state["changeable"]
            assert [(e["id"],e["installed"],e["signedIn"]) for e in state["engines"]]==[("claude",True,True),("codex",True,False),("omo",False,None),("pi",False,None),("agy",False,None)]
            assert "private" not in json.dumps(state)
            first=send("alpha","claude")
            assert record not in first["prompt"] and first["loaded"] is None
            pid=first["pid"]
            assert call("engines",{"engine":"omo"})[0]==409
            assert call("engines",{"engine":"codex"})[0]==200
            assert json.loads((home/("."+slug)/"settings.json").read_text())["engine"]=="codex"
            assert call("engine")[1]["provider"]=="codex"
            second=send("beta","codex")
            assert second["mode"]=="read-only"
            before=second["prompt"].split("Now: ")[0]
            assert record in before and '"text":"alpha"' in before and "claude answer" in before and "beta" not in before
            assert record not in send("gamma","codex")["prompt"]
            assert call("engines",{"engine":"claude"})[0]==200
            third=send("delta","claude")
            before=third["prompt"].split("Now: ")[0]
            assert third["loaded"]=="claude1" and third["pid"]!=pid
            assert all(x in before for x in ("beta","gamma","codex answer")) and '"text":"alpha"' not in before and "delta" not in before
            assert record not in send("last","claude")["prompt"]
            # An engine at its limit answers nothing. The next one still hears it.
            assert call("engines",{"engine":"codex"})[0]==200
            send("LIMIT one","codex","usage limit")
            assert call("engines",{"engine":"claude"})[0]==200
            assert "LIMIT one" in send("after","claude")["prompt"].split("Now: ")[0]
            assert record not in send("calm","claude")["prompt"]
            history=home/("."+slug)/"workspace/history/chat.jsonl"
            assert history.stat().st_mode&0o077==0
            print("engine choice and conversation handover passed")
        finally:
            if (home/"pid").exists():
                try: os.kill(int((home/"pid").read_text()),signal.SIGTERM)
                except ProcessLookupError: pass

def living(engine):
    # The CLI stays running: it hears messages while it works and asks for permissions in the chat.
    with tempfile.TemporaryDirectory(dir="/tmp",prefix="modori-") as name:
        home=Path(name)
        tools=home/".local/bin"
        tools.mkdir(parents=True)
        tools_for={"launchctl":shim,"tailscale":shim,engine:fake}
        if engine in ADAPTERS: tools_for[ADAPTERS[engine]]=fake
        for tool,code in tools_for.items():
            (tools/tool).write_text("#!"+sys.executable+"\n"+code.replace("@SLUG@",slug))
            (tools/tool).chmod(0o700)
        data=home/("."+slug)
        launcher=data/"launcher"/slug
        with socket.socket() as probe:
            probe.bind(("127.0.0.1",0))
            port=probe.getsockname()[1]
        assert port not in (17861,17862)
        env=dict(HOME=name,PATH=str(tools)+":/usr/bin:/bin",MODORI_PORT=str(port))
        # Without the assistant the AI has its own permissions.
        data.mkdir(parents=True)
        (data/"settings.json").write_text("{}")
        def call(path,body=None):
            conn=HTTPConnection("127.0.0.1",port,timeout=15)
            try:
                conn.request("POST" if body else "GET","/v1/"+path,json.dumps(body) if body else None,{"Tailscale-User-Login":"owner@example.invalid","X-Modori-App":"1"})
                r=conn.getresponse()
                assert r.status==200,(path,r.status)
                return json.loads(r.read() or "null")
            finally: conn.close()
        def until(method,what,seconds=10):
            for _ in range(seconds*40):
                if value:=method(): return value
                time.sleep(.025)
            raise AssertionError(engine+": "+what+" "+str([m.get("text") for m in page()[:4]]))
        runs=lambda:[json.loads(x) for x in (home/"runs").read_text().splitlines()]
        page=lambda room="chat":call(f"rooms/{room}/messages")["messages"]
        say=lambda text,room="chat":call(f"rooms/{room}/send",{"text":text})
        def heard(text,room="chat"):
            def found():
                m=page(room)[0]
                return m if m["author"]=="engine" and text in m["text"] else None
            return until(found,text)
        question=lambda:until(lambda:page()[0] if page()[0].get("question") and not page()[0].get("closed") else None,"question")
        def restart():
            for action in ("stop","start"): subprocess.run([binary,"hub",action,"--json"],env=env,check=True,capture_output=True,timeout=40)
        try:
            subprocess.run([binary,"install"],env=env,check=True,capture_output=True,timeout=40)
            say("one"); heard(engine+" answer")
            say("two"); until(lambda:len(runs())==2,"second run"); heard(engine+" answer")
            assert len({r["pid"] for r in runs()})==1
            # A message sent during the work is its own turn after it.
            say("SLOW"); until(lambda:len(runs())==3,"slow run")
            say("extra"); heard("later extra")
            assert any(m["text"]=="slow done" for m in page()[:4])
            # Pi has no permission system, so there is nothing to decide on.
            if engine!="pi":
                # The owner decides on a permission with a button.
                for index,answer in ((0,"allowed"),(1,"refused")):
                    say("PERMIT")
                    q=question()
                    assert q["question"]["options"]==["허락","거절"] and not q["question"]["other"] and "touch secret.txt" in q["text"]
                    # A local program can send an event. It is no approval, and waits for its own turn.
                    subprocess.run([launcher,"event",json.dumps({"kind":"button","channelId":"chat","messageId":q["id"],"key":q["question"]["key"],"label":"허락"})],env=env,capture_output=True)
                    time.sleep(.3)
                    assert page()[0]["id"]==q["id"] and not page()[0].get("closed")
                    call("rooms/chat/answer",{"messageId":q["id"],"indices":[index]})
                    until(lambda:any(m["text"]==answer for m in page()[:3]),answer)
                    heard(engine+" answer")
                assert len({r["pid"] for r in runs()})==1
                # An answer in words refuses it and reaches the engine.
                say("PERMIT WORDS")
                call("rooms/chat/answer",{"messageId":question()["id"],"text":"use b.txt"})
                heard("later use b.txt")
                assert len({r["pid"] for r in runs()})==1
            # A crash is reported and not repeated. The conversation goes on in a new process.
            count=len(runs())
            say("CRASH"); heard("끝까지 되지"); time.sleep(1)
            assert len(runs())==count+1
            say("after"); heard(engine+" answer")
            assert len({r["pid"] for r in runs()})==2
            assert runs()[-1]["loaded"]==engine+"1"
            if engine!="pi":
                # Nobody answers: the hub stops and starts in between.
                say("PERMIT"); q=question()
                restart()
                heard("허브가 다시 시작됐어요")
                call("rooms/chat/answer",{"messageId":q["id"],"indices":[0]})
                heard("이미 끝났어요")
            count=len(runs())
            settings=json.loads((data/"settings.json").read_text())
            # Without an answer it is refused, and an idle CLI is closed.
            (data/"settings.json").write_text(json.dumps({**settings,"permissionMinutes":.02,"idleMinutes":0}))
            restart()
            if engine=="pi":
                # Pi asks for nothing. It still closes when idle.
                say("idle"); until(lambda:len(runs())>count,"idle run"); heard(engine+" answer")
            else:
                say("PERMIT"); heard("refused")
                asked=[m for m in page() if m.get("question")][0]
                assert asked["closed"] and "거절로 처리" in asked["text"]
            def gone():
                try: os.kill(runs()[-1]["pid"],0)
                except ProcessLookupError: return True
            until(gone,"idle close")
            # The CLI no longer has the conversation: a new one is told the recent messages.
            (home/"forgot").touch()
            say("fresh"); heard(engine+" answer")
            assert runs()[-1]["loaded"] is None and '"text":"one"' in runs()[-1]["prompt"]
            until(lambda:json.loads((data/"engine.work").read_text())["started"]==[],"finished work")
            print(engine,"live messages, permissions, crash and restart passed")
        finally:
            if (home/"pid").exists():
                try: os.kill(int((home/"pid").read_text()),signal.SIGTERM)
                except ProcessLookupError: pass

# Each has a home folder and a port of its own.
from concurrent.futures import ThreadPoolExecutor
clis=["claude","codex","omo","pi","agy"]
with ThreadPoolExecutor(4) as pool:
    for done in [pool.submit(desktop),pool.submit(switching),*(pool.submit(living,x) for x in clis),*(pool.submit(check,x) for x in clis+["custom"])]:
        done.result()
