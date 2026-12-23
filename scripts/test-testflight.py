#!/usr/bin/env python3
"""scripts/release/testflight.py against a local stand-in for App Store Connect.

The stand-in follows the requests in Apple's documentation of build uploads. It cannot show
that Apple accepts a build. Needs openssl. Runs offline.
"""
import importlib.util
import json
import os
import plistlib
import subprocess
import sys
import tempfile
import threading
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("testflight", Path(__file__).resolve().parent / "release/testflight.py")
testflight = importlib.util.module_from_spec(spec)
spec.loader.exec_module(testflight)


class Apple:
    def __init__(self, refuse=False, half_way=False, stumble=0):
        self.refuse, self.stumble = refuse, stumble
        self.file, self.size, self.asked, self.builds = {}, 0, [], []
        self.uploads = {"old": "AWAITING_UPLOAD"} if half_way else {}
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def answer(self, data, code=200):
                body = b"" if data is None else json.dumps({"data": data}).encode()
                self.send_response(code)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def go(self):
                path, _, _ = self.path.partition("?")
                body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
                outer.asked.append((self.command, path))
                if path.startswith("/storage/"):
                    assert "Authorization" not in self.headers, "the token went to the storage"
                    assert self.headers["X-Part"] == path[-1]
                    if outer.stumble:
                        outer.stumble -= 1
                        return self.answer(None, 503)
                    outer.file[int(path[-1])] = body
                    return self.answer(None)
                assert self.headers["Authorization"].startswith("Bearer ")
                data = json.loads(body)["data"] if body else None
                self.answer(*outer.reply(self.command, path.removeprefix("/v1/"), data))

            do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = go

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.base = f"http://127.0.0.1:{self.server.server_port}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def upload(self, id):
        state = {"state": self.uploads[id]}
        if self.uploads[id] == "FAILED":
            state["errors"] = [{"code": "90000", "description": "The icon is missing."}]
        return {"id": id, "attributes": {"state": state}}

    def reply(self, method, path, data):
        if (method, path) == ("GET", "apps"):
            return [{"id": "7"}],
        if (method, path) == ("GET", "builds"):
            return [{"attributes": {"processingState": s}} for s in self.builds[:1]],
        if (method, path) == ("GET", "apps/7/buildUploads"):
            return [self.upload(i) for i in self.uploads],
        if (method, path) == ("POST", "buildUploads"):
            assert not self.uploads, "a try that stopped half way is still there"
            assert data["attributes"] == {"cfBundleShortVersionString": "1.2.3", "cfBundleVersion": "45", "platform": "IOS"}
            assert data["relationships"]["app"]["data"] == {"type": "apps", "id": "7"}
            self.uploads["new"] = "AWAITING_UPLOAD"
            return self.upload("new"), 201
        if (method, path) == ("POST", "buildUploadFiles"):
            assert data["relationships"]["buildUpload"]["data"] == {"type": "buildUploads", "id": "new"}
            size = self.size = data["attributes"]["fileSize"]
            half = size // 2
            return {"id": "f", "attributes": {"uploadOperations": [
                {"method": "PUT", "url": f"{self.base}/storage/{n}", "offset": at, "length": length,
                 "requestHeaders": [{"name": "X-Part", "value": str(n)}]}
                for n, at, length in ((1, 0, half), (2, half, size - half))]}}, 201
        if (method, path) == ("PATCH", "buildUploadFiles/f"):
            assert data == {"type": "buildUploadFiles", "id": "f", "attributes": {"uploaded": True}}
            assert sum(map(len, self.file.values())) == self.size
            self.uploads["new"] = "FAILED" if self.refuse else "PROCESSING"
            if not self.refuse:
                self.builds = ["VALID"]
            return {"id": "f"},
        if method == "DELETE":
            del self.uploads[path.split("/")[1]]
            return None, 204
        if (method, path) == ("GET", "buildUploads/new"):
            return self.upload("new"),
        raise AssertionError((method, path))


def run(ipa, **how):
    apple = Apple(**how)
    testflight.API, testflight.WAIT = apple.base + "/v1/", .01
    error = None
    try:
        testflight.main(str(ipa))
    except SystemExit as stop:
        error = str(stop)
    apple.server.shutdown()
    return apple, error


with tempfile.TemporaryDirectory() as folder:
    ipa = Path(folder) / "Modori.ipa"
    with zipfile.ZipFile(ipa, "w") as z:
        z.writestr("Payload/Modori.app/Info.plist", plistlib.dumps(
            {"CFBundleIdentifier": "org.example.modori", "CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "45"}))
        z.writestr("Payload/Modori.app/Modori", os.urandom(100_001))
    key = subprocess.run(["openssl", "genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256"],
                         check=True, capture_output=True, text=True).stdout
    os.environ.update(ASC_API_KEY=key, ASC_API_KEY_ID="KEY", ASC_API_ISSUER="ISSUER")

    apple, error = run(ipa, half_way=True, stumble=2)
    assert error is None, error
    assert apple.file[1] + apple.file[2] == ipa.read_bytes()
    print("ok  the whole file arrives, also after a try that stopped and a storage that stumbles")

    apple, error = run(ipa, refuse=True)
    assert error == "Apple refused build 45: The icon is missing.", error
    print("ok  a refused file stops the release and says why")

    fresh = Apple.__init__
    def there(self, **how):
        fresh(self, **how)
        self.builds = ["VALID"]
    Apple.__init__ = there
    apple, error = run(ipa)
    assert error is None and all(method == "GET" for method, _ in apple.asked), apple.asked
    print("ok  a build that is there already is not sent again")
