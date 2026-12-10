#!/usr/bin/env bash
set -euo pipefail

# Free ($0) Release Packaging Script (no Apple Developer account required)
# Builds universal (arm64 + x86_64) ad-hoc signed Tew.app, packages .dmg and .zip,
# and prints the SHA-256 hashes for GitHub Releases and your Homebrew tap.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-0.1.0}"

"$ROOT_DIR/scripts/build-tew.sh"

APP_DIR="$ROOT_DIR/build/Tew.app"
DMG_STAGING="$ROOT_DIR/build/dmg-staging"
DMG_PATH="$ROOT_DIR/build/Tew-${VERSION}.dmg"
ZIP_PATH="$ROOT_DIR/build/Tew-${VERSION}.zip"

rm -rf "$DMG_STAGING" "$DMG_PATH" "$ZIP_PATH"
mkdir -p "$DMG_STAGING"
cp -R "$APP_DIR" "$DMG_STAGING/Tew.app"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create \
  -volname "Tew" \
  -srcfolder "$DMG_STAGING" \
  -ov -format UDZO \
  "$DMG_PATH"

ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo ""
echo "=== Free Release Artifacts Ready ==="
echo "DMG: $DMG_PATH"
shasum -a 256 "$DMG_PATH"
echo "ZIP: $ZIP_PATH"
shasum -a 256 "$ZIP_PATH"
