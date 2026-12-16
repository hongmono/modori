"""Prints one line for each new item. Runs every few minutes."""
import json, os, pathlib

state = pathlib.Path(os.environ["MODORI_DATA"]) / "watcher-state.json"
seen = json.loads(state.read_text()) if state.exists() else []
token = json.loads(pathlib.Path(os.environ["MODORI_SECRETS"]).read_text())["token"]


def fetch(token):
    """Replace this with the real request. Return dicts with an `id`."""
    return [{"id": "1", "title": "첫 글"}]


items = fetch(token)
for item in items:
    if item["id"] not in seen:
        print(json.dumps(item, ensure_ascii=False))
state.write_text(json.dumps([item["id"] for item in items][-500:]))
