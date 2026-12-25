#!/bin/bash
# In a release run: fetch the Android core of each ABI as soon as its job has uploaded it.
# usage: scripts/release/fetch-android-core.sh FOLDER ABI...
# Writes FOLDER/failed when a job that builds it failed. Reads GH_TOKEN and GITHUB_RUN_ID.
set -euo pipefail
folder=$1
shift
trap 'touch "$folder/failed"' ERR
for abi in "$@"; do
  until gh run download "$GITHUB_RUN_ID" -R "$GITHUB_REPOSITORY" -n "core-$abi" -D "$folder/.$abi" 2>/dev/null; do
    rm -rf "$folder/.$abi"
    state=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/jobs?per_page=100" \
      --jq ".jobs[] | select(.name == \"core $abi\") | .conclusion // empty" || true)
    case "$state" in failure|cancelled|timed_out|skipped) echo "core $abi: $state"; false ;; esac
    sleep 5
  done
  mv "$folder/.$abi" "$folder/$abi"
  echo "core $abi arrived"
done
