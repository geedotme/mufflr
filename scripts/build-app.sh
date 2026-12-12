#!/usr/bin/env bash
# Builds dist/Mufflr.app from the Swift package.
#
# Usage: scripts/build-app.sh [debug|release]
#   VERSION=0.1.0 BUILD=1 SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh release
# Without SIGN_IDENTITY the app is ad-hoc signed, which is enough to run it locally.
set -euo pipefail

configuration="${1:-release}"
version="${VERSION:-0.1.0}"
build="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
identity="${SIGN_IDENTITY:--}"

root="$(cd "$(dirname "$0")/.." && pwd)"
app="$root/dist/Mufflr.app"

cd "$root"
swift build --configuration "$configuration" --product Mufflr
bin="$(swift build --configuration "$configuration" --show-bin-path)"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Mufflr" "$app/Contents/MacOS/Mufflr"
sed -e "s/\$(VERSION)/$version/" -e "s/\$(BUILD)/$build/" Resources/Info.plist > "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"

codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
echo "Built $app ($version, build $build)"
