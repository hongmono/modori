#!/usr/bin/env python3
"""Install a finished hub on this computer, use it and remove it again.

usage: scripts/test-install.py FOLDER_WITH_INSTALLER_AND_BINARY

For a throwaway computer. The installer, its checksum, the hub, the login service, the
database and the programs are real. Only three things are stand-ins: the download reads
FOLDER, tailscale answers without an account, and claude answers without an AI
through a stand-in of its ACP adapter.
It stops when a hub is already here. Afterwards nothing it made is left.
"""
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SLUG = json.loads((ROOT / "branding.json").read_text(encoding="utf8"))["slug"]
HOME = Path.home()
DATA = HOME / f".{SLUG}"
TOOLS = HOME / ".local/bin"
HUB = DATA / "launcher" / SLUG
# Where versions before 0.3.2 are.
FORMER = (HOME / ".local/share" / SLUG, TOOLS / HUB.name)
MARK = HOME / f".{SLUG}-install-test"
STAND_IN = r'''
import hashlib, json, os, pathlib, re, shutil, subprocess, sys
args = sys.argv[2:]
mark = pathlib.Path.home() / ".@SLUG@-install-test"
route = mark / "route"
if sys.argv[1] == "tailscale":
    if args[:1] == ["status"]:
        print(json.dumps({"BackendState": "Running", "Self": {"DNSName": "example.test.ts.net.", "UserID": 1},
                          "User": {"1": {"LoginName": "owner@example.invalid"}}}))
    elif args == ["serve", "status", "--json"]:
        print(route.read_text() if route.exists() else "{}")
    elif args[-1] == "off":
        route.unlink()
    else:
        port = args[2].split("=")[1]
        route.write_text(json.dumps({"Web": {f"example.test.ts.net:{port}": {"Handlers": {"/": {"Proxy": args[3]}}}},
                                     "TCP": {port: {"HTTPS": True}}}))
elif sys.argv[1] == "curl":
    name = args[args.index("-o") - 1].rsplit("/", 1)[1]
    pathlib.Path(args[-1]).write_bytes((pathlib.Path((mark / "folder").read_text()) / name).read_bytes())
else:
    def answer(prompt):
        with (mark / "prompts").open("a", encoding="utf8") as log:
            log.write(prompt + "\n=====\n")
        if "which-command" in prompt:
            # The command the assistant finds, and whether it can check an extension with it.
            path = shutil.which("@SLUG@")
            done = subprocess.run([path, "extensions"], capture_output=True)
            (mark / "command.new").write_text(json.dumps({"sha256": hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest(),
                "code": done.returncode, "out": done.stdout.decode("utf8", "replace")}))
            os.replace(mark / "command.new", mark / "command")
        said = [word for word in ("from-schedule", "from-program") if word in prompt]
        return "answer " + (said[-1] if said else "plain")

    def out(value):
        print(json.dumps(value), flush=True)

    if sys.argv[1] == "claude-agent-acp":
        # The hub keeps Claude Code's ACP adapter running and speaks JSON-RPC, one message per line.
        assert os.environ.get("CLAUDE_CODE_EXECUTABLE"), "The adapter is told where claude is"
        for line in sys.stdin:
            message = json.loads(line) if line.strip() else {}
            method = message.get("method")
            if method == "initialize":
                out({"jsonrpc": "2.0", "id": message["id"],
                     "result": {"protocolVersion": 1, "agentCapabilities": {"loadSession": True}}})
            elif method == "session/new":
                out({"jsonrpc": "2.0", "id": message["id"], "result": {"sessionId": "session1"}})
            elif method == "session/load":
                out({"jsonrpc": "2.0", "id": message["id"], "result": {}})
            elif method == "session/prompt":
                prompt = "\n".join(part.get("text", "") for part in message["params"]["prompt"])
                out({"jsonrpc": "2.0", "method": "session/update", "params": {"sessionId": "session1", "update": {
                    "sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": answer(prompt)}}}})
                out({"jsonrpc": "2.0", "id": message["id"], "result": {"stopReason": "end_turn"}})
            elif method and "id" in message:
                out({"jsonrpc": "2.0", "id": message["id"], "error": {"code": -32601, "message": "Method not found"}})
    elif "stream-json" in args:
        # A hub before 0.2.19 keeps claude itself running and speaks one JSON line per message;
        # the update test starts from the published one.
        out({"type": "system", "subtype": "init", "session_id": "session1"})
        for line in sys.stdin:
            message = json.loads(line) if line.strip() else {}
            if message.get("type") != "user":
                continue
            out({"type": "user", "isReplay": True, "uuid": message.get("uuid"), "message": message.get("message")})
            prompt = message["message"]["content"]
            if not isinstance(prompt, str):
                prompt = "\n".join(part.get("text", "") for part in prompt if isinstance(part, dict))
            out({"type": "result", "result": answer(prompt), "is_error": False, "session_id": "session1"})
'''.replace("@SLUG@", SLUG)


