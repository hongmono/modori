#!/usr/bin/env python3
"""Install the published hub on this computer, update it and move it into the one folder.

usage: scripts/test-installed-update.py NEW_HUB_FILE [SIGNED_MANIFEST]

For a throwaway computer. The install command, its download, the installed hub and the
newer hub are real. The newer files are put where an update from the app leaves them,
because the release that holds them is still a draft. Without a manifest, before a
release is signed, the update is left out. The stand-ins are those of test-install.py.
Afterwards nothing it made is left.
"""
import json
import os
import runpy
import shutil
import subprocess
import sys
import time
from pathlib import Path

kit = runpy.run_path(str(Path(__file__).with_name("test-install.py")))
HOME, HUB, DATA, FORMER, MARK, TOOLS = (kit[k] for k in ("HOME", "HUB", "DATA", "FORMER", "MARK", "TOOLS"))
LATEST = "https://github.com/hongmono/modori/releases/latest/download/"


def use(data, hub):
    # The functions of the other test run the command that is installed now.
    kit["hub"].__globals__.update(DATA=data, HUB=hub)
    return data, hub


def update(new, manifest, data, hub):
    # From then on it knows that no version in this folder ever ran.
    kit["wait"]("the installed hub notes that it runs", (data / "hub-updates/versions.json").exists, 60)
    kit["hub"]("hub", "stop", "--json")
    digest = kit["sha256"](new)
    target = data / "hub-updates" / digest / "hub"
    target.parent.mkdir(parents=True)
    shutil.copy(new, target)
    target.chmod(0o700)
    leftovers = [target.parent.with_name(c * 64) for c in "abc"]
    for number, folder in enumerate(leftovers):
        folder.mkdir()
        (folder / target.name).write_bytes(b"old")
        os.utime(folder, (1e9 + number, 1e9 + number))
        time.sleep(.1)
    shutil.copy(manifest, data / "hub-updates/active.json")
    for _ in (1, 2):
        kit["hub"]("hub", "start", "--json")
        assert kit["status"]()["running"]
        kit["same_command"](target)
        kit["wait"]("versions that never ran are deleted",
                    lambda: not any(f.exists() for f in leftovers) and target.exists(), 60)
        kit["hub"]("hub", "stop", "--json")
    assert kit["sha256"](hub) != digest
    kit["hub"]("hub", "start", "--json")


def move(new, data, hub):
    """The installer ends in this same command."""
    def install():
        done = subprocess.run([new, "install"], capture_output=True, timeout=120)
        return done.returncode, (done.stdout + done.stderr).decode("utf8", "replace")

    settings, launcher = (data / "settings.json").read_bytes(), hub.read_bytes()

    def back(what, answer):
        code, text = answer
        assert code and "earlier place" in text, (code, text)
        assert not DATA.exists() and (data / "settings.json").read_bytes() == settings and hub.read_bytes() == launcher
        assert kit["status"]()["running"]
        print("ok back in the former folder after", what, flush=True)

    # The folder cannot be renamed.
    mode = HOME.stat().st_mode & 0o777
    HOME.chmod(0o500)
    try:
        answer = install()
    finally:
        HOME.chmod(mode)
    back("a refused rename", answer)
    # The launcher cannot be written, when the folder is already renamed.
    (data / "launcher").write_text("in the way")
    back("a move that stopped in the middle", install())
    (data / "launcher").unlink()

    note = data / "workspace/memory/place.md"
    note.write_text(f"# Place\n\n{data / 'workspace'}\n", encoding="utf8")
    code, text = install()
    assert code == 0, text
    assert not data.exists() and not hub.exists() and (DATA / "hub.sqlite").exists()
    use(DATA, HUB)
    state = kit["status"]()
    assert state["running"] and state["url"] == "https://example.test.ts.net:17862", state
    moved = (DATA / "workspace/memory/place.md").read_text(encoding="utf8")
    assert moved.split()[-1] == str(DATA / "workspace"), moved
    kit["same_command"](new)
    print("ok moved to", DATA.name, flush=True)


def main(new, manifest):
    for path in (HUB, DATA, *FORMER, MARK):
        if path.exists():
            raise SystemExit(f"This is for a throwaway computer. Already here: {path}")
    new.chmod(0o700)
    MARK.mkdir()
    TOOLS.mkdir(parents=True, exist_ok=True)
    made = []
    data, hub = DATA, HUB
    try:
        for name in ("tailscale", "claude", "claude-agent-acp"):
            made.append(kit["stand_in"](name))
        os.environ["PATH"] = str(TOOLS) + os.pathsep + os.environ["PATH"]
        # Named, so that the hub uses the stand-in and fetches no AI of its own.
        env = {**os.environ, "MODORI_ENGINE": "claude"}
        subprocess.run(["sh", "-c", f"curl -fsSL {LATEST}install.sh | sh"], env=env, check=True, timeout=180, stdout=subprocess.DEVNULL)
        if not HUB.exists():
            data, hub = use(*FORMER)
        before = kit["status"]()
        assert before["installed"] and before["running"], before
        print("ok installed from the public address:", before["version"], flush=True)
        kit["hub"]("event", json.dumps({"name": "sample"}))
        kit["wait"]("the assistant answers", (MARK / "prompts").exists, 60)
        if manifest:
            update(new, manifest, data, hub)
        if data != DATA:
            move(new, data, hub)
            data, hub = DATA, HUB
        kit["hub"]("hub", "stop", "--json")
        kit["hub"]("hub", "start", "--json")
        kit["hub"]("uninstall")
        assert not hub.exists()
        print("ok removed", flush=True)
    finally:
        for data, hub in ((DATA, HUB), FORMER):
            if hub.exists():
                log = data / "hub.log"
                if log.exists():
                    print(log.read_text(errors="replace")[-3000:], file=sys.stderr)
                subprocess.run([hub, "uninstall"], capture_output=True)
            shutil.rmtree(data, ignore_errors=True)
        for path in made:
            path.unlink(missing_ok=True)
        shutil.rmtree(MARK, ignore_errors=True)
    print("update of an installed hub passed")


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__)
    main(*(Path(x).resolve() for x in sys.argv[1:]), *([None] if len(sys.argv) == 2 else []))
