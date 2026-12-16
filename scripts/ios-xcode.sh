# Sourced by the iOS build and archive scripts only.
export DEVELOPER_DIR="${MODORI_IOS_DEVELOPER_DIR:-/Applications/Xcode-27.3.0.app/Contents/Developer}"
if [[ -z ${MODORI_IOS_DEVELOPER_DIR:-} && ! -d "$DEVELOPER_DIR" ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
if ! /usr/bin/xcrun --sdk iphoneos --show-sdk-path >/dev/null; then
  echo "Set MODORI_IOS_DEVELOPER_DIR to the Xcode installation with the iOS SDK." >&2
  exit 1
fi

# Dart native asset hooks keep PATH but discard DEVELOPER_DIR. Forward the
# selected Xcode to objective_c's xcrun without changing global xcode-select.
ios_tools=$(mktemp -d "${TMPDIR:-/tmp}/modori-ios-tools.XXXXXXXX")
trap 'rm -rf "$ios_tools"' EXIT
printf '#!/bin/bash\nexport DEVELOPER_DIR=%q\nexec /usr/bin/xcrun "$@"\n' \
  "$DEVELOPER_DIR" > "$ios_tools/xcrun"
chmod 700 "$ios_tools/xcrun"
export PATH="$ios_tools:$PATH"
