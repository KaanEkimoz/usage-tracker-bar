#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

Scripts/build.sh release ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO
app="build/Build/Products/Release/Usage Tracker.app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

mkdir "$stage/volume"
ditto "$app" "$stage/volume/Usage Tracker.app"
ln -s /Applications "$stage/volume/Applications"
hdiutil create -quiet -volname 'Usage Tracker' -srcfolder "$stage/volume" \
    -fs HFS+ -format UDZO "$stage/UsageTracker.dmg"
hdiutil verify -quiet "$stage/UsageTracker.dmg"

mkdir -p build/dmg
mv "$stage/UsageTracker.dmg" "build/dmg/UsageTracker-$version.dmg"
cp "build/dmg/UsageTracker-$version.dmg" build/dmg/UsageTracker.dmg
printf 'Built local DMG at %s\n' "build/dmg/UsageTracker-$version.dmg"
