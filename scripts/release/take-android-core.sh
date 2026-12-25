#!/bin/bash
# Take the Rust core of the Android app from the folder that other build jobs fill, and wait for it.
# usage: scripts/release/take-android-core.sh FROM TO ABI...
# FROM/ABI must appear whole (moved into place). FROM/failed ends the wait.
set -euo pipefail
[[ $# -ge 3 ]] || { sed -n '3,4s/^# *//p' "$0" >&2; exit 1; }
from=$1 to=$2
shift 2
for abi in "$@"; do
  until [[ -d "$from/$abi" ]]; do
    [[ ! -e "$from/failed" ]] || { echo "The core for $abi was not built" >&2; exit 1; }
    (( SECONDS < 1500 )) || { echo "The core for $abi did not arrive in 25 minutes" >&2; exit 1; }
    sleep 2
  done
  test -s "$from/$abi/libmodori_core.so"
  mkdir -p "$to/$abi"
  cp "$from/$abi/libmodori_core.so" "$to/$abi/"
  echo "Took the core for $abi"
done