def stand_in(name):
    script = MARK / "stand-in.py"
    script.write_text(STAND_IN, encoding="utf8")
    path = TOOLS / name
    path.write_text(f'#!/bin/sh\nexec "{sys.executable}" "{script}" {name} "$@"\n')
    path.chmod(0o700)
    return path


def hub(*args):
    done = subprocess.run([HUB, *args], capture_output=True, timeout=60)
    out = done.stdout.decode("utf8", "replace")
    if done.returncode:
        raise SystemExit(f"{args} failed: {out} {done.stderr.decode('utf8', 'replace')}")
    return out


def wait(what, ready, seconds):
    end = time.time() + seconds
    while time.time() < end:
        if ready():
            print("ok", what, flush=True)
            return
        time.sleep(0.5)
    raise SystemExit(f"Not seen in {seconds} seconds: {what}")


def install(folder):
    # Named, so that the hub uses the stand-in and fetches no AI of its own.
    env = {**os.environ, "MODORI_ENGINE": "claude"}
    return subprocess.run(["sh", str(folder / "install.sh")], env=env, capture_output=True, timeout=120)


def status():
    return json.loads(hub("hub", "status", "--json"))


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def same_command(binary):
    """The assistant must find the version that is running, with the command that checks its files."""
    (MARK / "command").unlink(missing_ok=True)
    hub("event", json.dumps({"name": "which-command"}))
    wait("the assistant runs its command", (MARK / "command").exists, 60)
    found = json.loads((MARK / "command").read_text())
    assert found["sha256"] == sha256(binary), "The assistant found another version"
    assert found["code"] == 0 and json.loads(found["out"])["problems"] == [], found
    print("ok the assistant has the running version", flush=True)


def home():
    """What lies in the home folder, and in the folders of it that a system keeps for programs."""
    places = [HOME, *(HOME / x for x in (".local", ".local/bin", ".local/share", ".config", "Library/LaunchAgents"))]
    return {str(p.relative_to(HOME)) for place in places if place.is_dir() for p in place.iterdir()}


