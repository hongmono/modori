#!/bin/bash
# Put the signing identities of a release into a throwaway keychain on a build computer.
# usage: scripts/release/keychain.sh    (reads APPLE_SIGNING_P12 in base64 and APPLE_SIGNING_P12_PASSWORD)
# The keychain lives in RUNNER_TEMP and is gone with the job. Its own password is random.
set -euo pipefail
umask 077
: "${APPLE_SIGNING_P12:?}" "${APPLE_SIGNING_P12_PASSWORD:?}"
dir=${RUNNER_TEMP:-$(mktemp -d)}
keychain=$dir/release.keychain-db
pass=$(openssl rand -hex 24)
printf '%s' "$APPLE_SIGNING_P12" | base64 --decode > "$dir/signing.p12"
security create-keychain -p "$pass" "$keychain"
security set-keychain-settings -lut 7200 "$keychain"
security unlock-keychain -p "$pass" "$keychain"
security import "$dir/signing.p12" -k "$keychain" -P "$APPLE_SIGNING_P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security -T /usr/bin/productbuild
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$keychain" >/dev/null
rm -f "$dir/signing.p12"
# shellcheck disable=SC2046
security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')
security find-identity -v -p codesigning "$keychain" | grep -c 'valid identities' >/dev/null
