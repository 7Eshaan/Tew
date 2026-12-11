#!/usr/bin/env bash
set -euo pipefail

# Release script: Builds universal Tew.app with Developer ID + Hardened Runtime,
# creates a signed DMG, notarizes with Apple Notary Service, and staples the ticket.
#
# Required env vars:
#   DEVELOPER_ID_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE="TewNotary"   (created via: xcrun notarytool store-credentials)
# Optional:
#   VERSION="0.2.0"
#   SPARKLE_PUBLIC_ED_KEY="..."

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-0.2.0}"
IDENTITY="${DEVELOPER_ID_IDENTITY:?Set DEVELOPER_ID_IDENTITY='Developer ID Application: Name (TEAMID)'}"
NOTARY_PROFILE="${NOTARY_PROFILE:?Set NOTARY_PROFILE to your notarytool keychain profile}"

"$ROOT_DIR/scripts/build-tew.sh"

APP_DIR="$ROOT_DIR/build/Tew.app"
DMG_STAGING="$ROOT_DIR/build/dmg-staging"
DMG_PATH="$ROOT_DIR/build/Tew-${VERSION}.dmg"

rm -rf "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$DMG_STAGING"
cp -R "$APP_DIR" "$DMG_STAGING/Tew.app"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create \
  -volname "Tew" \
  -srcfolder "$DMG_STAGING" \
  -ov -format UDZO \
  "$DMG_PATH"

codesign --force --timestamp --sign "$IDENTITY" "$DMG_PATH"

echo "Submitting $DMG_PATH for notarization..."
xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG_PATH"

echo "Verifying Gatekeeper assessment..."
spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG_PATH"
shasum -a 256 "$DMG_PATH"
echo "Release DMG ready: $DMG_PATH"
