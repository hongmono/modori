#!/usr/bin/env python3
"""One release for the install command, the hub and the apps, on a local stand-in for GitHub.

The stand-in keeps real releases: drafts stay hidden, "latest" redirects to a tag and the
tag to a storage address, and a moved repository redirects from its old name. The published
files are read by the real installer, a real hub with its update client, and the app core.
Only host names and the signing key differ, in a temporary copy of the source.
Needs OpenSSL 3 and the Cargo cache. Runs offline on macOS.
"""
import base64
import hashlib
import importlib.util
import json
import os
import platform
import plistlib
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import zipfile
from http.client import HTTPConnection
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import urlopen

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[1]
NEW, OLD_HUB, MOVED = "example/modori", "example/modori-hub", "former/modori"
ARCH = "arm64" if platform.machine() in ("arm64", "aarch64") else "x64"
HOST = f"modori-macos-{ARCH}"
OLD_PATH = "download/hub-v{}/{}"  # what the hub published as 0.1.0 asks for


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


class GitHub:
    """Releases in a folder. The same state answers web requests and the `gh` command."""

    def __init__(self, root):
        self.root, self.uploads_left = root, None
        self.state = {NEW: {}, OLD_HUB: {}}
        self.latest = {}
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def go(self, to):
                self.send_response(302)
                self.send_header("Location", to)
                self.end_headers()

            def do_GET(self):
                path = self.path.strip("/").split("/")
                if path[0] == "stored":
                    data = (outer.root / "/".join(path[1:])).read_bytes()
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(data)))
                    self.end_headers()
                    return self.wfile.write(data)
                repo, rest = "/".join(path[:2]), path[2:]
                if repo == MOVED:
                    return self.go(f"/{NEW}/{'/'.join(rest)}")
                tag = None
                if rest[:3] == ["releases", "latest", "download"]:
                    tag = outer.latest.get(repo)
                    if tag:
                        return self.go(f"/{repo}/releases/download/{tag}/{rest[3]}")
                elif rest[:2] == ["releases", "download"]:
                    tag = rest[2]
                release = outer.state.get(repo, {}).get(tag)
                if release and not release["draft"] and (outer.root / repo / tag / rest[-1]).is_file():
                    return self.go(f"/stored/{repo}/{tag}/{rest[-1]}")
                self.send_error(404)

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.base = f"http://127.0.0.1:{self.server.server_port}"

    def gh(self, args):
        """The parts of `gh release` that public-release.py uses."""
        words = [a for a in args if not a.startswith("--")]
        repo = args[args.index("--repo") + 1]
        releases = self.state[repo]
        action = args[1]
        tag = words[2] if len(words) > 2 and words[2] in releases or action == "create" else None
        if action == "view" and "tagName" in args:
            return 0, json.dumps({"tagName": self.latest[repo]}), ""
        if action == "create":
            assert "--draft" in args and "--verify-tag" in args, "a release must start as a draft"
            releases[tag] = {"draft": True}
            (self.root / repo / tag).mkdir(parents=True)
            return 0, "", ""
        if not tag:
            return 1, "", "release not found"
        folder = self.root / repo / tag
        if action == "view":
            return 0, json.dumps({"isDraft": releases[tag]["draft"], "assets": [
                {"name": p.name, "digest": "sha256:" + sha(p), "state": "uploaded"} for p in sorted(folder.iterdir())]}), ""
        if action == "download":
            for name in [args[i + 1] for i, a in enumerate(args) if a == "--pattern"]:
                shutil.copy(folder / name, args[args.index("--dir") + 1])
            return 0, "", ""
        if action == "upload":
            for path in [Path(a) for a in args if a.startswith("/")]:
                if self.uploads_left == 0:
                    return 1, "", "connection lost"
                if self.uploads_left:
                    self.uploads_left -= 1
                shutil.copy(path, folder / path.name)
            return 0, "", ""
        assert action == "edit" and "--draft=false" in args and "--latest" in args
        releases[tag]["draft"] = False
        self.latest[repo] = tag
        return 0, "", ""

    def fetch(self, path):
        with urlopen(self.base + "/" + path) as reply:
            return reply.read()

    def hidden(self, path):
        try:
            self.fetch(path)
        except HTTPError as error:
            return error.code == 404
        return False


def set_hub_version(source, version):
    for name, before in (("crates/modori-hub/Cargo.toml", ""), ("Cargo.lock", 'name = "modori-hub"\n')):
        path = source / name
        text, found = re.subn(f'^{before}version = "[^"]+"$', f'{before}version = "{version}"', path.read_text(encoding="utf8"), flags=re.M)
        assert found == 1, name
        path.write_text(text, encoding="utf8")


