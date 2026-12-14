#!/usr/bin/env bash
# Builds dist/Mufflr.app from the Swift package.
#
# Usage: scripts/build-app.sh [debug|release]
#   VERSION=0.1.0 BUILD=1 SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh release
#   ARCH=arm64 scripts/build-app.sh release    # Apple silicon only (ARCH=x86_64 for Intel)
#   UNIVERSAL=1 scripts/build-app.sh release   # one app for Apple silicon and Intel
# Without SIGN_IDENTITY the app is signed with "Mufflr Local Signing" if it exists, otherwise ad hoc.
set -euo pipefail

configuration="${1:-release}"
root="$(cd "$(dirname "$0")/.." && pwd)"
app="$root/dist/Mufflr.app"
cd "$root"

version="${VERSION:-0.1.0}"
# Needs full history; CI checks out with fetch-depth 0 or passes BUILD.
build="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
local_identity="Mufflr Local Signing"
if [[ -z "${SIGN_IDENTITY:-}" ]] && security find-certificate -c "$local_identity" >/dev/null 2>&1; then
  # A stable local identity keeps macOS permissions (Bluetooth) across rebuilds.
  # Create it once with scripts/create-local-signing-identity.sh.
  identity="$local_identity"
else
  identity="${SIGN_IDENTITY:--}"
fi
arch_flags=()
if [[ -n "${UNIVERSAL:-}" ]]; then
  arch_flags=(--arch arm64 --arch x86_64)
elif [[ -n "${ARCH:-}" ]]; then
  arch_flags=(--arch "$ARCH")
fi
swift build --configuration "$configuration" --product Mufflr ${arch_flags[@]+"${arch_flags[@]}"}
bin="$(swift build --configuration "$configuration" --show-bin-path ${arch_flags[@]+"${arch_flags[@]}"})"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Mufflr" "$app/Contents/MacOS/Mufflr"
sed -e "s/\$(VERSION)/$version/" -e "s/\$(BUILD)/$build/" Resources/Info.plist > "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"

# App icon: Resources/AppIcon.icon is an Icon Composer document. actool turns it into Assets.car
# (Liquid Glass icon) plus AppIcon.icns for older consumers.
xcrun actool "$root/Resources/AppIcon.icon" --compile "$app/Contents/Resources" --app-icon AppIcon \
  --platform macosx --minimum-deployment-target 26.0 \
  --output-partial-info-plist "$root/.build/AppIcon-partial.plist" --errors --warnings >/dev/null

if [[ "$identity" == "-" || "$identity" == "$local_identity" ]]; then
  # Ad hoc or local: fine for running on this Mac, not for distribution.
  codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
else
  # Developer ID builds need a secure timestamp to be notarized.
  codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi
echo "Built $app ($version, build $build)"
