#!/bin/bash
# Build one official public package from committed source. Nothing is uploaded or published.
# usage: scripts/build-public.sh android|macos|linux|windows
#        scripts/build-public.sh hub RUST_TARGET    one hub binary
#        scripts/build-public.sh android-core ABI   the Rust core of the Android app: arm64-v8a or x86_64
#        scripts/build-public.sh source EMPTY_DIR   only the source these are built from
set -euo pipefail
usage() { sed -n '3,6s/^# *//p' "$0" >&2; exit 1; }
target=${1:-}
case "$target" in
  android|macos|linux|windows) [[ $# = 1 ]] || usage ;;
  hub|source|android-core) [[ $# = 2 ]] || usage ;;
  *) usage ;;
esac
python=$(command -v python3 || command -v python)
if [[ "$target" = source ]]; then
  [[ -d "$2" && -z "$(ls -A "$2")" ]] || { echo 'An empty folder is required' >&2; exit 1; }
  tmp=$(cd "$2" && pwd)
else
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/modori-public.XXXXXXXX")
  trap 'rm -rf "$tmp"' EXIT
fi
cd "$(dirname "$0")/.."
root=$PWD
# The same source a fork gets, then the identity of the official public app.
if [[ -f scripts/publish-source.sh ]]; then
  bash scripts/publish-source.sh "$tmp"
else
  git archive HEAD | tar -x -C "$tmp"
fi
"$python" -B - "$root" "$tmp" <<'PY'
import json, sys
from pathlib import Path
root, tmp = map(Path, sys.argv[1:])
read = lambda path: json.loads(path.read_text(encoding="utf8"))
here, public, brand = read(root / "branding.json"), read(root / "branding/public.json"), read(tmp / "branding.json")
ids = ("androidApplicationId", "bundleId")
# Sharing an id would open, replace or update another installed app and its data.
if {public[k].lower() for k in ids} & {here[k].lower() for k in ids}:
    sys.exit("branding/public.json uses the app id of branding.json")
if any(public[k].startswith("org.example.") for k in ids):
    print("WARNING: temporary app id in branding/public.json. For tests only, never publish this build.", file=sys.stderr)
(tmp / "branding.json").write_text(json.dumps({**brand, **public}, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
PY
"$python" -B "$tmp/scripts/branding.py"
if [[ "$target" = source ]]; then echo "Official source ready: $tmp"; exit; fi
# Panic messages otherwise carry the builder's home folder into the app.
# The separator also keeps flags intact when a path contains a space.
native() { if command -v cygpath >/dev/null; then cygpath -w "$1"; else echo "$1"; fi; }
flags="--remap-path-prefix=$(native "${CARGO_HOME:-$HOME/.cargo}")=/cargo"$'\x1f'"--remap-path-prefix=$(native "$tmp")=/build"
# With the rust-src component installed, the standard library names local files too.
flags+=$'\x1f'"--remap-path-prefix=$(rustc --print sysroot)=/rust"
export CARGO_ENCODED_RUSTFLAGS="$flags"
# No signing key or owner's Firebase setting reaches a public build.
firebase=${MODORI_PUBLIC_GOOGLE_SERVICES_JSON:-}
unset MODORI_GOOGLE_SERVICES_JSON MODORI_PUBLIC_GOOGLE_SERVICES_JSON MODORI_KEYSTORE MODORI_KEYSTORE_PASSWORD MODORI_KEY_PASSWORD MODORI_KEY_ALIAS
export MODORI_UNSIGNED=1
mkdir -p "$root/dist"
check() { "$python" -B "$root/scripts/check-public-build.py" "$1"; }
if [[ "$target" = hub ]]; then
  cd "$tmp"
  slug=$(sh scripts/package-kit.sh --slug)
  case "$2" in
    aarch64-apple-darwin) name=$slug-macos-arm64 ;;
    x86_64-apple-darwin) name=$slug-macos-x64 ;;
    aarch64-unknown-linux-gnu) name=$slug-linux-arm64 ;;
    x86_64-unknown-linux-gnu) name=$slug-linux-x64 ;;
    x86_64-pc-windows-msvc) name=$slug-windows-x64.exe ;;
    *) echo "Unknown hub target: $2" >&2; exit 1 ;;
  esac
  # The app and the hub of one release share one version.
  MODORI_RELEASE_VERSION=$(sed -nE 's/^version: ([0-9.]+)[+].*/\1/p' app/pubspec.yaml)
  export MODORI_RELEASE_VERSION CARGO_PROFILE_RELEASE_STRIP=symbols
  test -n "$MODORI_RELEASE_VERSION"
  # Rust strips a Mac program with a tool that looks for its library in the wrong folder. Without
  # it the build only warns, and the builder's folders stay in the file.
  if [[ "$2" = *-apple-darwin ]]; then DYLD_FALLBACK_LIBRARY_PATH=$(rustc --print sysroot)/lib; export DYLD_FALLBACK_LIBRARY_PATH; fi
  cargo build --release --locked --target "$2" -p modori-hub --bin modori
  built=target/$2/release/modori
  if [[ "$name" == *.exe ]]; then built=$built.exe; fi
  check "$built"
  cp "$built" "$root/dist/$name"
  echo "Hub $MODORI_RELEASE_VERSION: dist/$name"
  exit
