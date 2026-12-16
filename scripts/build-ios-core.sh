#!/bin/sh
# The iOS runner loads flutter_rust_bridge symbols from the signed executable.
set -eu
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
# Let rustc select the SDK for each target, including macOS build scripts.
unset SDKROOT
case "${PLATFORM_NAME:-}" in
    iphoneos) target=aarch64-apple-ios ;;
    iphonesimulator) target=aarch64-apple-ios-sim ;;
    *) echo "Expected an iOS device or simulator SDK" >&2; exit 1 ;;
esac
cargo build --locked --release --target "$target" --target-dir "$PWD/target" -p modori-core
