#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

case "${1:-release}" in
    release) config=Release ;;
    debug) config=Debug ;;
    *) echo "Usage: Scripts/build.sh [release|debug]" >&2; exit 2 ;;
esac

xcodegen generate
xcodebuild -project UsageTracker.xcodeproj -scheme UsageTracker \
    -configuration "$config" -destination 'generic/platform=macOS' \
    -derivedDataPath build "${@:2}" build

app="build/Build/Products/$config/AI Usage Tracker.app"
codesign --verify --deep --strict "$app"
printf 'Built %s\n' "$app"
