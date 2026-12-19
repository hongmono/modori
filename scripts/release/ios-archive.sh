#!/bin/bash
# Archive the official iPhone app and export the signed .ipa for App Store Connect.
# usage: scripts/release/ios-archive.sh OFFICIAL_SOURCE_DIR OUTPUT_DIR
# OFFICIAL_SOURCE_DIR comes from `bash scripts/build-public.sh source DIR`. Needs the
# "Apple Distribution" identity and the three App Store profiles named below.
set -euo pipefail
[[ $# = 2 ]] || { sed -n '3,5s/^# *//p' "$0" >&2; exit 1; }
source_dir=$(cd "$1" && pwd)
mkdir -p "$2"
out=$(cd "$2" && pwd)
app_profile=${MODORI_IOS_PROFILE:-Modori Public App Store}
extension_profile=${MODORI_IOS_EXTENSION_PROFILE:-Modori Notification Service App Store}
widgets_profile=${MODORI_IOS_WIDGETS_PROFILE:-Modori Home Widgets App Store}
read -r team bundle < <(python3 -c 'import json,sys; b=json.load(open(sys.argv[1])); print(b["appleTeamId"], b["bundleId"])' "$source_dir/branding.json")
cd "$source_dir"
# shellcheck disable=SC1091
source scripts/ios-xcode.sh
# From April 2027 App Store Connect takes iPhone apps built with the iOS 27 SDK or later only
# (ITMS-90725). Stop before an upload Apple warns about or refuses.
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
(( ${sdk%%.*} >= 27 )) || {
  echo "The iOS $sdk SDK is too old: App Store Connect needs the iOS 27 SDK or later (Xcode 27)." >&2
  exit 1
}
bash scripts/build-ios.sh --release --config-only --no-codesign --dart-define=MODORI_DEFAULT_SERVER=
cd app
# Profiles come from the xcconfig of each target. Swift packages reject one on the command line.
xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$out/Runner.xcarchive" -jobs 4 \
  DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" \
  MODORI_IOS_PROFILE="$app_profile" MODORI_IOS_EXTENSION_PROFILE="$extension_profile" \
  MODORI_IOS_WIDGETS_PROFILE="$widgets_profile" archive
python3 - "$out/ExportOptions.plist" "$team" "$bundle" "$app_profile" "$extension_profile" "$widgets_profile" <<'PY'
import plistlib, sys
path, team, bundle, app, extension, widgets = sys.argv[1:]
with open(path, 'wb') as f:
    plistlib.dump(dict(method='app-store-connect', destination='export', teamID=team,
                       signingStyle='manual', signingCertificate='Apple Distribution',
                       provisioningProfiles={bundle: app, bundle + '.NotificationService': extension,
                                             bundle + '.HomeWidgets': widgets},
                       uploadSymbols=True, manageAppVersionAndBuildNumber=False), f)
PY
xcodebuild -exportArchive -archivePath "$out/Runner.xcarchive" -exportPath "$out/export" \
  -exportOptionsPlist "$out/ExportOptions.plist"
ls "$out"/export/*.ipa
