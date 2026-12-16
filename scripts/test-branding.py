#!/usr/bin/env python3
"""Exercise the build generator on a fork without modifying the working tree."""
import json
import shutil
import subprocess
import tempfile
from pathlib import Path
from xml.etree import ElementTree

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as directory:
    dest = Path(directory)
    for file in ['scripts/branding.py', 'branding.json', 'app/macos/Runner/MacUpdate.swift',
                 'app/macos/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme',
                 'app/linux/CMakeLists.txt', 'app/linux/runner/my_application.cc',
                 'app/windows/runner/main.cpp', 'app/windows/runner/Runner.rc',
                 *(f'app/{os}/{part}' for os in ('macos', 'ios') for part in
                   ('Runner/Configs/AppInfo.xcconfig', 'Runner.xcodeproj/project.pbxproj'))]:
        (dest / file).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(root / file, dest / file)
    shutil.copytree(root / 'branding', dest / 'branding')
    config = dest / 'branding.json'
    data = json.loads(config.read_text())
    data.update(name='달 & 별', nameEn='Moon Star', androidApplicationId='org.example.moon',
                bundleId='org.example.star', appleTeamId='AA01112223', color='#123ABC', defaultHubUrl='https://example.org')
    config.write_text(json.dumps(data))
    def generate():
        subprocess.run(['python3', dest / 'scripts/branding.py'], check=True)
        return {p: p.read_bytes() for p in (dest / 'app').rglob('*') if p.is_file()}
    first = generate()
    assert first == generate()
    app = dest / 'app'
    assert (app / 'android/app/application-id.txt').read_text().strip() == 'org.example.moon'
    res = app / 'android/app/src/main/res'
    assert ElementTree.parse(res / 'values-ko/strings.xml').find('string').text == '달 & 별'
    assert ElementTree.parse(res / 'values-en/strings.xml').find('string').text == 'Moon Star'
    for platform in ('ios', 'macos'):
        runner = app / platform / 'Runner'
        assert 'org.example.star' in (runner / 'Configs/AppInfo.xcconfig').read_text()
        assert '달 & 별' in (runner / 'ko.lproj/InfoPlist.strings').read_text()
    assert 'Moon Star.app' in (app / 'macos/Runner.xcodeproj/project.pbxproj').read_text()
    assert 'identifier "org.example.star"' in (app / 'macos/Runner/MacUpdate.swift').read_text()
    assert 'subject.OU] = "AA01112223"' in (app / 'macos/Runner/MacUpdate.swift').read_text()
    dart = (app / 'lib/core/product.dart').read_text()
    assert '0xFF123ABC' in dart and 'https://example.org' in dart
    # A fork names its own update sources. A hub address without its key is refused.
    for change, accepted in [
        (dict(appReleases='example/moon', hubReleases='example/moon-hub', hubUpdateKey='A' * 43 + '='), True),
        (dict(appReleases='', hubReleases='', hubUpdateKey=''), True),
        (dict(hubReleases='example/moon-hub', hubUpdateKey=''), False),
        (dict(appReleases='https://example.org/moon', hubReleases='', hubUpdateKey=''), False),
    ]:
        config.write_text(json.dumps({**data, **change}))
        result = subprocess.run(['python3', dest / 'scripts/branding.py'], capture_output=True)
        assert (result.returncode == 0) is accepted, change