def check(folder):
    (MARK / "folder").write_text(str(folder))
    before = home()
    made = install(folder)
    output = made.stdout.decode("utf8", "replace")
    if made.returncode:
        raise SystemExit(f"The installer failed: {output} {made.stderr.decode('utf8', 'replace')}")
    assert "https://example.test.ts.net:17862" in output, output
    state = status()
    assert state["installed"] and state["running"] and state["engine"] == "claude", state
    print("ok installed and running", state["version"], flush=True)
    new = sorted(home() - before)
    print("New in the home folder:", ", ".join(new), flush=True)
    # The first service of a user makes the folder above it.
    allowed = {DATA.name, "Library/LaunchAgents", f"Library/LaunchAgents/app.{SLUG}.hub.plist"}
    assert DATA.name in new and set(new) <= allowed, new
    assert install(folder).returncode, "A second install must not replace the first"
    print("ok a second install is refused", flush=True)

    prompts = lambda: (MARK / "prompts").read_text(encoding="utf8") if (MARK / "prompts").exists() else ""
    sent = json.loads(hub("send", "hello"))
    assert sent["id"]
    hub("event", json.dumps({"name": "sample"}))
    wait("an event reaches the AI", lambda: "sample" in prompts(), 30)

    # What the assistant writes when it is asked in the chat.
    work = DATA / "workspace"
    (work / "programs/test").mkdir(parents=True)
    (work / "programs/test/main.py").write_text("print('from-program', flush=True)\n")
    (work / "extensions/test.json").write_text(json.dumps({
        "name": "Test", "channels": [{"id": "test", "title": "Test"}],
        "program": {"run": [sys.executable, "main.py"], "every": 1, "gather": 0, "prompt": "Say it"}}))
    listed = json.loads(hub("extensions"))
    assert listed["problems"] == [], listed
    wait("a program wakes the AI", lambda: "from-program" in prompts(), 150)
    soon = time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(time.time() + 3))
    (work / "schedules.json").write_text(json.dumps([{"id": "soon", "title": "Soon", "prompt": "from-schedule", "at": soon}]))
    assert json.loads(hub("schedules"))["problems"] == []
    wait("a schedule wakes the AI", lambda: "from-schedule" in prompts(), 90)
    (work / "extensions/test.json").unlink()

    same_command(HUB)
    hub("hub", "stop", "--json")
    assert status()["running"] is False
    # An earlier version is left there, and still in use.
    linked = DATA / "bin" / HUB.name
    linked.unlink()
    linked.write_bytes(HUB.read_bytes() + b"earlier")
    linked.chmod(0o700)
    other = MARK / "other"
    env = {**os.environ, "MODORI_HOME": str(other), "MODORI_PORT": "17963", "MODORI_OWNER": "owner@example.invalid",
           "MODORI_ENGINE": "external", "MODORI_UPDATES": "0"}
    busy = subprocess.Popen([linked, "serve"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        wait("an earlier version is in use", (other / "hub.sqlite").exists, 30)
        assert busy.poll() is None
        hub("hub", "start", "--json")
        assert status()["running"]
        print("ok stopped and started", flush=True)
        same_command(HUB)
    finally:
        busy.kill()
        busy.wait()
    hub("uninstall")
    assert not HUB.exists() and not (MARK / "route").exists() and (DATA / "hub.sqlite").exists()
    print("ok removed, conversations kept", flush=True)


def main():
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_dir():
        raise SystemExit(__doc__)
    for path in (HUB, DATA, *FORMER, MARK):
        if path.exists():
            raise SystemExit(f"This is for a throwaway computer. Already here: {path}")
    MARK.mkdir()
    TOOLS.mkdir(parents=True, exist_ok=True)
    made = []
    try:
        for name in ("tailscale", "claude", "claude-agent-acp", "curl"):
            if (TOOLS / name).exists():
                raise SystemExit(f"{TOOLS / name} is already here")
            made.append(stand_in(name))
        os.environ["PATH"] = str(TOOLS) + os.pathsep + os.environ["PATH"]
        check(Path(sys.argv[1]).resolve())
    finally:
        if HUB.exists():
            log = DATA / "hub.log"
            if log.exists():
                print(log.read_text(errors="replace")[-3000:], file=sys.stderr)
            subprocess.run([HUB, "uninstall"], capture_output=True)
        for path in made:
            path.unlink(missing_ok=True)
        shutil.rmtree(DATA, ignore_errors=True)
        shutil.rmtree(MARK, ignore_errors=True)
    print(platform.system(), platform.machine(), "install test passed")


if __name__ == "__main__":
    main()
