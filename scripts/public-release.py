#!/usr/bin/env python3
"""Put the apps, the hub and its installer into one GitHub release.

usage: scripts/public-release.py parts TAG         which of hub and app are new in TAG
       scripts/public-release.py prepare TAG DIR   fetch the part that is not new, describe new apps
       scripts/public-release.py check TAG DIR     every file is there and belongs to TAG
       scripts/public-release.py draft TAG DIR     check, then put the files in a draft nobody else sees
       scripts/public-release.py publish TAG DIR   the same, then make it the latest

The hub and the apps have versions of their own (SOURCES), out of one row of numbers: a release
gives its number to what is new in it. The other part keeps its version and comes, unchanged,
from the release of that version.

prepare, check and draft read Apple's signatures and need a Mac. Elsewhere publish only takes a
draft that holds exactly these files already.

Run it in the source the files were built from: branding.json names the repository.
The install command, the hub and the apps all read the newest release. A release that
misses one of their files would break them, so it stays a draft until GitHub holds all.
"""
import base64
import hashlib
import json
import os
import platform
import plistlib
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BRAND = json.loads((ROOT / "branding.json").read_text(encoding="utf8"))
SLUG = BRAND["slug"]
BINARIES = [f"{SLUG}-{target}" for target in ("macos-arm64", "macos-x64")]
HUB = [*BINARIES, "install.sh", "SHA256SUMS", "SHA256SUMS.sig", "hub-update.json"]
APPS = ["modori.apk", "release.json", "modori-macos.zip", "release-macos.json", "modori-macos.dmg"]
FILES = {"hub": HUB, "app": APPS}
SOURCES = {"hub": ("crates/modori-hub/Cargo.toml", r'^version = "(\S+)"$'),
           "app": ("app/pubspec.yaml", r"^version: (\S+)\+\d+$")}


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def need(ok, problem):
    if not ok:
        sys.exit(f"Not a complete release: {problem}")


def run(*args, **options):
    return subprocess.run([str(a) for a in args], check=True, stdout=subprocess.PIPE, **options).stdout


def android_tool(name):
    tools = sorted(Path(os.environ.get("ANDROID_HOME", Path.home() / "Library/Android/sdk")).glob(f"build-tools/*/{name}"))
    need(tools, f"{name} from the Android SDK is needed to check the APK")
    return tools[-1]


def android(apk):
    """Versions of a signed APK. An unsigned or foreign one stops here."""
    run(android_tool("apksigner"), "verify", apk)
    line = run(android_tool("aapt2"), "dump", "badging", apk).decode().splitlines()[0]
    found = dict(re.findall(r"(\w+)='([^']*)'", line))
    need(found["name"] == BRAND["androidApplicationId"], f"{apk.name} is {found['name']}")
    return found["versionName"], int(found["versionCode"])


# Only a Mac can read Apple's signatures.
ON_MAC = platform.system() == "Darwin"


def mac(package):
    """Versions of a signed and notarized Mac app."""
    if not ON_MAC:
        # Only for `publish`, which takes nothing but the files a Mac has checked and put in the draft.
        with zipfile.ZipFile(package) as z:
            inside = [n for n in z.namelist() if re.fullmatch(r"[^/]+\.app/Contents/Info\.plist", n)]
            need(len(inside) == 1, f"{package.name} must hold one app")
            return mac_versions(plistlib.loads(z.read(inside[0])), package)
    with tempfile.TemporaryDirectory() as folder:
        run("ditto", "-x", "-k", package, folder)
        apps = list(Path(folder).glob("*.app"))
        need(len(apps) == 1, f"{package.name} must hold one app")
        run("codesign", "--verify", "--deep", "--strict", apps[0])
        run("xcrun", "stapler", "validate", apps[0])
        signed = subprocess.run(["codesign", "-dv", apps[0]], check=True, stderr=subprocess.PIPE).stderr.decode()
        need(f"TeamIdentifier={BRAND['appleTeamId']}\n" in signed, f"{package.name} is signed by another team")
        return mac_versions(plistlib.loads((apps[0] / "Contents/Info.plist").read_bytes()), package)


def mac_versions(info, package):
    need(info["CFBundleIdentifier"] == BRAND["bundleId"], f"{package.name} is {info['CFBundleIdentifier']}")
    return info["CFBundleShortVersionString"], int(info["CFBundleVersion"])


