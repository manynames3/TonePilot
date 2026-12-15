#!/bin/zsh
# Package an already notarized app. Never replace an existing release archive.
set -euo pipefail
app="${1:?Usage: package-preview.sh /path/to/TonePilot.app NEW-OUTPUT-DIRECTORY}"
out="${2:?Supply a new output directory}"
publisher="${TEAM_ID:?Set TEAM_ID to the expected Apple developer team}"
[[ "${app:t}" == TonePilot.app ]] || { echo "Expected TonePilot.app" >&2; exit 1; }

verify_distribution() {
    local bundle="$1" binary info
    /usr/bin/codesign --verify --deep --strict --verbose=1 "$bundle"
    for binary in "$bundle" "$bundle/Contents/Helpers/node" "$bundle/Contents/MacOS/TonePilotAnalyzer"; do
        info="$(/usr/bin/codesign -dvvv "$binary" 2>&1)"
        [[ "$info" == *"TeamIdentifier=$publisher"$'\n'* ]] ||
            { echo "Unexpected signing team on $binary" >&2; exit 1; }
        [[ "$info" == *"Authority=Developer ID Application:"* && "$info" == *"Timestamp="* && "$info" == *"(runtime)"* ]] ||
            { echo "Missing Developer ID, secure timestamp or hardened runtime on $binary" >&2; exit 1; }
    done
    /usr/bin/xcrun stapler validate "$bundle"
    /usr/sbin/spctl --assess --type execute --verbose=4 "$bundle"
    /usr/bin/syspolicy_check distribution "$bundle"
}

test "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = app.tonepilot.mac
verify_distribution "$app"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
/usr/bin/ditto -c -k --keepParent "$app" "$stage/TonePilot-macOS.zip"
/usr/bin/ditto -x -k "$stage/TonePilot-macOS.zip" "$stage/check"
verify_distribution "$stage/check/TonePilot.app"
"$stage/check/TonePilot.app/Contents/MacOS/TonePilotAnalyzer" --selftest >/dev/null
mkdir "$out"
mv "$stage/TonePilot-macOS.zip" "$out/"
(cd "$out" && /usr/bin/shasum -a 256 TonePilot-macOS.zip > TonePilot-macOS.zip.sha256)
echo "Verified private preview in $out"
