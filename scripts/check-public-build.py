#!/usr/bin/env python3
"""Reject a built package (APK, zip, folder or program) holding personal build inputs.

scripts/private-names.txt adds names to look for. It exists only beside private source.
"""
import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HOME = str(Path.home())
MARKERS = [HOME, HOME.replace('\\', '/'), '/Users/', 'AIzaSy', 'google-services.json', 'BEGIN PRIVATE' + ' KEY']
names = ROOT / 'scripts/private-names.txt'
if names.exists():
    MARKERS += [line for line in names.read_text(encoding='utf8').splitlines() if line and not line.startswith('#')]

# The official builds name their own repository, sponsor page and copyright holder on purpose.
OFFICIAL = json.loads((ROOT / 'branding/public.json').read_text(encoding='utf8'))
ADDRESSES = sorted({v for v in (OFFICIAL['sponsorUrl'], OFFICIAL['appReleases'], OFFICIAL['hubReleases']) if v}, key=len, reverse=True)
ADDRESSES += [f'{sign} 2026 {OFFICIAL["copyright"]}. All rights' for sign in ('©', '(C)')]


def without_addresses(data):
    for address in ADDRESSES:
        for code in ('utf8', 'utf-16le'):
            data = data.replace(address.encode(code), b'\0')
    return data


def entries(root):
    if root.is_dir():
        for path in root.rglob('*'):
            if path.is_file() and not path.is_symlink():
                yield str(path.relative_to(root)), without_addresses(path.read_bytes())
    elif zipfile.is_zipfile(root):
        with zipfile.ZipFile(root) as package:
            for name in package.namelist():
                yield name, without_addresses(package.read(name))
    else:
        yield root.name, without_addresses(root.read_bytes())


def context(data, needle):
    at = data.index(needle)
    return data[max(0, at - 40):at + 160].replace(b'\0', b'').decode('utf8', 'replace')


found = sorted({f'{marker} in {name}: {context(data, marker.encode(code))!r}' for name, data in entries(Path(sys.argv[1])) for marker in MARKERS
                for code in ('utf8', 'utf-16le') if marker.encode(code) in data})
if found:
    sys.exit('\n'.join(found))
print(f'No personal build inputs ({len(MARKERS)} markers)')