PACKAGES = {"release.json": ("modori.apk", android), "release-macos.json": ("modori-macos.zip", mac)}
# Mac apps up to 0.2.20 take a release only when it says it is for macOS.
PLATFORMS = {"release.json": {}, "release-macos.json": {"platform": "macos"}}


def disk_image(image):
    """Versions of the app in the notarized disk image people download. The in-app update keeps the zip."""
    run("codesign", "--verify", "--strict", image)
    run("xcrun", "stapler", "validate", image)
    with tempfile.TemporaryDirectory() as folder:
        run("hdiutil", "attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", folder, image)
        try:
            apps = list(Path(folder).glob("*.app"))
            need(len(apps) == 1, f"{image.name} must hold one app")
            with tempfile.TemporaryDirectory() as packed:
                run("ditto", "-c", "-k", "--keepParent", apps[0], Path(packed) / "app.zip")
                return mac(Path(packed) / "app.zip")
        finally:
            run("hdiutil", "detach", folder, "-quiet")


def repository():
    need(BRAND["appReleases"] and BRAND["appReleases"] == BRAND["hubReleases"],
         "appReleases and hubReleases in branding.json must name the same repository")
    return BRAND["appReleases"]


def versions_of(tag):
    """The versions of the hub and the apps in this release. The newer one is the tag."""
    number = r"(?:0|[1-9]\d*)(?:\.(?:0|[1-9]\d*)){2}"
    need(re.fullmatch("v" + number, tag), "the tag must look like v1.2.3")
    versions = {part: re.search(line, (ROOT / path).read_text(encoding="utf8"), re.M)[1] for part, (path, line) in SOURCES.items()}
    need(all(re.fullmatch(number, v) for v in versions.values())
         and max(versions.values(), key=lambda v: [int(n) for n in v.split(".")]) == tag[1:],
         f"in this source the hub is {versions['hub']} and the app {versions['app']}, so this is not {tag[1:]}")
    return versions


def prepare(tag, folder, notes=""):
    versions, repo = versions_of(tag), repository()
    for part, version in versions.items():
        if version != tag[1:]:
            released = view(f"v{version}", repo)
            need(released and not released["isDraft"], f"the {part} is still {version}, which was never published")
            run("gh", "release", "download", f"v{version}", "--repo", repo, "--dir", folder,
                *[word for name in FILES[part] for word in ("--pattern", name)])
    version = versions["app"]
    if version != tag[1:]:
        return
    for name, (package, read) in PACKAGES.items():
        found, code = read(folder / package)
        need(found == version, f"{package} is {found}, not {version}")
        listed = {"versionCode": code, "versionName": version, "sha256": sha256(folder / package),
                  "size": (folder / package).stat().st_size, "notes": notes}
        (folder / name).write_text(json.dumps(PLATFORMS[name] | listed, ensure_ascii=False) + "\n", encoding="utf8")


def check(tag, folder):
    repo, versions = repository(), versions_of(tag)
    present = {p.name for p in folder.iterdir()}
    names = HUB + APPS
    need(not set(names) - present, "missing " + ", ".join(sorted(set(names) - present)))
    need(not present - set(names), "unexpected " + ", ".join(sorted(present - set(names))))
    need(all((folder / n).stat().st_size for n in names), "an empty file")
    # The apps refuse a package whose hash differs from this list.
    for name, (package, read) in PACKAGES.items():
        listed = json.loads((folder / name).read_text(encoding="utf8"))
        need((listed["versionName"], listed["versionCode"]) == read(folder / package) and listed["versionName"] == versions["app"]
             and listed["sha256"] == sha256(folder / package), f"{name} does not describe {package}")
        need(listed.get("platform") == PLATFORMS[name].get("platform"), f"{name} must say platform {PLATFORMS[name].get('platform')}")
    need(not ON_MAC or disk_image(folder / "modori-macos.dmg") == PACKAGES["release-macos.json"][1](folder / "modori-macos.zip"), "modori-macos.dmg holds another app than modori-macos.zip")
    # Installed hubs trust only this key, whatever the release page says.
    hashes = {name: sha256(folder / name) for name in [*BINARIES, "install.sh"]}
    sums = (folder / "SHA256SUMS").read_text(encoding="utf8").splitlines()
    need(sorted(sums) == sorted(f"{value}  {name}" for name, value in hashes.items()), "SHA256SUMS does not match the files")
    signed = json.loads((folder / "hub-update.json").read_text(encoding="utf8"))
    manifest = base64.b64decode(signed["manifest"])
    verify(manifest, base64.b64decode(signed["signature"]), "hub-update.json")
    verify((folder / "SHA256SUMS").read_bytes(), (folder / "SHA256SUMS.sig").read_bytes(), "SHA256SUMS.sig")
    hub = json.loads(manifest)
    need(hub["product"] == SLUG and hub["version"] == versions["hub"]
         and {name: item["sha256"] for name, item in hub["assets"].items()} == hashes, "hub-update.json describes other files")
    # A hub keeps asking the address it was built with. An installer keeps loading from the one written into it.
    for name in BINARIES:
        data = (folder / name).read_bytes()
        need(repo.encode() in data and versions["hub"].encode() in data, f"{name} was not built as {versions['hub']} for {repo}")
    for name in ("install.sh",):
        need(f"'https://github.com/{repo}/releases/download/v{versions['hub']}'" in (folder / name).read_text(encoding="utf8"),
             f"{name} loads from another address")
    return names


