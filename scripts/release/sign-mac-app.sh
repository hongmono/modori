#!/bin/bash
# Sign, notarize and staple the official Mac app, then pack it as the release file.
# usage: scripts/release/sign-mac-app.sh UNSIGNED.zip OUTPUT.zip [OUTPUT.dmg]
# The zip feeds the in-app update; the disk image is what people download.
# The app has no provisioning profile, so it uses plain notifications.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
output=$2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ditto -x -k "$1" "$tmp/unpacked"
apps=("$tmp"/unpacked/*.app)
[[ ${#apps[@]} = 1 && -d ${apps[0]} ]] || { echo 'Expected one app' >&2; exit 1; }
app=${apps[0]}
team=$(python3 -c 'import json; print(json.load(open("branding.json"))["appleTeamId"])')
identity=$(security find-identity -v -p codesigning | awk -v team="($team)" '/Developer ID Application:/ && index($0,team) {print $2; exit}')
test -n "$identity" || { echo 'Developer ID Application identity unavailable' >&2; exit 1; }
test ! -e "$app/Contents/Helpers/modori-hub"
shopt -s nullglob
for bundle in "$app"/Contents/Frameworks/*.framework "$app"/Contents/Frameworks/*.dylib; do
  codesign --force --options runtime --timestamp --sign "$identity" "$bundle"
done
codesign --force --options runtime --timestamp --sign "$identity" --entitlements app/macos/Runner/Release.entitlements "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$tmp/notary.zip"
scripts/release/notarize.sh "$tmp/notary.zip"
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute "$app"
ditto -c -k --keepParent "$app" "$output"
echo "$output"
if [[ $# -ge 3 ]]; then
  scripts/release/mac-dmg.sh "$app" "$3"
fi