def copy_source(dest, version, public, hub_releases, server, old, app=None):
    """The committed sources as build-public.sh prepares them, talking to the stand-in."""
    for name in ("crates", "skills", "docs", "hub/examples", "app/assets/character", "branding", "scripts"):
        shutil.copytree(REPO / name, dest / name, ignore=shutil.ignore_patterns("target", "__pycache__"), dirs_exist_ok=True)
    for name in ("Cargo.toml", "Cargo.lock", "branding.json"):
        shutil.copy(REPO / name, dest / name)
    (dest / "app/pubspec.yaml").write_text(f"name: modori\nversion: {app or version}+7\n")
    set_hub_version(dest, version)
    brand = json.loads((dest / "branding.json").read_text(encoding="utf8"))
    brand.update(slug="modori", nameEn="Modori", appReleases=NEW, hubReleases=hub_releases, hubUpdateKey=public)
    (dest / "branding.json").write_text(json.dumps(brand, ensure_ascii=False), encoding="utf8")
    module = dest / "crates/modori-hub/src/update.rs"
    text = module.read_text(encoding="utf8")
    changes = [("https://github.com/{RELEASES}", server + "/{RELEASES}"), (".https_only(true)", ".https_only(false)")]
    if old:
        changes.append(("download/v{}/{}", OLD_PATH))
    for before, after in changes:
        assert text.count(before) == 1, before
        text = text.replace(before, after)
    module.write_text(text, encoding="utf8")


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main(base):
    github = GitHub(base / "github")
    key = subprocess.check_output(["openssl", "genpkey", "-algorithm", "ED25519"])
    public = base64.b64encode(subprocess.check_output(["openssl", "pkey", "-pubout", "-outform", "DER"], input=key)[-32:]).decode()
    (base / "key.pem").write_bytes(key)

    def build(version, hub_releases=NEW, old=False, app=None):
        source = base / "source"
        shutil.rmtree(source, ignore_errors=True)
        source.mkdir()
        copy_source(source, version, public, hub_releases, github.base, old, app)
        env = dict(os.environ, CARGO_TARGET_DIR=str(base / "target"), CARGO_PROFILE_DEV_DEBUG="0")
        subprocess.run(["cargo", "build", "--offline", "--locked", "-q", "-p", "modori-hub", "--features", "test-serve"], cwd=source, env=env, check=True)
        dest = base / f"hub-{version}"
        shutil.copy(base / "target/debug/modori", dest)
        kept = base / f"source-{version}-{app}"
        source.rename(kept)
        return dest, kept

    def release(version, hub=None, app=None):
        """What a maintainer holds before publishing. The other hub gets a stand-in with the same strings.
        `hub` or `app` is the earlier version of the part that is not new."""
        built, source = build(hub or version, app=app or version)
        tool = load(source / "scripts/public-release.py", "release_" + version.replace(".", "_"))
        folder = source / "dist/modori"
        folder.mkdir(parents=True)
        if not hub:
            for name in tool.BINARIES:
                if name == HOST:
                    shutil.copy(built, folder / name)
                else:
                    (folder / name).write_bytes(f"{name} {NEW} {version}".encode())
            subprocess.run(["sh", "scripts/package-kit.sh", f"https://github.com/{NEW}/releases/download/v{version}"], cwd=source, check=True, stdout=subprocess.DEVNULL)
            subprocess.run([sys.executable, "-B", "scripts/sign-hub-update.py", f"v{version}", folder], cwd=source, check=True,
                           env={**os.environ, "MODORI_HUB_SIGNING_KEY": str(base / "key.pem")})
        if not app:
            for name in ("modori.apk", "modori-macos.zip", "modori-macos.dmg"):
                (folder / name).write_bytes(f"{name} {version}".encode())
        # Reading a signed APK and a notarized app needs real ones.
        read_mac, tool.ON_MAC = tool.mac, True
        tool.read_mac = read_mac
        tool.PACKAGES = {name: (package, lambda path: (app or version, 7)) for name, (package, _) in tool.PACKAGES.items()}
        tool.disk_image = lambda path: (app or version, 7)

        def run(*args, **_):
            code, out, err = github.gh([str(a) for a in args][1:])
            if code:
                raise subprocess.CalledProcessError(code, args, stderr=err)
            return out.encode()

        real = subprocess.run

        class Gh:
            PIPE, DEVNULL, CalledProcessError = subprocess.PIPE, subprocess.DEVNULL, subprocess.CalledProcessError

            @staticmethod
            def run(args, **options):
                if args[0] != "gh":
                    return real(args, **options)
                code, out, err = github.gh([str(a) for a in args][1:])
                return subprocess.CompletedProcess(args, code, out.encode(), err.encode())

        tool.run, tool.subprocess = run, Gh
        tool.prepare("v" + version, folder)
        return tool, folder

    def refused(action):
        try:
            action()
        except SystemExit as problem:
            assert problem.code, "stopped without a reason"
            return str(problem.code)
        raise AssertionError("an incomplete release was accepted")

    # 1. A release with a missing or foreign file never leaves the maintainer's computer.
    tool, folder = release("1.1.0")
    names = tool.HUB + tool.APPS
    for name in names:
        hidden = folder.parent / name
        (folder / name).rename(hidden)
        assert name in refused(lambda: tool.publish("v1.1.0", folder))
        hidden.rename(folder / name)
    for name in ("modori.apk", "modori-macos.zip", HOST, "install.sh", "SHA256SUMS", "release.json", "hub-update.json"):
        original = (folder / name).read_bytes()
        (folder / name).write_bytes(original.replace(b"1.1.0", b"1.0.9") if name in ("install.sh", "release.json") else original[:-9] + b"corrupted")
        try:
            refused(lambda: tool.publish("v1.1.0", folder))
        except (ValueError, KeyError):
            pass  # unreadable JSON stops it as well
        (folder / name).write_bytes(original)
    refused(lambda: tool.publish("v1.2.0", folder))
    (folder / "extra.txt").write_text("x")
    assert "extra.txt" in refused(lambda: tool.publish("v1.1.0", folder))
    (folder / "extra.txt").unlink()
    assert not github.state[NEW]
    # Where Apple's signatures cannot be read, only what a Mac has put in the draft goes out.
    tool.ON_MAC = False
    assert "no draft" in refused(lambda: tool.publish("v1.1.0", folder))
    for action in ("prepare", "check", "draft"):
        assert "needs a Mac" in refused(lambda: tool.main([action, "v1.1.0", str(folder)]))
    with tempfile.TemporaryDirectory() as made:
        app = Path(made) / "app.zip"
        for name, want in ((tool.BRAND["bundleId"], None), ("org.example.other", "org.example.other")):
            with zipfile.ZipFile(app, "w") as z:
                z.writestr("Modori.app/Contents/Info.plist", plistlib.dumps(
                    {"CFBundleIdentifier": name, "CFBundleShortVersionString": "1.1.0", "CFBundleVersion": "7"}))
                z.writestr("Modori.app/Contents/Frameworks/A.framework/Resources/Info.plist", b"")
            if want:
                assert want in refused(lambda: tool.read_mac(app))
            else:
                assert tool.read_mac(app) == ("1.1.0", 7)
    tool.ON_MAC = True
    # 2. An interrupted upload leaves a draft that nobody sees. Running it again finishes the same draft.
    latest = f"{NEW}/releases/latest/download/"
    github.uploads_left = 5
    try:
        tool.publish("v1.1.0", folder)
        raise AssertionError("the upload should have stopped")
    except subprocess.CalledProcessError:
        pass
    assert github.state[NEW]["v1.1.0"]["draft"] and all(github.hidden(latest + n) for n in names)
    assert all(github.hidden(f"{NEW}/releases/download/v1.1.0/{n}") for n in names)
    github.uploads_left = None
    tool.ON_MAC = False
    assert "differs" in refused(lambda: tool.publish("v1.1.0", folder)), "a half draft was filled without a Mac"
    tool.ON_MAC = True
    # A draft can be filled and checked without publishing it.
    assert tool.draft("v1.1.0", folder) == NEW
    assert {p.name for p in (github.root / NEW / "v1.1.0").iterdir()} == set(names)
    tool.ON_MAC = False
    assert github.state[NEW]["v1.1.0"]["draft"] and all(github.hidden(latest + n) for n in names)
    tool.publish("v1.1.0", folder)
    assert all(github.fetch(latest + n) == (folder / n).read_bytes() for n in names)
    assert "already published" in refused(lambda: tool.publish("v1.1.0", folder))
    print(f"Incomplete, changed and interrupted releases stayed hidden. {len(names)} files published together")

    # 3. The install command, also through the former address of the repository.
    def install(repo, version):
        home = Path(tempfile.mkdtemp(dir=base))
        tools = home / ".local/bin"
        tools.mkdir(parents=True)
        # Only the host name differs from the printed command. Nothing is installed: Tailscale is "offline".
        (tools / "curl").write_text(f"""#!{sys.executable}
import os, sys
args = [a.replace("https://github.com", "{github.base}") for a in sys.argv[1:] if a not in ("--proto", "--proto-redir", "=https")]
os.execv("/usr/bin/curl", ["curl", "--noproxy", "*", *args])
""")
        for name in ("tailscale", "launchctl", "claude"):
            (tools / name).write_text("#!/bin/sh\nexit 1\n")
        for path in tools.iterdir():
            path.chmod(0o700)
        done = subprocess.run(["sh", "-c", f"curl -fsSL https://github.com/{repo}/releases/latest/download/install.sh | sh"],
                              env={"HOME": str(home), "PATH": f"{tools}:/usr/bin:/bin", "TMPDIR": str(home)}, capture_output=True, text=True, timeout=60)
        # This sentence comes from the downloaded hub, after the checksum matched.
        assert "Tailscale" in done.stderr + done.stdout, done.stderr
        assert not (tools / "modori").exists()
    install(NEW, "1.1.0")
    install(MOVED, "1.1.0")
    print("The install command downloaded, checked and started the hub, also from the former address")

    # 4. Android and Mac apps.
    def apps(repo, code=7):
        subprocess.run(["cargo", "test", "--offline", "--locked", "-q", "-p", "modori-core", "public_builds_update_from_a_served_release", "--", "--ignored"],
                       cwd=REPO, check=True, stdout=subprocess.DEVNULL,
                       env={**os.environ, "MODORI_TEST_RELEASES": f"{github.base}/{repo}/releases", "MODORI_TEST_CODE": str(code)})
    apps(NEW)
    apps(MOVED)
    print("The Android and Mac update files matched their checksums")

    # 5. An installed 0.1.0 knows only the old hub repository. The bridge release copies the hub files there.
    old, _ = build("0.1.0", OLD_HUB, old=True)
    bridge = github.root / OLD_HUB / "hub-v1.1.0"
    bridge.mkdir(parents=True)
    for name in tool.HUB:
        shutil.copy(folder / name, bridge / name)
    github.state[OLD_HUB]["hub-v1.1.0"] = {"draft": False}
    github.latest[OLD_HUB] = "hub-v1.1.0"
    install(OLD_HUB, "1.1.0")
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    home = base / "home"
    home.mkdir()
    env = dict(HOME=str(home), MODORI_HOME=str(home / "data"), MODORI_PORT=str(port), MODORI_OWNER="owner@test.invalid",
               MODORI_ENGINE="external", MODORI_UPDATES="1", PATH="/usr/bin:/bin")

    def call(body=None, path="hub-update"):
        conn = HTTPConnection("127.0.0.1", port, timeout=5)
        try:
            conn.request("POST" if body else "GET", "/v1/" + path, json.dumps(body) if body else None,
                         {"Tailscale-User-Login": "owner@test.invalid", "X-Modori-App": "1"})
            reply = conn.getresponse()
            assert reply.status == 200, reply.status
            return json.loads(reply.read())
        finally:
            conn.close()

    def wait(ok):
        seen = None
        for _ in range(300):
            try:
                seen = call()
                if ok(seen):
                    return seen
            except OSError:
                pass
            time.sleep(.1)
        raise AssertionError(seen)

    def update(expected):
        assert wait(lambda s: "latest" in s)["latest"] == expected
        call({"version": expected})
        wait(lambda s: s["phase"] == "completed" and s["version"] == expected)

    server = subprocess.Popen([old, "serve"], env=env)
    try:
        assert wait(lambda s: True)["version"] == "0.1.0"
        call({"text": "before the move"}, "rooms/chat/send")
        update("1.1.0")
        print("A hub 0.1.0 moved to 1.1.0 through the old repository")
        # The old repository can go now: this hub asks the new one.
        del github.state[OLD_HUB], github.latest[OLD_HUB]
        tool, folder = release("1.2.0")
        tool.publish("v1.2.0", folder)
        # The hub remembers an answer for 15 minutes. A restart asks again.
        server.terminate()
        server.wait(timeout=10)
        server = subprocess.Popen([old, "serve"], env=env)
        update("1.2.0")
        assert call(path="rooms/chat/messages")["messages"][0]["text"] == "before the move"
        print("With the old repository gone, the same hub went on to 1.2.0 from the new one")

        # 6. The hub and the apps go on alone. The part that is not new stays as it was published.
        def alone(version, **kept):
            nonlocal server
            before = {n: github.fetch(latest + n) for n in names}
            tool, folder = release(version, **kept)
            tool.publish("v" + version, folder)
            part = "HUB" if "hub" in kept else "APPS"
            assert all((github.fetch(latest + n) == before[n]) == (n in getattr(tool, part)) for n in names)
            server.terminate()
            server.wait(timeout=10)
            server = subprocess.Popen([old, "serve"], env=env)

        assert "never published" in refused(lambda: release("1.3.0", app="1.1.9"))
        alone("1.3.0", app="1.2.0")
        update("1.3.0")
        install(NEW, "1.3.0")
        apps(NEW)
        alone("1.4.0", hub="1.3.0")
        assert "latest" not in wait(lambda s: s["version"] == "1.3.0"), "an app release offered a hub"
        install(NEW, "1.3.0")
        apps(NEW)
        print("The hub went on to 1.3.0 without the apps, then the apps to 1.4.0 without the hub")
    finally:
        server.terminate()
        server.wait(timeout=10)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="release-test-", dir="/tmp") as folder:
        main(Path(folder))