def verify(data, signature, name):
    with tempfile.TemporaryDirectory() as folder:
        key, message, sig = (Path(folder, n) for n in ("key", "message", "sig"))
        key.write_bytes(bytes.fromhex("302a300506032b6570032100") + base64.b64decode(BRAND["hubUpdateKey"]))
        message.write_bytes(data)
        sig.write_bytes(signature)
        done = subprocess.run(["openssl", "pkeyutl", "-verify", "-pubin", "-keyform", "DER", "-inkey", key, "-rawin",
                               "-in", message, "-sigfile", sig], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    need(done.returncode == 0, f"{name} is not signed with hubUpdateKey")


def view(tag, repo):
    seen = subprocess.run(["gh", "release", "view", tag, "--repo", repo, "--json", "isDraft,assets"], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if seen.returncode and b"release not found" not in seen.stderr:
        sys.exit(seen.stderr.decode())
    return json.loads(seen.stdout) if not seen.returncode else None


def draft(tag, folder, fill=True):
    """Fill the draft and compare every file that GitHub holds."""
    names, repo = check(tag, folder), repository()
    local = {name: "sha256:" + sha256(folder / name) for name in names}

    release = view(tag, repo)
    need(release or fill, f"there is no draft {tag}")
    if release is None:
        run("gh", "release", "create", tag, "--repo", repo, "--verify-tag", "--draft", "--title", f"{BRAND['nameEn']} {tag}", "--notes", "")
        release = view(tag, repo)
    need(release["isDraft"], f"{tag} is already published. Use a new version")
    uploaded = {a["name"]: a["digest"] for a in release["assets"]}
    missing = [name for name in names if uploaded.get(name) != local[name]]
    if missing and fill:
        run("gh", "release", "upload", tag, *[folder / name for name in missing], "--repo", repo, "--clobber")
    held = {a["name"]: a["digest"] for a in view(tag, repo)["assets"] if a["state"] == "uploaded"}
    need(held == local, "the draft on GitHub differs in " + ", ".join(sorted(n for n in held.keys() | local.keys() if held.get(n) != local.get(n))))
    return repo


def publish(tag, folder):
    # Elsewhere than on a Mac the signatures cannot be read again, so the draft has to be complete already.
    repo = draft(tag, folder, fill=ON_MAC)
    run("gh", "release", "edit", tag, "--repo", repo, "--draft=false", "--latest")
    latest = json.loads(run("gh", "release", "view", "--repo", repo, "--json", "tagName"))["tagName"]
    need(latest == tag, f"GitHub still shows {latest} as the latest")
    print(f"Published https://github.com/{repo}/releases/tag/{tag}")


def main(args):
    if len(args) == 2 and args[0] == "parts":
        for part, version in versions_of(args[1]).items():
            print(f"{part}={str(version == args[1][1:]).lower()}")
        return
    if len(args) != 3 or args[0] not in ("prepare", "check", "draft", "publish") or not Path(args[2]).is_dir():
        sys.exit(__doc__)
    action, tag, folder = args[0], args[1], Path(args[2])
    need(ON_MAC or action == "publish", f"{action} reads Apple's signatures and needs a Mac")
    if action == "prepare":
        prepare(tag, folder)
        print("The hub is {hub} and the app {app}".format(**versions_of(tag)))
    elif action == "check":
        print(f"{len(check(tag, folder))} files ready for {tag}")
    elif action == "draft":
        print(f"The draft {tag} in {draft(tag, folder)} holds these files. It is not published")
    else:
        publish(tag, folder)


if __name__ == "__main__":
    main(sys.argv[1:])
