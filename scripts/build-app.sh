#!/usr/bin/env bash
# Builds dist/Mufflr.app from the Swift package.
#
# Usage: scripts/build-app.sh [debug|release]
#   VERSION=0.1.0 BUILD=1 SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh release
# Without SIGN_IDENTITY the app is ad-hoc signed, which is enough to run it locally.
set -euo pipefail

configuration="${1:-release}"
root="$(cd "$(dirname "$0")/.." && pwd)"
app="$root/dist/Mufflr.app"
cd "$root"

version="${VERSION:-0.1.0}"
# Needs full history; CI checks out with fetch-depth 0 or passes BUILD.
build="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
identity="${SIGN_IDENTITY:--}"
swift build --configuration "$configuration" --product Mufflr
bin="$(swift build --configuration "$configuration" --show-bin-path)"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Mufflr" "$app/Contents/MacOS/Mufflr"
sed -e "s/\$(VERSION)/$version/" -e "s/\$(BUILD)/$build/" Resources/Info.plist > "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"

if [[ "$identity" == "-" ]]; then
  # Ad hoc: fine for running locally, not for distribution.
  codesign --force --options runtime --timestamp=none --sign - "$app"
else
  # Developer ID builds need a secure timestamp to be notarized.
  codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi
echo "Built $app ($version, build $build)"
