#!/bin/bash
# Put a signed and stapled Mac app in a disk image to drag into Applications, then sign,
# notarize and staple the image. People download it; the in-app update keeps the zip.
# usage: scripts/release/mac-dmg.sh SIGNED.app OUTPUT.dmg
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
app=$1
output=$2
team=$(python3 -c 'import json; print(json.load(open("branding.json"))["appleTeamId"])')
identity=$(security find-identity -v -p codesigning | awk -v team="($team)" '/Developer ID Application:/ && index($0,team) {print $2; exit}')
test -n "$identity" || { echo 'Developer ID Application identity unavailable' >&2; exit 1; }
tools=$(mktemp -d)
trap 'rm -rf "$tools"' EXIT
python3 -m venv "$tools/venv"
"$tools/venv/bin/pip" install --quiet --disable-pip-version-check dmgbuild==1.6.5 ds-store==1.3.1 mac-alias==2.2.2
rm -f "$output"
volume=$(python3 -c 'import json; print(json.load(open("branding.json"))["nameEn"])')
"$tools/venv/bin/dmgbuild" -s scripts/release/mac-dmg.py -D app="$app" "$volume" "$output" >/dev/null
codesign --force --timestamp --sign "$identity" "$output"
scripts/release/notarize.sh "$output"
xcrun stapler staple "$output"
xcrun stapler validate "$output"
spctl --assess --type open --context context:primary-signature "$output"
echo "$output"
