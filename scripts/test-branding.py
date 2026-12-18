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
                 'app/android/app/build.gradle.kts', 'crates/modori-core/src/android.rs',
                 *(f'app/{os}/{part}' for os in ('macos', 'ios') for part in
                   ('Runner/Configs/AppInfo.xcconfig', 'Runner.xcodeproj/project.pbxproj'))]:
        (dest / file).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(root / file, dest / file)
    shutil.copytree(root / 'branding', dest / 'branding')
    shutil.copytree(root / 'app/android/app/src', dest / 'app/android/app/src')
    config = dest / 'branding.json'
    data = json.loads(config.read_text())
    original = dict(data)
    data.update(name='달 & 별', nameEn='Moon Star', androidApplicationId='org.example.moon',
                bundleId='org.example.star',
                androidNamespace='org.example.moon', copyright='Moon & Co', macUpdateBundle='', appleTeamId='AA01112223', color='#123ABC', defaultHubUrl='https://example.org',
                privacyUrl='https://example.org/privacy', sponsorUrl='https://example.org/sponsors/moon', pushRelay='https://push.example.org')
    config.write_text(json.dumps(data))
    def generate():
        subprocess.run(['python3', dest / 'scripts/branding.py'], check=True)
        return {p: p.read_bytes() for p in (dest / 'app').rglob('*') if p.is_file()}
    committed = {p: p.read_bytes() for p in (dest / 'app/android/app/src').rglob('*') if p.is_file()}
    rust = dest / 'crates/modori-core/src/android.rs'
    committed_rust = rust.read_bytes()
    first = generate()
    assert first == generate()
    app = dest / 'app'
    assert (app / 'android/app/application-id.txt').read_text().strip() == 'org.example.moon'
    res = app / 'android/app/src/main/res'
    assert ElementTree.parse(res / 'values/brand.xml').find("string[@name='push_relay']").text == 'https://push.example.org'
    assert 'const pushRelay = "https://push.example.org";' in (app / 'lib/core/product.dart').read_text()
    assert ElementTree.parse(res / 'values-ko/strings.xml').find('string').text == '달 & 별'
    assert ElementTree.parse(res / 'values-en/strings.xml').find('string').text == 'Moon Star'
    for platform in ('ios', 'macos'):
        runner = app / platform / 'Runner'
        assert 'org.example.star' in (runner / 'Configs/AppInfo.xcconfig').read_text()
        assert '달 & 별' in (runner / 'ko.lproj/InfoPlist.strings').read_text()
    # The notification service and its Keychain group follow the app id.
    assert 'MODORI_APP_ID = org.example.star\n' in (app / 'ios/Runner/Configs/AppInfo.xcconfig').read_text()
    assert 'Moon Star.app' in (app / 'macos/Runner.xcodeproj/project.pbxproj').read_text()
    assert 'identifier "org.example.star"' in (app / 'macos/Runner/MacUpdate.swift').read_text()
    assert 'subject.OU] = "AA01112223"' in (app / 'macos/Runner/MacUpdate.swift').read_text()
    # Each app id keeps its own data folder on Linux and Windows too.
    assert 'APPLICATION_ID "org.example.star"' in (app / 'linux/CMakeLists.txt').read_text()
    assert 'VALUE "CompanyName", "org.example"' in (app / 'windows/runner/Runner.rc').read_text()
    assert 'updateBundle = "Moon Star.app"' in (app / 'macos/Runner/MacUpdate.swift').read_text()
    assert 'Copyright © 2026 Moon & Co. All' in (app / 'macos/Runner/Configs/AppInfo.xcconfig').read_text()
    assert '(C) 2026 Moon & Co. All' in (app / 'windows/runner/Runner.rc').read_text()
    # The Android code, its layouts and the app core agree on the package.
    old = original['androidNamespace']
    code = list((app / 'android/app/src').rglob('*.kt'))
    assert code and all(p.parent.as_posix().endswith('kotlin/org/example/moon') for p in code)
    for path in [*code, *(app / 'android/app/src').rglob('*.xml'), app / 'android/app/build.gradle.kts']:
        assert old not in path.read_text(), path
    assert 'fn Java_org_example_moon_' in rust.read_text() and old.replace('.', '_') not in rust.read_text()
    # Going back restores every file, so the owner's app can be built from a neutral source.
    config.write_text(json.dumps({**data, **{k: original[k] for k in ('name', 'nameEn', 'androidNamespace', 'notificationColor', 'pushRelay')}}))
    generate()
    assert committed == {p: p.read_bytes() for p in committed if p.exists()} and rust.read_bytes() == committed_rust
    dart = (app / 'lib/core/product.dart').read_text()
    assert '0xFF123ABC' in dart and 'https://example.org' in dart
    assert 'const privacyUrl = "https://example.org/privacy";' in dart
    assert 'const sponsorUrl = "https://example.org/sponsors/moon";' in dart
    # A fork names its own update sources and push relay. A hub address without its key is refused.
    for change, accepted in [
        (dict(appReleases='example/moon', hubReleases='example/moon-hub', hubUpdateKey='A' * 43 + '='), True),
        (dict(appReleases='', hubReleases='', hubUpdateKey=''), True),
        (dict(hubReleases='example/moon-hub', hubUpdateKey=''), False),
        (dict(appReleases='https://example.org/moon', hubReleases='', hubUpdateKey=''), False),
        (dict(pushRelay=''), True),
        (dict(pushRelay='https://push.example.org'), True),
        (dict(pushRelay='http://push.example.org'), False),
        (dict(pushRelay='https://push.example.org/v1'), False),
        (dict(privacyUrl=''), True),
        (dict(privacyUrl='http://example.org/privacy'), False),
        (dict(sponsorUrl=''), True),
        (dict(sponsorUrl='http://example.org/sponsors/moon'), False),
        (dict(sponsorUrl='example.org/sponsors/moon'), False),
        (dict(sponsorUrl='https://'), False),
        (dict(sponsorUrl='https://user:secret@example.org/moon'), False),
        (dict(sponsorUrl='https://example.org/a b'), False),
    ]:
        config.write_text(json.dumps({**data, **change}))
        result = subprocess.run(['python3', dest / 'scripts/branding.py'], capture_output=True)
        assert (result.returncode == 0) is accepted, change
