#!/bin/bash
set -eu
cd "$(dirname "$0")/../app"
source ../scripts/ios-xcode.sh
flutter pub get
python3 ../scripts/branding.py
flutter build ios "$@"
