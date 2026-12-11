#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:-}"
notes="${2:-}"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Usage: Scripts/make-appcast.sh <version> [release-notes.md]" >&2
    exit 2
fi

tools="build/SourcePackages/artifacts/sparkle/Sparkle/bin"
dmg="build/dmg/UsageTracker-$version.dmg"
[[ -x "$tools/generate_appcast" && -x "$tools/sign_update" ]] || {
    echo "Build AI Usage Tracker to resolve the Sparkle tools first." >&2
    exit 1
}
xcrun stapler validate "$dmg"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp "$dmg" "$stage/"
if [[ -n "$notes" ]]; then
    cp "$notes" "$stage/UsageTracker-$version.md"
fi

account="${SPARKLE_KEY_ACCOUNT:-UsageTracker}"
"$tools/generate_appcast" --account "$account" --maximum-deltas 0 --embed-release-notes \
    --download-url-prefix "https://github.com/KaanEkimoz/usage-tracker-bar/releases/download/v$version/" "$stage"
"$tools/sign_update" --account "$account" --verify "$stage/appcast.xml"
cp "$stage/appcast.xml" build/dmg/appcast.xml
printf 'Verified signed feed at build/dmg/appcast.xml\n'