fi
if [[ "$target" = android-core ]]; then
  # The same command as app/android/app/build.gradle.kts, which takes the result from MODORI_ANDROID_CORE.
  case "$2" in arm64-v8a|x86_64) ;; *) echo "Unknown Android ABI: $2" >&2; exit 1 ;; esac
  cd "$tmp"
  cargo ndk -P 24 -o "$tmp/core" -t "$2" build --locked -p modori-core --release
  mkdir -p "$root/dist/android-core/$2"
  cp "$tmp/core/$2/libmodori_core.so" "$root/dist/android-core/$2/"
  echo "Android core: dist/android-core/$2"
  exit
fi
cd "$tmp/app"
# The finished package must carry the public app id, whatever generated it.
brand() { "$python" -c 'import json,sys; print(json.load(open("../branding.json", encoding="utf8"))[sys.argv[1]])' "$1"; }
same_id() {
  local want
  want=$(brand "$1")
  test "$2" = "$want" || { echo "Built app id is $2, expected $want" >&2; exit 1; }
}
# The desktop builds compile the Rust core in one of their last steps (app/desktop_core.cmake). Start it
# now, beside Flutter's own work. That step then finds it done, or waits for it, or shows its error.
core_early() {
  (cd "$tmp" && exec cargo build --locked --release -p modori-core) > "$tmp/core.log" 2>&1 &
  core=$!
  trap 'kill "$core" 2>/dev/null || true; wait "$core" 2>/dev/null || true; rm -rf "$tmp"' EXIT
}
case "$target" in
  android)
    # A phone that the relay wakes needs the Firebase setting of the public app, and only that one.
    if [[ -n "$(brand pushRelay)" ]]; then
      export MODORI_PUBLIC_GOOGLE_SERVICES_JSON=$firebase
      "$python" -B "$root/scripts/public-firebase.py" "$(brand androidApplicationId)" android/app/google-services.json
    fi
    flutter build apk --release --split-debug-info=build/symbols --dart-define=MODORI_DEFAULT_SERVER=
    apk=build/app/outputs/flutter-apk/app-release.apk
    signer=$(find "${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools" -name apksigner | sort | tail -1)
    if "$signer" verify "$apk" >/dev/null 2>&1; then echo 'A public build must not be signed here' >&2; exit 1; fi
    same_id androidApplicationId "$("${signer%apksigner}aapt2" dump packagename "$apk")"
    check "$apk"
    cp "$apk" "$root/dist/modori-android-unsigned.apk"
    ;;
  macos)
    # Ad-hoc signed. Sign and notarize separately before giving it to others.
    # One package for Apple Silicon and Intel.
    MODORI_UNIVERSAL=${MODORI_UNIVERSAL:-1} "$python" ../scripts/build-macos.py
    mv build/mac-symbols build/symbols
    same_id bundleId "$(plutil -extract CFBundleIdentifier raw build/mac-out/*.app/Contents/Info.plist)"
    check build/mac-out/*.app
    ditto -c -k --keepParent build/mac-out/*.app "$root/dist/modori-macos-unsigned.zip"
    ;;
  linux)
    # Rive has no Linux arm64 library.
    test "$(uname -m)" = x86_64
    core_early
    flutter build linux --verbose --release --split-debug-info=build/symbols --dart-define=MODORI_DEFAULT_SERVER=
    bundle=$(echo build/linux/*/release/bundle)
    check "$bundle"
    tar -czf "$root/dist/modori-linux-x64.tar.gz" -C "$bundle" .
    ;;
  windows)
    core_early
    flutter build windows --release --split-debug-info=build/symbols --dart-define=MODORI_DEFAULT_SERVER=
    check build/windows/x64/runner/Release
    "$python" -c 'import shutil,sys; shutil.make_archive(sys.argv[1],"zip",sys.argv[2])' \
      "$root/dist/modori-windows-x64" build/windows/x64/runner/Release
    ;;
esac
# The app leaves out the names of its functions. `flutter symbolize` reads a stack trace with these.
# They name local folders: keep them, do not publish them.
tar -czf "$root/dist/modori-$target-symbols.tar.gz" -C build symbols
