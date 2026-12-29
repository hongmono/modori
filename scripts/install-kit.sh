#!/bin/sh
# @PRODUCT@ installer. package-kit.sh embeds the distribution URL and checksums.
set -eu
umask 077
export PATH="$HOME/.local/bin:$HOME/.bun/bin:$PATH:/opt/homebrew/bin:/usr/local/bin"
base='@BASE@'
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) name=@SLUG@-macos-arm64; hash='@MAC_ARM@' ;;
  Darwin-x86_64) name=@SLUG@-macos-x64; hash='@MAC_X64@' ;;
  *) echo 'The @PRODUCT@ hub runs on macOS only' >&2; exit 1 ;;
esac
if [ "$base" = '@''BASE@' ]; then
  cd "$(dirname "$0")/.."
  cargo build --locked --release -p modori-hub
  exec ./target/release/modori install
fi
[ "${#hash}" = 64 ] || { echo "Missing build for $name" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl --proto '=https' --proto-redir '=https' -fsSL "$base/$name" -o "$tmp/@SLUG@"
actual=$(shasum -a 256 "$tmp/@SLUG@")
[ "${actual%% *}" = "$hash" ] || { echo '@PRODUCT@ checksum mismatch' >&2; exit 1; }
chmod 700 "$tmp/@SLUG@"
"$tmp/@SLUG@" install
