#!/bin/bash
# Send one signed archive to Apple and wait for the answer.
# usage: scripts/release/notarize.sh ARCHIVE.zip
# Reads NOTARY_API_KEY (the .p8 text), NOTARY_API_KEY_ID and NOTARY_API_ISSUER.
set -euo pipefail
umask 077
: "${NOTARY_API_KEY:?}" "${NOTARY_API_KEY_ID:?}" "${NOTARY_API_ISSUER:?}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '%s\n' "$NOTARY_API_KEY" > "$tmp/key.p8"
if ! xcrun notarytool submit "$1" --key "$tmp/key.p8" --key-id "$NOTARY_API_KEY_ID" --issuer "$NOTARY_API_ISSUER" \
    --wait --timeout 30m --output-format json > "$tmp/result.json"; then
  echo "Notary submission failed" >&2
  exit 1
fi
status=$(plutil -extract status raw "$tmp/result.json")
if [[ "$status" != Accepted ]]; then
  id=$(plutil -extract id raw "$tmp/result.json" 2>/dev/null || true)
  [[ -n "$id" ]] && xcrun notarytool log "$id" --key "$tmp/key.p8" --key-id "$NOTARY_API_KEY_ID" --issuer "$NOTARY_API_ISSUER" || true
  echo "Notarization: $status" >&2
  exit 1
fi
