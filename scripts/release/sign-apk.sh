#!/bin/bash
# Sign the official Android app with its own key.
# usage: scripts/release/sign-apk.sh UNSIGNED.apk OUTPUT.apk
# Reads ANDROID_KEYSTORE (the .jks in base64) and ANDROID_KEYSTORE_PASSWORD. The key alias is "modori".
set -euo pipefail
umask 077
: "${ANDROID_KEYSTORE:?}" "${ANDROID_KEYSTORE_PASSWORD:?}"
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}
tools=$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '%s' "$ANDROID_KEYSTORE" | base64 --decode > "$tmp/key.jks"
printf '%s' "$ANDROID_KEYSTORE_PASSWORD" > "$tmp/pass"
"$tools/zipalign" -P 16 -f 4 "$1" "$tmp/aligned.apk"
"$tools/apksigner" sign --ks "$tmp/key.jks" --ks-key-alias modori --ks-pass "file:$tmp/pass" --out "$2" "$tmp/aligned.apk"
rm -f "$2.idsig"
"$tools/apksigner" verify --print-certs "$2" | grep -E 'SHA-256'
