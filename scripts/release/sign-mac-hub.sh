#!/bin/bash
# Sign the two Mac hubs of a release with Developer ID and have Apple check them.
# Do this before scripts/package-kit.sh, which writes their checksums into the installer.
# A lone program cannot hold Apple's ticket. macOS asks for it when the file came from a browser.
# usage: scripts/release/sign-mac-hub.sh FOLDER
set -euo pipefail
folder=$(cd "${1:?usage: scripts/release/sign-mac-hub.sh FOLDER}" && pwd)
cd "$(dirname "$0")/../.."
read -r slug team < <(python3 -c 'import json; b = json.load(open("branding.json")); print(b["slug"], b["appleTeamId"])')
identity=$(security find-identity -v -p codesigning | awk -v team="($team)" '/Developer ID Application:/ && index($0,team) {print $2; exit}')
test -n "$identity" || { echo 'Developer ID Application identity unavailable' >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/hub"
for arch in arm64 x64; do
  file="$folder/$slug-macos-$arch"
  codesign --force --options runtime --timestamp --identifier "app.$slug.hub" --sign "$identity" "$file"
  codesign --verify --strict "$file"
  cp "$file" "$tmp/hub/"
done
ditto -c -k --keepParent "$tmp/hub" "$tmp/hub.zip"
scripts/release/notarize.sh "$tmp/hub.zip"
for arch in arm64 x64; do
  # The ticket can take a moment to reach every server.
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if codesign --verify -R='notarized' --check-notarization "$folder/$slug-macos-$arch" 2>/dev/null; then echo "Notarized $slug-macos-$arch"; continue 2; fi
    sleep 10
  done
  echo "Apple does not confirm $slug-macos-$arch" >&2
  exit 1
done
