#!/usr/bin/env python3
"""Build the Apple Silicon or universal runner with the macOS Command Line Tools (no Xcode.app required)."""
import hashlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import tempfile
import urllib.request
from pathlib import Path

os.environ["DEVELOPER_DIR"] = "/Library/Developer/CommandLineTools"
os.chdir(Path(__file__).resolve().parents[1] / "app")
out = Path("build/mac-out")
# Kept beside the app: `flutter symbolize` needs them to read a stack trace of this build.
symbols = Path("build/mac-symbols")
archs = ["arm64", "x86_64"] if os.environ.get("MODORI_UNIVERSAL", os.environ.get("MOCHI_UNIVERSAL")) == "1" else ["arm64"]
run_branding = Path("../scripts/branding.py")
subprocess.run(["python3", run_branding], check=True)
product = json.loads(Path("../branding.json").read_text())["nameEn"]
app = out / (product + ".app")
contents = app / "Contents"
resources = contents / "Resources"
runner = Path("macos/Runner")


def run(*args):
    subprocess.run(args, check=True)


run("flutter", "pub", "get", "--enforce-lockfile")
run("dart", "run", "rive_native:setup", "--platform", "macos")
# Rust strips the core with a tool that looks for its library in the wrong folder. Without it the
# build only warns, and the builder's folders stay in the file.
os.environ["DYLD_FALLBACK_LIBRARY_PATH"] = subprocess.run(["rustc", "--print", "sysroot"], check=True, capture_output=True, text=True).stdout.strip() + "/lib"
targets = {"arm64": "aarch64-apple-darwin", "x86_64": "x86_64-apple-darwin"}
for arch in archs:
    run("cargo", "build", "--release", "--locked", "-p", "modori-core", "--target", targets[arch])
# Dart native asset hooks retain PATH but drop DEVELOPER_DIR.
with tempfile.TemporaryDirectory(prefix="modori-macos-tools-") as tools:
    xcrun = Path(tools) / "xcrun"
    xcrun.write_text(f'#!/bin/sh\nexport DEVELOPER_DIR="{os.environ["DEVELOPER_DIR"]}"\nexec /usr/bin/xcrun "$@"\n')
    xcrun.chmod(0o700)
    subprocess.run(["flutter", "assemble", "--output=" + str(out), "-dTargetPlatform=darwin",
                    "-dTargetFile=lib/main.dart", "-dBuildMode=release", "-dDarwinArchs=" + " ".join(archs),
                    "-dTreeShakeIcons=true", "-dSplitDebugInfo=" + str(symbols), "release_macos_bundle_flutter_assets"],
                   check=True, env={**os.environ, "PATH": tools + os.pathsep + os.environ["PATH"]})
if app.exists():
    shutil.rmtree(app)
resources.mkdir(parents=True)
(contents / "MacOS").mkdir()
for framework in ("App.framework", "FlutterMacOS.framework"):
    run("ditto", out / framework, contents / "Frameworks" / framework)

core = contents / "Frameworks/libmodori_core.dylib"
run("lipo", "-create", *(Path("../target") / targets[a] / "release" / core.name for a in archs), "-output", core)
run("codesign", "--force", "--sign", "-", core)
for framework in (out / "native_assets").glob("*.framework"):
    run("ditto", framework, contents / "Frameworks" / framework.name)

plugins = [p for p in json.loads(Path(".flutter-plugins-dependencies").read_text())["plugins"]["macos"] if p["native_build"]]
# A plugin that another one imports is compiled first.
plugins.sort(key=lambda p: p["name"] != "flutter_webrtc")


def web_rtc(package):
    """The call library, as its plugin pins it. Kept between builds because it is large."""
    text = package.read_text()
    url = re.search(r'url: "(https://github\.com/webrtc-sdk/[^"]+)"', text)[1]
    checksum = re.search(r'checksum: "([0-9a-f]{64})"', text)[1]
    kept = Path("build/webrtc") / checksum
    if not kept.exists():
        kept.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=kept.parent) as folder:
            archive = Path(folder) / "WebRTC.zip"
            with urllib.request.urlopen(url, timeout=600) as answer, archive.open("wb") as file:
                shutil.copyfileobj(answer, file)
            if hashlib.sha256(archive.read_bytes()).hexdigest() != checksum:
                raise SystemExit("The downloaded WebRTC is not the one its plugin names")
            unpacked = Path(folder) / "unpacked"
            run("ditto", "-x", "-k", archive, unpacked)
            unpacked.rename(kept)
    return next(kept.glob("*.xcframework/macos-*/WebRTC.framework"))


