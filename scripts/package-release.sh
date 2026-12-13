#!/usr/bin/env bash
# Builds the universal (Apple silicon + Intel) app and zips it as dist/Mufflr.zip for a GitHub release.
#
# Usage: VERSION=0.1.0 scripts/package-release.sh
# The asset keeps the same name in every release, so
# https://github.com/geedotme/mufflr/releases/latest/download/Mufflr.zip always serves the newest one.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

UNIVERSAL=1 scripts/build-app.sh release
codesign --verify --strict dist/Mufflr.app

rm -f dist/Mufflr.zip
# ditto keeps the code signature and extended attributes intact.
ditto -c -k --keepParent dist/Mufflr.app dist/Mufflr.zip

echo "Packaged dist/Mufflr.zip ($(lipo -archs dist/Mufflr.app/Contents/MacOS/Mufflr))"
shasum -a 256 dist/Mufflr.zip
