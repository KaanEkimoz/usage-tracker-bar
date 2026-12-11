#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

Scripts/build.sh release ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO
app="build/Build/Products/Release/AI Usage Tracker.app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

mkdir "$stage/volume"
packaged_app="$stage/volume/AI Usage Tracker.app"
ditto "$app" "$packaged_app"
ln -s /Applications "$stage/volume/Applications"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    team=$(codesign -dv "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
    identity=$(security find-identity -v -p codesigning | awk -v team="($team)" '
        /Developer ID Application:/ && index($0, team) { print $2; exit }
    ')
    if [[ -z "$team" || -z "$identity" ]]; then
        echo "A Developer ID Application identity for the app's team is required." >&2
        exit 1
    fi

    sign_bundle() {
        local bundle="$1" entitlements="$2"
        codesign -d --entitlements :- "$bundle" > "$entitlements" 2>/dev/null
        local sign_options=(--force --sign "$identity" --options runtime --timestamp)
        if [[ -s "$entitlements" ]]; then
            /usr/libexec/PlistBuddy -c 'Delete :com.apple.security.get-task-allow' "$entitlements" 2>/dev/null || true
            plutil -lint "$entitlements"
            sign_options+=(--entitlements "$entitlements")
        fi
        codesign "${sign_options[@]}" "$bundle"
    }

    sparkle="$packaged_app/Contents/Frameworks/Sparkle.framework"
    components="$sparkle/Versions/B"
    for service in "$components"/XPCServices/*.xpc; do
        if [[ -d "$service" ]]; then
            sign_bundle "$service" "$stage/sparkle.entitlements"
        fi
    done
    sign_bundle "$components/Autoupdate" "$stage/sparkle.entitlements"
    sign_bundle "$components/Updater.app" "$stage/sparkle.entitlements"
    sign_bundle "$sparkle" "$stage/sparkle.entitlements"
    sign_bundle "$packaged_app/Contents/PlugIns/UsageTrackerWidget.appex" "$stage/widget.entitlements"
    sign_bundle "$packaged_app" "$stage/app.entitlements"
    codesign --verify --deep --strict "$packaged_app"
fi

dmg="$stage/UsageTracker.dmg"
hdiutil create -quiet -volname 'AI Usage Tracker' -srcfolder "$stage/volume" \
    -fs HFS+ -format UDZO "$dmg"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    codesign --sign "$identity" --timestamp "$dmg"
    notary_result="$stage/notarization.json"
    xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json > "$notary_result"
    if [[ "$(plutil -extract status raw "$notary_result")" != Accepted ]]; then
        cat "$notary_result" >&2
        exit 1
    fi
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
    codesign --verify "$dmg"
fi
hdiutil verify -quiet "$dmg"

mkdir -p build/dmg
mv "$dmg" "build/dmg/UsageTracker-$version.dmg"
cp "build/dmg/UsageTracker-$version.dmg" build/dmg/UsageTracker.dmg
printf 'Built DMG at %s\n' "build/dmg/UsageTracker-$version.dmg"
