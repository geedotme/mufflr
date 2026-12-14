#!/usr/bin/env bash
# Builds Mufflr for Apple silicon and for Intel and wraps each in a disk image for a GitHub release:
#   dist/Mufflr-AppleSilicon.dmg  (arm64)
#   dist/Mufflr-Intel.dmg         (x86_64)
#
# Usage: scripts/package-release.sh
# Asset names stay the same in every release, so links like
# https://github.com/geedotme/mufflr/releases/latest/download/Mufflr-AppleSilicon.dmg always serve the newest.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

# Lays out the open window: app on the left, Applications on the right. Needs Finder; skipped if
# Finder can't be scripted (the image still works, just without the arranged window).
arrange_window() {
  local volume="$1"
  osascript <<EOF || echo "warning: couldn't arrange the disk image window; continuing" >&2
tell application "Finder"
  tell disk "$volume"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 740, 460}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 128
    set position of item "Mufflr.app" of container window to {140, 150}
    set position of item "Applications" of container window to {400, 150}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
}

package() {
  local arch="$1" name="$2"
  ARCH="$arch" scripts/build-app.sh release
  codesign --verify --strict dist/Mufflr.app
  [[ "$(lipo -archs dist/Mufflr.app/Contents/MacOS/Mufflr)" == "$arch" ]]

  local stage volume="Mufflr" rw="dist/.Mufflr-rw.dmg" mount
  stage="$(mktemp -d)"
  ditto dist/Mufflr.app "$stage/Mufflr.app"
  ln -s /Applications "$stage/Applications"

  rm -f "$rw" "dist/$name"
  hdiutil create -quiet -volname "$volume" -srcfolder "$stage" -fs HFS+ -format UDRW "$rw"
  rm -rf "$stage"

  mount="$(hdiutil attach -readwrite -noverify -noautoopen "$rw" | awk -F'\t' '/\/Volumes\// {print $NF}')"
  arrange_window "$(basename "$mount")"
  sync
  hdiutil detach -quiet "$mount"

  hdiutil convert -quiet "$rw" -format UDZO -imagekey zlib-level=9 -o "dist/$name"
  rm -f "$rw"
  hdiutil verify -quiet "dist/$name"
  echo "Packaged dist/$name ($arch)"
}

package arm64 Mufflr-AppleSilicon.dmg
package x86_64 Mufflr-Intel.dmg

shasum -a 256 dist/Mufflr-AppleSilicon.dmg dist/Mufflr-Intel.dmg
