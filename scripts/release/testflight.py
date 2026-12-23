#!/usr/bin/env python3
"""Upload the iPhone app to App Store Connect and wait until TestFlight can hand it out.

usage: scripts/release/testflight.py APP.ipa

Reads ASC_API_KEY (the .p8 text), ASC_API_KEY_ID and ASC_API_ISSUER. Stops with an error
when Apple refuses the file or has not finished checking it after 40 minutes.
Runs anywhere with openssl: Apple's build upload API takes the file, so no Mac is needed.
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
WAIT = 20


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


def send(request, tries=6):
    """The answer's bytes. A PUT or GET is safe to repeat."""
    for attempt in range(tries):
        try:
            with urllib.request.urlopen(request(), timeout=300) as answer:
                return answer.read()
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError) as error:
            code = getattr(error, "code", None)
            if attempt == tries - 1 or (code is not None and code not in (401, 429) and code < 500):
                if code is not None:
                    # Apple says in the body what is wrong. It holds no secret.
                    print(error.read().decode(errors="replace")[:2000], flush=True)
                raise
            print(f"App Store Connect did not answer ({code or error}); asking again", flush=True)
            time.sleep(WAIT)


def api(method, path, key_file, data=None):
    # Apple sometimes answers a good token with 401 or a 5xx for a moment; ask again with a new token.
    def request():
        return urllib.request.Request(API + path, None if data is None else json.dumps({"data": data}).encode(), method=method,
                                      headers={"Authorization": "Bearer " + token(key_file), "Content-Type": "application/json"})
    # A POST that was lost on the way back may have made its record already.
    answer = send(request, 1 if method == "POST" else 6)
    return json.loads(answer) if answer else None


def get(path, key_file):
    return api("GET", path, key_file)


def listed(app, version, build, key_file):
    found = get(f"builds?filter[app]={app}&filter[version]={build}&filter[preReleaseVersion.version]={version}", key_file)["data"]
    return found[0]["attributes"]["processingState"] if found else "NOT YET LISTED"


def uploads(app, version, build, key_file):
    return get(f"apps/{app}/buildUploads?filter[cfBundleShortVersionString]={version}&filter[cfBundleVersion]={build}", key_file)["data"]


def state_of(upload):
    return (upload["attributes"].get("state") or {}).get("state")


def upload(ipa, app, version, build, key_file):
    """Hands the file over. Returns the upload when Apple has all of it."""
    for old in uploads(app, version, build, key_file):
        if state_of(old) in ("PROCESSING", "COMPLETE"):
            return old["id"]
        if state_of(old) == "AWAITING_UPLOAD":
            # An earlier try that stopped half way.
            api("DELETE", f"buildUploads/{old['id']}", key_file)
    made = api("POST", "buildUploads", key_file, {
        "type": "buildUploads",
        "attributes": {"cfBundleShortVersionString": version, "cfBundleVersion": build, "platform": "IOS"},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}}})["data"]["id"]
    size = Path(ipa).stat().st_size
    file = api("POST", "buildUploadFiles", key_file, {
        "type": "buildUploadFiles",
        "attributes": {"assetType": "ASSET", "fileName": Path(ipa).name, "fileSize": size, "uti": "com.apple.ipa"},
        "relationships": {"buildUpload": {"data": {"type": "buildUploads", "id": made}}}})["data"]
    parts = file["attributes"]["uploadOperations"]
    if sum(p["length"] for p in parts) != size:
        sys.exit("Apple did not ask for the whole file")
    with open(ipa, "rb") as f:
        for number, part in enumerate(parts, 1):
            f.seek(part["offset"])
            body = f.read(part["length"])
            headers = {h["name"]: h["value"] for h in part.get("requestHeaders") or []}
            # The address holds its own permission: our token must not go there.
            send(lambda: urllib.request.Request(part["url"], body, headers, method=part["method"]))
            print(f"Sent part {number} of {len(parts)}", flush=True)
    api("PATCH", f"buildUploadFiles/{file['id']}", key_file,
        {"type": "buildUploadFiles", "id": file["id"], "attributes": {"uploaded": True}})
    return made


def main(ipa):
    with zipfile.ZipFile(ipa) as z:
        name = next(n for n in z.namelist() if n.count("/") == 2 and n.endswith(".app/Info.plist"))
        info = plistlib.loads(z.read(name))
    bundle, version, build = info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"]
    with tempfile.TemporaryDirectory() as folder:
        key_file = Path(folder) / "key.p8"
        key_file.write_text(os.environ["ASC_API_KEY"].strip() + "\n")
        key_file.chmod(0o600)
        app = get(f"apps?filter[bundleId]={bundle}", str(key_file))["data"][0]["id"]
        # A run started again after the upload went through must not send the same build twice.
        sent = None
        if listed(app, version, build, str(key_file)) == "NOT YET LISTED":
            sent = upload(ipa, app, version, build, str(key_file))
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
            if sent and state == "NOT YET LISTED":
                # A file that is refused at the door never becomes a build.
                found = get(f"buildUploads/{sent}", str(key_file))["data"]
                if state_of(found) == "FAILED":
                    errors = found["attributes"]["state"].get("errors") or []
                    sys.exit(f"Apple refused build {build}: " + "; ".join(e.get("description") or e.get("code") or "?" for e in errors))
            time.sleep(1.5 * WAIT)
    sys.exit(f"Build {build} was not ready after 40 minutes")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
