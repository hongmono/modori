#!/usr/bin/env python3
"""Checks the app's test fixtures against a real hub, or writes them again with --write.

app/test/fixtures/hub holds an example installation. Its extensions, tasks, requests and
spaces are the example's own data: this program hands them to the hub as an extension
would. The hub then has to answer with exactly the files the app's tests read.

Build the hub first: cargo build -p modori-hub --features test-serve
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "app/test/fixtures"
NOW = "2026-12-11T03:00:00.000Z"
TYPING_UNTIL = 1796958060000
OWNER = "owner@example.invalid"


def read(name):
    return json.loads((FIXTURES / "hub" / f"{name}.json").read_text())


def task_file(task):
    return "task-" + re.sub(r"[^\w-]", "_", task["id"])


def provide():
    """The extension's side of the conversation: one JSON line in, one out."""
    dashboard = read("dashboard")
    answers = {
        "init": {},
        "refresh": dashboard["services"],
        "usage": dashboard["usage"],
        "tasks": [read(task_file(t)) for t in read("tasks")["tasks"]],
        "requests": read("requests")["requests"],
    }
    spaces = {s["id"]: s for s in read("spaces")["spaces"]}
    for line in sys.stdin:
        call = json.loads(line)
        answer = spaces.get(call["params"]["id"]) if call["method"] == "show" else answers.get(call["method"])
        print(json.dumps({"result": answer}), flush=True)


def installation():
    extensions = []
    for entry in read("extensions"):
        entry = {**entry, "managedSpaces": entry["spaces"]}
        if entry.get("icon", "").endswith(".png"):
            entry["icon"] = str(FIXTURES / "icons" / entry["icon"])
        extensions.append(entry)
    return {
        "profile": {"assistantId": "primary", "name": "모도리"},
        "provider": {"id": "example", "program": sys.executable, "args": [str(Path(__file__).resolve()), "--provide"]},
        "extensions": extensions,
    }


class Example:
    def __init__(self, binary, home):
        config = home / "hub.json"
        config.write_text(json.dumps(installation()))
        self.home = home
        self.server = subprocess.Popen(
            [binary, "serve"], cwd=home, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
            env={"PATH": os.environ["PATH"], "HOME": str(home), "MODORI_CONFIG": str(config), "MODORI_PORT": "0",
                 "MODORI_OWNER": OWNER, "MODORI_DB": str(home / "hub.sqlite"), "MODORI_SOCKET": str(home / "hub.sock")},
        )
        found = re.search(r"http://127\.0\.0\.1:\d+", self.server.stdout.readline())
        if not found:
            raise SystemExit("the hub did not start")
        self.base = found[0]

    def get(self, path):
        request = urllib.request.Request(f"{self.base}/v1/{path}", headers={"Tailscale-User-Login": OWNER})
        with urllib.request.urlopen(request, timeout=20) as reply:
            return json.load(reply)

    def engine(self, path, body):
        """What the assistant's own command line does."""
        reply = subprocess.run(
            ["curl", "-fsS", "--unix-socket", str(self.home / "hub.sock"), f"http://localhost/{path}",
             "-H", "Content-Type: application/json", "--data-binary", "@-"],
            input=json.dumps(body), capture_output=True, text=True, check=True,
        )
        return json.loads(reply.stdout)

    def stop(self):
        self.server.kill()
        self.server.wait()


def conversation(hub):
    hub.engine("rooms/chat/ask", {"key": "preview", "question": "어느 버전으로 올릴까요?",
                                  "options": ["첫 번째", "두 번째"], "multi": False, "other": True})
    hub.engine("rooms/alerts/send", {"text": "메일 · 새 메일이 왔어요."})
    hub.engine("rooms/alerts/send", {"text": "캘린더 · 내일 오전 회의"})
    pasta = hub.engine("rooms/recipe/forum-post", {"title": "버섯 크림 파스타", "text": "버섯을 볶아요.", "tags": ["양식"]})
    walk = hub.engine("rooms/videos/forum-post", {"title": "겨울 산책 영상", "text": "초안 준비했어요.", "tags": ["검수대기"]})
    hub.engine("rooms/chat/typing-start", {"maxSec": 60})
    listed = hub.get("rooms")
    # Row names and pictures the owner chose. The example has none.
    listed.pop("looks", None)
    listed["pages"] = {room["id"]: hub.get(f"rooms/{room['id']}/messages") for room in listed["rooms"]}
    # These questions stand for a hub from before input surfaces, where the app draws the
    # buttons itself. inputs.json holds the surfaces.
    for page in listed["pages"].values():
        for message in page["messages"]:
            message.pop("input", None)
    ids = {walk["threadId"]: "walk", pasta["threadId"]: "pasta"}
    text = re.sub(r"[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}",
                  lambda found: ids.setdefault(found[0], f"example-{len(ids)}"), json.dumps(listed, ensure_ascii=False))
    return json.loads(text)


def stable(value, started):
    """Times the hub took from the clock become the example's own time."""
    if isinstance(value, dict):
        return {k: TYPING_UNTIL if k == "typingUntil" and v else stable(v, started) for k, v in value.items()}
    if isinstance(value, list):
        return [stable(v, started) for v in value]
    if isinstance(value, str) and re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z", value):
        at = datetime.fromisoformat(value.replace("Z", "+00:00"))
        # The fixture's own dates can fall on today, but never in the seconds this takes.
        if 0 <= (at.timestamp() - started) < 120 and value != NOW:
            return NOW
    return value


def answers(binary):
    started = int(time.time())
    with tempfile.TemporaryDirectory(prefix="modori-example-") as folder:
        hub = Example(binary, Path(folder))
        try:
            files = {"dashboard": hub.get("dashboard"), "tasks": hub.get("tasks"), "requests": hub.get("requests")}
            for task in files["tasks"]["tasks"]:
                files[task_file(task)] = hub.get("tasks/" + urllib.parse.quote(task["id"], safe=""))
            files["spaces"] = {"spaces": [hub.get("spaces/" + s["id"]) for s in read("spaces")["spaces"]]}
            files["conversations"] = conversation(hub)
        finally:
            hub.stop()
    return {name: stable(value, started) for name, value in files.items()}


def main():
    args = sys.argv[1:]
    if args == ["--provide"]:
        return provide()
    write = "--write" in args
    paths = [a for a in args if a != "--write"]
    binary = Path(paths[0] if paths else ROOT / "target/debug/modori").resolve()
    if not binary.is_file():
        raise SystemExit("Build the hub first: cargo build -p modori-hub --features test-serve")
    made = answers(binary)
    # extensions is what the hub is given. inputs holds form examples written for the app's tests.
    expected = {p.stem for p in (FIXTURES / "hub").glob("*.json")} - {"extensions", "inputs"}
    changed = sorted(expected ^ made.keys() | {name for name in expected & made.keys() if read(name) != made[name]})
    if write:
        for name, value in made.items():
            (FIXTURES / "hub" / f"{name}.json").write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")
        print("wrote", ", ".join(changed) or "nothing new")
    elif changed:
        raise SystemExit("The hub no longer answers like app/test/fixtures/hub: " + ", ".join(changed)
                         + "\nIf the change is wanted, run this again with --write and test the app.")
    else:
        print(f"{len(made)} fixtures match the hub")


if __name__ == "__main__":
    main()
