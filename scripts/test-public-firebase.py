#!/usr/bin/env python3
"""Only the Firebase setting of the official app may enter, or stay in, a public build."""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = json.loads((ROOT / 'branding/public.json').read_text(encoding='utf8'))['androidApplicationId']
# Split, so that the check of the source does not take these for real keys.
KEY, OTHER = ('AIza' + 'Sy' + letter * 33 for letter in 'ab')


def setting(*apps, keys=(KEY,)):
    return json.dumps({'project_info': {'project_id': 'example'}, 'client': [
        {'client_info': {'android_client_info': {'package_name': app}}, 'api_key': [{'current_key': key} for key in keys]} for app in apps]})


def run(script, *args, firebase=''):
    env = {**os.environ, 'MODORI_PUBLIC_GOOGLE_SERVICES_JSON': firebase}
    return subprocess.run([sys.executable, '-B', ROOT / 'scripts' / script, *args], env=env, capture_output=True, text=True, encoding='utf8')


with tempfile.TemporaryDirectory() as folder:
    out = Path(folder) / 'google-services.json'
    for text in ['', 'no json', '{}', '[]', setting(), setting('org.example.other'), setting(APP, 'org.example.other'),
                 setting(APP, keys=()), setting(APP, keys=(KEY, OTHER)), json.dumps({'private_key': 'x'})]:
        result = run('public-firebase.py', APP, out, firebase=text)
        assert result.returncode and not out.exists(), text
        assert KEY not in result.stderr and 'Traceback' not in result.stderr, result.stderr
    assert run('public-firebase.py', APP, out, firebase=setting(APP)).returncode == 0
    assert json.loads(out.read_text()) == json.loads(setting(APP))

    package = Path(folder) / 'package'
    package.mkdir()
    for held, firebase, accepted in [('', '', True), (KEY, '', False), (KEY, setting(APP), True),
                                     (OTHER, setting(APP), False), (KEY + OTHER, setting(APP), False)]:
        (package / 'resources').write_text(f'values {held}')
        assert (run('check-public-build.py', package, firebase=firebase).returncode == 0) is accepted, (held, firebase)
print('Firebase setting checks passed')
