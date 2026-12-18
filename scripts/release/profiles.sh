#!/bin/bash
# Install provisioning profiles given in base64, one per argument, where Xcode looks for them.
# usage: scripts/release/profiles.sh BASE64...
set -euo pipefail
dir="$HOME/Library/MobileDevice/Provisioning Profiles"
mkdir -p "$dir"
for encoded in "$@"; do
  tmp=$(mktemp)
  printf '%s' "$encoded" | base64 --decode > "$tmp"
  uuid=$(security cms -D -i "$tmp" | plutil -extract UUID raw -)
  name=$(security cms -D -i "$tmp" | plutil -extract Name raw -)
  mv "$tmp" "$dir/$uuid.mobileprovision"
  echo "Installed profile: $name"
done
