#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
slug=$(sh scripts/package-kit.sh --slug)
exec "$HOME/.local/bin/$slug" uninstall
