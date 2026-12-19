#!/bin/sh
# The home-screen widget extension draws pictures with the same Rust renderer as Android.
# It is a separate program, so it links this small library instead of the app core.
set -eu
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:/opt/homebrew/opt/rustup/bin:/opt/homebrew/bin:$PATH"
# Let rustc select the SDK for each target, including macOS build scripts.
unset SDKROOT
case "${PLATFORM_NAME:-}" in
    iphoneos) target=aarch64-apple-ios ;;
    iphonesimulator) target=aarch64-apple-ios-sim ;;
    *) echo "Expected an iOS device or simulator SDK" >&2; exit 1 ;;
esac
cargo build --locked --release --target "$target" --target-dir "$PWD/target" -p modori-art-ffi
