#!/usr/bin/env python3
"""Measures the app's memory and frames against a hub with made-up data.

  perf.py hub DIR                    start the hub and fill it (Ctrl-C stops it)
  perf.py memory mac APP [--runs 3]  phys_footprint of a release bundle, per screen
  perf.py memory android [--runs 3]  TOTAL PSS of the installed release build
  perf.py frames mac APP | android   frame times of a profile build

Build the app from app/tool/perf/main.dart. The hub needs
`cargo build -p modori-hub --features test-serve`.
"""
import json, os, random, re, socket, statistics, struct, subprocess, sys, tempfile, threading, time, urllib.request, zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OWNER, HUB_PORT, APP_PORT = "owner@example.invalid", 17989, 17991
SERVE_PORT = 17990  # what the app is built to open
PACKAGE = "org.example.modori"
WORDS = "오늘 회의 자료 정리 배포 확인 화면 그림 일정 메모 초안 검토 사진 여행 저녁 레시피 문서 수정 답장 준비 결과 측정 비교 목록".split()


def text(rng, n):
    return " ".join(rng.choice(WORDS) for _ in range(n)) + "."


def message(i):
    rng = random.Random(i)
    kind = i % 10
    if kind == 3:
        return f"## {text(rng, 3)}\n\n" + "\n".join(f"- **{rng.choice(WORDS)}** {text(rng, 8)}" for _ in range(5))
    if kind == 5:
        return f"{text(rng, 6)}\n\n```dart\n" + "\n".join(f"final value{j} = compute({j});" for j in range(8)) + "\n```"
    if kind == 7:
        return "| 항목 | 전 | 후 |\n|---|---:|---:|\n" + "\n".join(f"| {rng.choice(WORDS)} | {j} | {j * 2} |" for j in range(5))
    return "\n\n".join(text(rng, rng.randint(5, 40)) for _ in range(rng.randint(1, 3)))