for arch in archs:
    modules = out / ("swift-" + arch)
    modules.mkdir(exist_ok=True)
    # Apple Silicon CLT lacks Intel Swift compatibility shims for older macOS.
    minimum = "14.0" if arch == "x86_64" else "12.0"
    swift = ["xcrun", "swiftc", "-target", arch + "-apple-macos" + minimum, "-O", "-whole-module-optimization", "-F", out]
    libraries = []
    for plugin in plugins:
        name = plugin["name"]
        root = Path(plugin["path"]) / ("darwin" if plugin.get("shared_darwin_source") else "macos")
        source = root / name / "Sources" / name
        lib = modules / ("lib" + name + ".a")
        if name == "rive_native":
            # This runner uses CLT directly. Match the plugin's Objective-C++
            # target and force-load the symbols looked up through Dart FFI.
            native = root.parent / "native"
            archives = native / "build/macosx/bin/release"
            include = source / "include"
            module = modules / name
            module.mkdir(exist_ok=True)
            (module / "module.modulemap").write_text(
                f'module rive_native {{ header "{include}/rive_native_plugin.h" export * }}\n')
            obj = module / "plugin.o"
            run("xcrun", "clang++", "-target", arch + "-apple-macos" + minimum,
                "-std=c++17", "-fobjc-arc", "-fmodules", "-O2", "-F", out,
                "-I", include, "-I", native / "include", "-c", source / "rive_native_plugin.mm", "-o", obj)
            libraries += [obj, "-Xlinker", "-force_load", "-Xlinker", archives / "librive_native.a",
                          *(a for a in sorted(archives.glob("*.a")) if a.name != "librive_native.a"),
                          "-lc++", "-framework", "Metal", "-framework", "MetalKit",
                          "-framework", "AudioToolbox", "-framework", "AVFoundation"]
            continue
        if name == "flutter_webrtc":
            framework = web_rtc(root / name / "Package.swift")
            if arch == archs[0]:
                bundled = contents / "Frameworks" / framework.name
                run("ditto", framework, bundled)
                binary = bundled / "Versions/A/WebRTC"
                if len(archs) == 1:
                    run("lipo", binary, "-thin", arch, "-output", binary)
            swift += ["-F", framework.parent]
            include = source / "include" / name
            module = modules / name
            module.mkdir(exist_ok=True)
            (module / "module.modulemap").write_text(
                f'module {name} {{ umbrella "{include}" export * }}\n')
            for file in sorted(source.glob("*.m")):
                obj = module / (file.stem + ".o")
                run("xcrun", "clang", "-target", arch + "-apple-macos" + minimum, "-fobjc-arc", "-fmodules", "-O2", "-w",
                    "-F", out, "-F", framework.parent, "-I", include, "-c", file, "-o", obj)
                libraries.append(obj)
            libraries += ["-framework", "WebRTC", "-Xlinker", "-weak_framework", "-Xlinker", "ScreenCaptureKit"]
            continue
        run(*swift, "-I", modules, "-module-name", name, "-emit-library", "-static", "-emit-module",
            "-emit-module-path", modules / (name + ".swiftmodule"), "-o", lib, *sorted(source.rglob("*.swift")))
        libraries.append(lib)
        for manifest in source.rglob("PrivacyInfo.xcprivacy"):
            bundle = resources / (name + ".bundle")
            bundle.mkdir(exist_ok=True)
            shutil.copy(manifest, bundle)

    run(*swift, "-I", modules, "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
        "-framework", "FlutterMacOS", "-o", out / ("runner-" + arch),
        *sorted(runner.glob("*.swift")), "macos/Flutter/GeneratedPluginRegistrant.swift", *libraries)

run("lipo", "-create", *(out / ("runner-" + a) for a in archs), "-output", contents / "MacOS" / product)

shutil.copy("android/app/src/main/assets/space-host.html", resources)
for strings in runner.glob("*.lproj/InfoPlist.strings"):
    directory = resources / strings.parent.name
    directory.mkdir(exist_ok=True)
    shutil.copy(strings, directory)
icons = out / "AppIcon.iconset"
icons.mkdir(exist_ok=True)
for n in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        src = runner / f"Assets.xcassets/AppIcon.appiconset/app_icon_{n*scale}.png"
        shutil.copy(src, icons / (f"icon_{n}x{n}" + ("@2x" if scale == 2 else "") + ".png"))
run("iconutil", "-c", "icns", icons, "-o", resources / "AppIcon.icns")
settings = dict(line.split(" = ", 1) for line in (runner / "Configs/AppInfo.xcconfig").read_text().splitlines()
                if " = " in line and not line.startswith("//"))
version = next(line.split()[1].split("+")[0] for line in Path("pubspec.yaml").read_text().splitlines() if line.startswith("version:"))
settings.update(DEVELOPMENT_LANGUAGE="ko", EXECUTABLE_NAME=product, FLUTTER_BUILD_NAME=version, MACOSX_DEPLOYMENT_TARGET="12.0")
plist = (runner / "Info.plist").read_text()
for key, value in settings.items():
    plist = plist.replace("$(" + key + ")", value)
assert "$(" not in plist
info = plistlib.loads(plist.encode())
if "x86_64" in archs:
    info["LSMinimumSystemVersionByArchitecture"] = {"arm64": "12.0", "x86_64": "14.0"}
(contents / "Info.plist").write_bytes(plistlib.dumps(info))
for framework in (contents / "Frameworks").glob("*.framework"):
    run("codesign", "--force", "--sign", "-", framework)
run("codesign", "--force", "--sign", "-", "--entitlements", runner / "Release.entitlements", app)
print(app.resolve())
