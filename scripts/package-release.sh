#!/usr/bin/env bash
# Builds Mufflr for Apple silicon and for Intel and zips each for a GitHub release:
#   dist/Mufflr-AppleSilicon.zip  (arm64)
#   dist/Mufflr-Intel.zip         (x86_64)
#
# Usage: VERSION=0.1.0 scripts/package-release.sh
# Asset names stay the same in every release, so links like
# https://github.com/geedotme/mufflr/releases/latest/download/Mufflr-AppleSilicon.zip always serve the newest.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

package() {
  local arch="$1" name="$2"
  ARCH="$arch" scripts/build-app.sh release
  codesign --verify --strict dist/Mufflr.app
  [[ "$(lipo -archs dist/Mufflr.app/Contents/MacOS/Mufflr)" == "$arch" ]]
  rm -f "dist/$name"
  # ditto keeps the code signature and extended attributes intact.
  ditto -c -k --keepParent dist/Mufflr.app "dist/$name"
  echo "Packaged dist/$name ($arch)"
}

package arm64 Mufflr-AppleSilicon.zip
package x86_64 Mufflr-Intel.zip

shasum -a 256 dist/Mufflr-AppleSilicon.zip dist/Mufflr-Intel.zip