def picture(path, i, side=2400):
    """A gradient with blocks: compresses like a photo of a wall, decodes like any 2400 px picture."""
    rng = random.Random(i)
    a, b = [rng.randrange(256) for _ in range(3)], [rng.randrange(256) for _ in range(3)]
    rows = bytearray()
    for y in range(side):
        t = y / side
        band = [int(a[c] * (1 - t) + b[c] * t) for c in range(3)]
        step = (y // 120 + i) % 5 * 8
        block = bytes(min(255, v + step) for v in band) * 120 + bytes(band) * 120
        rows += b"\0" + block * (side // 240)
    chunk = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", side, side, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(bytes(rows), 1)) + chunk(b"IEND", b""))


def serve():
    """Names the owner on every request, as Tailscale Serve does in front of a real hub."""
    def copy(a, b):
        try:
            while data := a.recv(65536):
                b.sendall(data)
        except OSError:
            pass
        for s in (a, b):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass

    def one(client):
        head = b""
        while b"\r\n\r\n" not in head:
            data = client.recv(65536)
            if not data:
                return client.close()
            head += data
        line, rest = head.split(b"\r\n", 1)
        hub = socket.create_connection(("127.0.0.1", HUB_PORT))
        hub.sendall(line + f"\r\nTailscale-User-Login: {OWNER}\r\nConnection: close\r\n".encode() + rest)
        threading.Thread(target=copy, args=(client, hub), daemon=True).start()
        copy(hub, client)

    listener = socket.create_server(("127.0.0.1", SERVE_PORT), backlog=64)
    while True:
        threading.Thread(target=one, args=(listener.accept()[0],), daemon=True).start()


class Hub:
    def __init__(self, home):
        self.home = home

    def start(self):
        # A workspace of its own: nothing here can reach the owner's hub or data.
        config = self.home / "hub.json"
        config.write_text(json.dumps({
            "profile": {"assistantId": "primary", "name": "모도리"},
            "extensions": [{"id": "perf", "name": "측정", "channels": [
                {"id": "long", "title": "긴 대화", "kind": "chat"}, {"id": "other", "title": "다른 대화", "kind": "chat"}, {"id": "photos", "title": "사진", "kind": "chat"}]}],
        }))
        self.server = subprocess.Popen(
            [ROOT / "target/debug/modori", "serve"], cwd=self.home, stdout=open(self.home / "log", "w"), stderr=subprocess.STDOUT,
            env={"PATH": "/usr/bin:/bin", "HOME": str(self.home), "MODORI_HOME": str(self.home), "MODORI_CONFIG": str(config),
                 "MODORI_PORT": str(HUB_PORT), "MODORI_OWNER": OWNER, "MODORI_DB": str(self.home / "hub.sqlite"),
                 "MODORI_SOCKET": str(self.home / "hub.sock"), "MODORI_ENGINE": "external", "MODORI_UPDATES": "0"})
        for _ in range(100):
            try:
                with socket.create_connection(("127.0.0.1", HUB_PORT), 1):
                    return
            except OSError:
                time.sleep(.1)
        raise SystemExit("the hub did not start: " + (self.home / "log").read_text())

    def post(self, path, body, files=()):
        args = ["curl", "-fsS", "--unix-socket", str(self.home / "hub.sock"), f"http://localhost/{path}"]
        if files:
            args += ["--form-string", "body=" + json.dumps(body)] + [a for f in files for a in ("-F", f"file=@{f}")]
            data = None
        else:
            args += ["-H", "Content-Type: application/json", "--data-binary", "@-"]
            data = json.dumps(body)
        return json.loads(subprocess.run(args, input=data, capture_output=True, text=True, check=True).stdout)

    def owner(self, room, words):
        request = urllib.request.Request(f"http://127.0.0.1:{HUB_PORT}/v1/rooms/{room}/send", json.dumps({"text": words}).encode(),
                                         {"Content-Type": "application/json", "Tailscale-User-Login": OWNER, "X-Modori-App": "1"})
        urllib.request.urlopen(request, timeout=10).read()

    def fill(self):
        for room, count in (("long", 300), ("other", 60), ("chat", 60)):
            for i in range(count):
                if i % 4 == 1:
                    try:
                        self.owner(room, text(random.Random(i), 9))
                        continue
                    except urllib.error.HTTPError:
                        pass
                self.post(f"rooms/{room}/send", {"text": message(i)})
        for i in range(100):
            file = self.home / f"photo-{i}.png"
            picture(file, i)
            self.post("rooms/photos/send", {"text": f"{i + 1}번째 사진"}, [file])
            file.unlink()
        made = self.post("spaces/create-html", {"title": "화면", "html": (ROOT / "hub/examples/hello.html").read_text()})
        (self.home / "space").write_text(made["id"])


class App:
    def __init__(self, target, bundle=None):
        self.target, self.bundle = target, bundle

    def open(self):
        if self.target == "mac":
            subprocess.run(["open", "-n", self.bundle], check=True)
        else:
            adb("reverse", f"tcp:{SERVE_PORT}", f"tcp:{SERVE_PORT}")
            adb("forward", f"tcp:{APP_PORT}", f"tcp:{APP_PORT}")
            adb("shell", "am", "force-stop", PACKAGE)
            adb("shell", "am", "start", "-W", "-n", f"{PACKAGE}/app.modori.MainActivity")
        for _ in range(150):
            try:
                if self("state").get("messages"):
                    break
            except (OSError, ValueError):
                pass
            time.sleep(.2)
        else:
            raise SystemExit("the app did not open")
        if self.target == "mac":
            name = Path(self.bundle).stem
            self.pid = int(subprocess.run(["pgrep", "-n", "-f", f"{self.bundle}/Contents/MacOS/"], capture_output=True, text=True).stdout)
        return self

    def __call__(self, what, **more):
        with socket.create_connection(("127.0.0.1", APP_PORT), 60) as s:
            s.sendall((json.dumps({"do": what, **more}) + "\n").encode())
            reply = json.loads(s.makefile().readline())
        if "error" in reply:
            raise SystemExit(f"{what}: {reply['error']}")
        return reply

    def memory(self):
        if self.target == "mac":
            out = subprocess.run(["footprint", str(self.pid)], capture_output=True, text=True).stdout
            value, unit = re.search(r"Footprint: ([\d.]+) (\w+)", out).groups()
            return float(value) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[unit]
        return int(re.search(r"TOTAL PSS:\s+(\d+)", adb("shell", "dumpsys", "meminfo", PACKAGE))[1]) / 1024

    def parts(self):
        if self.target == "android":
            out = adb("shell", "dumpsys", "meminfo", PACKAGE)
            return out[out.find("App Summary"):out.find("Objects")]
        out = subprocess.run(["footprint", str(self.pid)], capture_output=True, text=True).stdout
        return "\n".join(out.splitlines()[4:22])

    def hide(self, hidden):
        if self.target == "android":
            adb("shell", "input", "keyevent", "KEYCODE_HOME") if hidden else adb(
                "shell", "am", "start", "-n", f"{PACKAGE}/app.modori.MainActivity")
        else:
            name = "true" if hidden else "false"
            subprocess.run(["osascript", "-l", "JavaScript", "-e",
                            "ObjC.import('AppKit');const a=$.NSRunningApplication.runningApplicationWithProcessIdentifier(%d);%s"
                            % (self.pid, "a.hide" if hidden else "a.unhide;a.activateWithOptions(3)")], check=True, capture_output=True)

    def close(self):
        if self.target == "mac":
            subprocess.run(["kill", str(self.pid)])
        else:
            adb("shell", "am", "force-stop", PACKAGE)
        time.sleep(1.5)


def adb(*args):
    return subprocess.run(["adb", *args], capture_output=True, text=True, check=True).stdout


def scroll(app, times, dy):
    for _ in range(times):
        app("swipe", dy=dy, ms=90)
        time.sleep(.35)


def memory(app, hub, runs, parts):
    space = (hub.home / "space").read_text()
    rows = {}

    def note(name, wait=3):
        time.sleep(wait)
        rows.setdefault(name, []).append(app.memory())
        if parts and run == 0:
            print(f"\n[{name}] {app.memory():.1f}\n{app.parts()}", flush=True)

    for run in range(runs):
        app.open()
        note("첫 화면, 캐릭터 움직임", 5)
        note("첫 화면을 가만히 두면", 14)
        app.hide(True)
        note("첫 화면에서 뒤로 보냄", 6)
        app.hide(False)
        note("첫 화면으로 다시", 4)
        app("room", id="long")
        app("older", pages=5)
        note("긴 대화")
        scroll(app, 12, 500)
        note("긴 대화를 올려 본 뒤")
        app("room", id="photos")
        note("사진 대화")
        scroll(app, 12, 500)
        note("사진을 넘겨 본 뒤")
        note("사진 대화를 가만히 두면", 14)
        app("room", id=space)
        note("HTML 공간")
        app("room", id="chat")
        note("첫 화면 복귀")
        app.hide(True)
        note("HTML까지 본 뒤 뒤로 보냄", 6)
        app.hide(False)
        note("다시 앞으로", 4)
        app.close()
    print(f"\n{'상태':<24}{'중앙값':>8}  각 회 (MB)")
    for name, values in rows.items():
        print(f"{name:<24}{statistics.median(values):>8.1f}  {' '.join(f'{v:.1f}' for v in values)}")
    return rows


def frames(app, hub, runs):
    space = (hub.home / "space").read_text()
    result = {}

    def record(name, act):
        app("record")
        act()
        result.setdefault(name, []).extend(app("frames")["frames"])

    def switch():
        for room in ("other", "long", "chat", "other", "long", "chat"):
            app("room", id=room)
            time.sleep(.6)

    def send():
        for i in range(4):
            app("send", text=f"측정용으로 보내는 {i + 1}번째 글이에요")
            time.sleep(1)

    def reply():
        for i in range(3):
            hub.post("rooms/chat/typing-start", {"maxSec": 30})
            time.sleep(.8)
            made = hub.post("rooms/chat/send", {"text": message(i * 10)})
            for n in range(6):
                time.sleep(.12)
                hub.post("rooms/chat/edit", {"messageId": made["id"], "text": message(i * 10) + "\n\n" + text(random.Random(n), 8 * n + 4)})
            time.sleep(.6)

    def sheet():
        for _ in range(3):
            app("settings")
            time.sleep(.8)
            app("pop")
            time.sleep(.6)

    for run in range(runs):
        app.open()
        time.sleep(5)
        if run == 0:
            print(app("state"), flush=True)
        record("가만히(캐릭터)", lambda: time.sleep(4))
        app("room", id="long")
        app("older", pages=3)
        time.sleep(1)
        record("글 스크롤", lambda: (scroll(app, 8, 500), scroll(app, 8, -500)))
        app("room", id="photos")
        time.sleep(1)
        record("사진 스크롤", lambda: (scroll(app, 8, 500), scroll(app, 8, -500)))
        record("채널 전환", switch)
        record("보내기", send)
        record("답 받는 중", reply)
        record("시트 열기", sheet)
        app.close()
    print(f"{'동작':<16}{'프레임':>6}{'간격ms':>8}{'빌드p50':>8}{'p95':>7}{'최대':>7}{'래스터p50':>9}{'p95':>7}{'최대':>7}{'>8.33ms':>9}{'놓침':>9}")
    for name, rows in result.items():
        if not rows:
            continue
        rows.sort()
        # A longer gap is a rest between two actions, not a late frame.
        gaps = [b[0] - a[0] for a, b in zip(rows, rows[1:]) if b[0] - a[0] < 50000] or [0]
        usual = statistics.median(gaps)
        missed = sum(round(g / usual) - 1 for g in gaps) if usual else 0
        q = lambda k, p: sorted(r[k] for r in rows)[min(len(rows) - 1, int(len(rows) * p))] / 1000
        late = sum(max(r[1], r[2]) > 8333 for r in rows)
        print(f"{name:<16}{len(rows):>6}{statistics.median(gaps) / 1000:>8.1f}{q(1, .5):>8.2f}{q(1, .95):>7.2f}{q(1, 1):>7.2f}"
              f"{q(2, .5):>9.2f}{q(2, .95):>7.2f}{q(2, 1):>7.2f}{late:>5} {late / len(rows):>4.0%}{missed:>5} {missed / len(rows):>4.1%}")


def main():
    args = sys.argv[1:]
    runs = int(args[args.index("--runs") + 1]) if "--runs" in args else 3
    home = Path(os.environ.get("PERF_HOME", tempfile.gettempdir() + "/modori-perf"))
    hub = Hub(home)
    if args[0] == "hub":
        home.mkdir(parents=True, exist_ok=True)
        fresh = not (home / "space").exists()
        hub.start()
        if fresh:
            hub.fill()
        threading.Thread(target=serve, daemon=True).start()
        print("ready", flush=True)
        try:
            hub.server.wait()
        finally:
            hub.server.kill()
    elif args[0] in ("memory", "frames"):
        app = App(args[1], args[2] if args[1] == "mac" else None)
        memory(app, hub, runs, "--parts" in args) if args[0] == "memory" else frames(app, hub, runs)


if __name__ == "__main__":
    main()
