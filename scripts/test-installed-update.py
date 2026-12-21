#!/usr/bin/env python3
"""Install the published hub on this computer and start it with a signed newer version.

usage: scripts/test-installed-update.py NEW_HUB_FILE SIGNED_MANIFEST

For a throwaway computer. The install command, its download, the installed hub and the
newer hub are real. The newer files are put where an update from the app leaves them,
because the release that holds them is still a draft. The stand-ins are those of
test-install.py. Afterwards nothing it made is left.
"""
import json
import os
import runpy
import shutil
import subprocess
import sys
from pathlib import Path

kit = runpy.run_path(str(Path(__file__).with_name("test-install.py")))
HUB, DATA, MARK, TOOLS, WINDOWS = (kit[k] for k in ("HUB", "DATA", "MARK", "TOOLS", "WINDOWS"))
LATEST = "https://github.com/hongmono/modori/releases/latest/download/"


def main(new, manifest):
    for path in (HUB, DATA, MARK):
        if path.exists():
            raise SystemExit(f"This is for a throwaway computer. Already here: {path}")
    MARK.mkdir()
    TOOLS.mkdir(parents=True, exist_ok=True)
    made = []
    try:
        for name in ("tailscale", "claude", "claude-agent-acp"):
            made.append(kit["stand_in"](name))
        os.environ["PATH"] = str(TOOLS) + os.pathsep + os.environ["PATH"]
        command = (["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command",
                    f"iex ([Net.WebClient]::new().DownloadString('{LATEST}install.ps1'))"] if WINDOWS
                   else ["sh", "-c", f"curl -fsSL {LATEST}install.sh | sh"])
        subprocess.run(command, check=True, timeout=180, stdout=subprocess.DEVNULL)
        before = kit["status"]()
        assert before["installed"] and before["running"], before
        print("ok installed from the public address:", before["version"], flush=True)
        kit["hub"]("event", json.dumps({"name": "sample"}))
        kit["wait"]("the assistant answers", (MARK / "prompts").exists, 60)
        kit["hub"]("hub", "stop", "--json")
        digest = kit["sha256"](new)
        target = DATA / "hub-updates" / digest / ("hub.exe" if WINDOWS else "hub")
        target.parent.mkdir(parents=True)
        shutil.copy(new, target)
        target.chmod(0o700)
        shutil.copy(manifest, DATA / "hub-updates/active.json")
        for round in (1, 2):
            kit["hub"]("hub", "start", "--json")
            assert kit["status"]()["running"]
            kit["same_command"](target)
            kit["hub"]("hub", "stop", "--json")
        assert kit["sha256"](HUB) != digest
        kit["hub"]("hub", "start", "--json")
        kit["hub"]("uninstall")
        assert not HUB.exists()
        print("ok removed", flush=True)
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
    print("update of an installed hub passed")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())
