#!/usr/bin/env python3
"""Install a finished hub on this computer, use it and remove it again.

usage: scripts/test-install.py FOLDER_WITH_INSTALLER_AND_BINARY

For a throwaway computer. The installer, its checksum, the hub, the login service, the
database and the programs are real. Only three things are stand-ins: the download reads
FOLDER, tailscale answers without an account, and claude answers without an AI.
It stops when a hub is already here. Afterwards nothing it made is left.
"""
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
WINDOWS = os.name == "nt"
HOME = Path.home()
DATA = HOME / ".local/share" / SLUG
TOOLS = HOME / ".local/bin"
HUB = TOOLS / (SLUG + (".exe" if WINDOWS else ""))
MARK = HOME / f".{SLUG}-install-test"
STAND_IN = r'''
import json, os, pathlib, re, sys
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
    prompt = sys.stdin.buffer.read().decode("utf8", "replace")
    with (mark / "prompts").open("a", encoding="utf8") as log:
        log.write(prompt + "\n=====\n")
    said = [word for word in ("from-schedule", "from-program") if word in prompt]
    print(json.dumps({"result": "answer " + (said[-1] if said else "plain"), "session_id": "session1"}))
'''.replace("@SLUG@", SLUG)


def stand_in(name):
    script = MARK / "stand-in.py"
    script.write_text(STAND_IN, encoding="utf8")
    if WINDOWS:
        path = TOOLS / f"{name}.cmd"
        path.write_text(f'@"{sys.executable}" "{script}" {name} %*\r\n')
    else:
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
    if WINDOWS:
        # The installer's own text runs. Only the function it downloads with reads the folder.
        script = (f"function Invoke-WebRequest {{ param([switch]$UseBasicParsing, $Uri, $OutFile) "
                  f"Copy-Item -LiteralPath (Join-Path '{folder}' ($Uri -split '/')[-1]) -Destination $OutFile }}; "
                  f"iex (Get-Content -Raw -LiteralPath '{folder / 'install.ps1'}')")
        command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", script]
    else:
        command = ["sh", str(folder / "install.sh")]
    return subprocess.run(command, capture_output=True, timeout=120)


def status():
    return json.loads(hub("hub", "status", "--json"))


def check(folder):
    (MARK / "folder").write_text(str(folder))
    made = install(folder)
    output = made.stdout.decode("utf8", "replace")
    if made.returncode:
        raise SystemExit(f"The installer failed: {output} {made.stderr.decode('utf8', 'replace')}")
    assert "https://example.test.ts.net:17862" in output, output
    state = status()
    assert state["installed"] and state["running"] and state["engine"] == "claude", state
    print("ok installed and running", state["version"], flush=True)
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

    for action, running in (("stop", False), ("start", True)):
        hub("hub", action, "--json")
        assert status()["running"] is running, action
    print("ok stopped and started", flush=True)
    hub("uninstall")
    assert not HUB.exists() and not (MARK / "route").exists() and (DATA / "hub.sqlite").exists()
    print("ok removed, conversations kept", flush=True)


def main():
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_dir():
        raise SystemExit(__doc__)
    for path in (HUB, DATA, MARK):
        if path.exists():
            raise SystemExit(f"This is for a throwaway computer. Already here: {path}")
    MARK.mkdir()
    TOOLS.mkdir(parents=True, exist_ok=True)
    made = []
    try:
        for name in ("tailscale", "claude") if WINDOWS else ("tailscale", "claude", "curl"):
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
