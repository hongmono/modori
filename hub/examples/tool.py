"""Tools for the assistant. One line of JSON comes in, what is printed goes back."""
import json, os, pathlib, sys

values = json.loads(sys.stdin.readline())
token = json.loads(pathlib.Path(os.environ["MODORI_SECRETS"]).read_text())["token"]


def recent(token, count):
    """Replace this with the real request."""
    return [{"title": "첫 글", "text": "안녕하세요", "by": "한별"}][:count]


def write(token, title, text):
    """Replace this with the real request. Raise when it did not work."""


if sys.argv[1] == "recent":
    print(json.dumps(recent(token, values.get("count", 10)), ensure_ascii=False))
else:
    write(token, values["title"], values["text"])
    print("올렸어요")
