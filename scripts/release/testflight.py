#!/usr/bin/env python3
"""Upload the iPhone app to App Store Connect and wait until TestFlight can hand it out.

usage: scripts/release/testflight.py APP.ipa

Reads ASC_API_KEY (the .p8 text), ASC_API_KEY_ID and ASC_API_ISSUER. Stops with an error
when Apple refuses the file or has not finished checking it after 40 minutes.
"""
import base64
import json
import os
import plistlib
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

API = "https://api.appstoreconnect.apple.com/v1/"


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der):
    # ECDSA signature from openssl: SEQUENCE { INTEGER r, INTEGER s }.
    def integer(at):
        assert der[at] == 2
        size = der[at + 1]
        return int.from_bytes(der[at + 2:at + 2 + size], "big"), at + 2 + size
    assert der[0] == 0x30
    r, at = integer(2)
    s, _ = integer(at)
    return r.to_bytes(32, "big") + s.to_bytes(32, "big")


def token(key_file):
    now = int(time.time())
    head = b64(json.dumps({"alg": "ES256", "kid": os.environ["ASC_API_KEY_ID"], "typ": "JWT"}).encode())
    body = b64(json.dumps({"iss": os.environ["ASC_API_ISSUER"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}).encode())
    signed = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_file], input=f"{head}.{body}".encode(),
                            check=True, stdout=subprocess.PIPE).stdout
    return f"{head}.{body}.{b64(der_to_raw(signed))}"


def get(path, key_file):
    # Apple sometimes answers a good token with 401 or a 5xx for a moment; ask again with a new token.
    for attempt in range(6):
        request = urllib.request.Request(API + path, headers={"Authorization": "Bearer " + token(key_file)})
        try:
            with urllib.request.urlopen(request, timeout=60) as answer:
                return json.load(answer)
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError) as error:
            code = getattr(error, "code", None)
            if attempt == 5 or (code is not None and code not in (401, 429) and code < 500):
                raise
            print(f"App Store Connect did not answer ({code or error}); asking again", flush=True)
            time.sleep(20)


def listed(app, version, build, key_file):
    found = get(f"builds?filter[app]={app}&filter[version]={build}&filter[preReleaseVersion.version]={version}", key_file)["data"]
    return found[0]["attributes"]["processingState"] if found else "NOT YET LISTED"


def main(ipa):
    with zipfile.ZipFile(ipa) as z:
        name = next(n for n in z.namelist() if n.count("/") == 2 and n.endswith(".app/Info.plist"))
        info = plistlib.loads(z.read(name))
    bundle, version, build = info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"]
    with tempfile.TemporaryDirectory() as folder:
        keys = Path(folder) / "private_keys"
        keys.mkdir()
        key_file = keys / f"AuthKey_{os.environ['ASC_API_KEY_ID']}.p8"
        key_file.write_text(os.environ["ASC_API_KEY"].strip() + "\n")
        key_file.chmod(0o600)
        app = get(f"apps?filter[bundleId]={bundle}", str(key_file))["data"][0]["id"]
        # A run started again after the upload went through must not send the same build twice.
        if listed(app, version, build, str(key_file)) == "NOT YET LISTED":
            # altool looks for the key in ./private_keys.
            subprocess.run(["xcrun", "altool", "--upload-app", "--type", "ios", "-f", str(Path(ipa).resolve()),
                            "--apiKey", os.environ["ASC_API_KEY_ID"], "--apiIssuer", os.environ["ASC_API_ISSUER"]],
                           check=True, cwd=folder)
            print(f"Uploaded {bundle} {version} ({build}). Waiting for Apple to check it", flush=True)
        else:
            print(f"{bundle} {version} ({build}) is already in App Store Connect", flush=True)
        for _ in range(80):
            state = listed(app, version, build, str(key_file))
            print("TestFlight:", state, flush=True)
            if state == "VALID":
                return
            if state in ("FAILED", "INVALID"):
                sys.exit(f"Apple refused build {build}: {state}")
            time.sleep(30)
    sys.exit(f"Build {build} was not ready after 40 minutes")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
