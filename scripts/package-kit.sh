#!/bin/sh
# Only package prepared binaries. This script never publishes a release.
set -eu
cd "$(dirname "$0")/.."
python3 -B - "$@" <<'PY'
from pathlib import Path
import hashlib, re, sys
sys.path.insert(0, "scripts")
from branding import read_brand

brand = read_brand()
slug = brand["slug"]
if sys.argv[1:] == ["--slug"]:
    print(slug)
    sys.exit()
if len(sys.argv) != 2 or not re.fullmatch(r"https://[A-Za-z0-9.-]+(?::\d+)?(?:/[A-Za-z0-9._~-]+)*/?", sys.argv[1]):
    sys.exit("usage: scripts/package-kit.sh https://download.example.org/hub")
root = Path("dist") / slug
targets = {"MAC_ARM":"macos-arm64", "MAC_X64":"macos-x64", "LINUX_ARM":"linux-arm64",
           "LINUX_X64":"linux-x64", "WINDOWS_X64":"windows-x64.exe"}
builds = {key: f"{slug}-{suffix}" for key, suffix in targets.items()}
hashes = {key: hashlib.sha256((root/name).read_bytes()).hexdigest()
          for key,name in builds.items() if (root/name).is_file()}
if not hashes:
    sys.exit(f"place release binaries in {root} first")
lines = [f"{sha}  {builds[key]}\n" for key,sha in hashes.items()]
for suffix in ["sh", "ps1"]:
    script = Path("scripts/install-kit."+suffix).read_text().replace("@BASE@", sys.argv[1].rstrip("/"))
    script = script.replace("@SLUG@", slug).replace("@PRODUCT@", brand["nameEn"])
    for key in builds:
        script = script.replace("@"+key+"@", hashes.get(key,""))
    installer = root/("install."+suffix)
    installer.write_text(script)
    lines.append(f"{hashlib.sha256(installer.read_bytes()).hexdigest()}  {installer.name}\n")
(root/"SHA256SUMS").write_text("".join(lines))
print("Local", brand["nameEn"], "package:", ", ".join(builds[k] for k in hashes))
PY
