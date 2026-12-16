"""Offline signing for an inspected hub draft. The key comes from Bitwarden, or from
a PEM file named in MODORI_HUB_SIGNING_KEY. It never appears in argv."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

BRAND = json.loads((Path(__file__).resolve().parents[1] / "branding.json").read_text(encoding="utf8"))
PUBLIC_KEY = BRAND["hubUpdateKey"]
ASSETS = [BRAND["slug"] + "-" + suffix for suffix in
          ("macos-arm64", "macos-x64", "linux-arm64", "linux-x64", "windows-x64.exe")] + ["install.sh", "install.ps1"]


def sign_bytes(payload, secret, expected):
    pub = subprocess.check_output(["openssl", "pkey", "-pubout", "-outform", "DER"], input=secret)
    if pub != bytes.fromhex("302a300506032b6570032100") + base64.b64decode(expected):
        raise ValueError("Signing key does not match the pinned Ed25519 public key")
    # OpenSSL requires a seekable message for Ed25519. Only public bytes go here.
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "manifest"
        path.write_bytes(payload)
        sig = subprocess.check_output(["openssl", "pkeyutl", "-sign", "-rawin",
                                       "-inkey", "/dev/stdin", "-in", str(path)], input=secret)
    return sig


def sign(doc, secret, expected):
    payload = json.dumps(doc, separators=(",", ":"), sort_keys=True).encode()
    sig = sign_bytes(payload, secret, expected)
    return json.dumps({"manifest": base64.b64encode(payload).decode(),
                       "signature": base64.b64encode(sig).decode()}).encode()


def manifest(tag, folder, sums=None):
    if not re.fullmatch(r"hub-v(?:0|[1-9]\d*)(?:\.(?:0|[1-9]\d*)){2}", tag):
        raise ValueError("Expected hub-vMAJOR.MINOR.PATCH")
    assets = {}
    for name in ASSETS:
        data = (folder / name).read_bytes()
        if not 0 < len(data) <= 128 * 1024 * 1024:
            raise ValueError("Invalid asset size")
        assets[name] = {"sha256": hashlib.sha256(data).hexdigest(), "size": len(data)}
    lines = (sums if sums is not None else (folder / "SHA256SUMS").read_bytes()).decode().splitlines()
    if sorted(lines) != sorted(v["sha256"] + "  " + k for k, v in assets.items()):
        raise ValueError("Release checksum mismatch")
    return {"protocol": 1, "storage": 1, "product": BRAND["slug"], "version": tag[5:], "assets": assets}


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: sign-hub-update.py hub-vMAJOR.MINOR.PATCH DRAFT_DIRECTORY")
    root = Path(sys.argv[2])
    sums = (root / "SHA256SUMS").read_bytes()
    doc = manifest(sys.argv[1], root, sums)
    if any((root / name).exists() for name in ("hub-update.json", "SHA256SUMS.sig")):
        sys.exit("A signature is already present")
    if not PUBLIC_KEY:
        sys.exit("Set hubReleases and hubUpdateKey in branding.json first")
    pem = os.environ.get("MODORI_HUB_SIGNING_KEY")
    key = Path(pem).read_bytes() if pem else subprocess.check_output(["bw", "get", "notes", "modori-hub-release-signing-key", "--nointeraction"])
    envelope = sign(doc, key, PUBLIC_KEY)
    signature = sign_bytes(sums, key, PUBLIC_KEY)
    del key
    with (root / "SHA256SUMS.sig").open("xb") as output:
        output.write(signature)
    with (root / "hub-update.json").open("xb") as output:
        output.write(envelope)
