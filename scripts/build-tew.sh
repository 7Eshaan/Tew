#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/Tew.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"

SDK_PATH="${SDKROOT:-$(xcrun --show-sdk-path)}"
if [ ! -e "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ] && [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]; then
  SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi

echo "Building Tew (universal: arm64 + x86_64) using SDK: $SDK_PATH..."

TMPDIR=/tmp SDKROOT="$SDK_PATH" CLANG_MODULE_CACHE_PATH=/tmp/clang-mc \
swift build --disable-sandbox --package-path "$ROOT_DIR" -c release \
  --triple arm64-apple-macosx14.0 \
  --scratch-path "$ROOT_DIR/.build-arm64" \
  --product Tew \
  -Xswiftc -sdk -Xswiftc "$SDK_PATH" \
  -Xswiftc -module-cache-path -Xswiftc /tmp/swift-mc

TMPDIR=/tmp SDKROOT="$SDK_PATH" CLANG_MODULE_CACHE_PATH=/tmp/clang-mc \
swift build --disable-sandbox --package-path "$ROOT_DIR" -c release \
  --triple arm64-apple-macosx14.0 \
  --scratch-path "$ROOT_DIR/.build-arm64" \
  --product TewHook \
  -Xswiftc -sdk -Xswiftc "$SDK_PATH" \
  -Xswiftc -module-cache-path -Xswiftc /tmp/swift-mc

TMPDIR=/tmp SDKROOT="$SDK_PATH" CLANG_MODULE_CACHE_PATH=/tmp/clang-mc \
swift build --disable-sandbox --package-path "$ROOT_DIR" -c release \
  --triple x86_64-apple-macosx14.0 \
  --scratch-path "$ROOT_DIR/.build-x86_64" \
  --product Tew \
  -Xswiftc -sdk -Xswiftc "$SDK_PATH" \
  -Xswiftc -module-cache-path -Xswiftc /tmp/swift-mc

TMPDIR=/tmp SDKROOT="$SDK_PATH" CLANG_MODULE_CACHE_PATH=/tmp/clang-mc \
swift build --disable-sandbox --package-path "$ROOT_DIR" -c release \
  --triple x86_64-apple-macosx14.0 \
  --scratch-path "$ROOT_DIR/.build-x86_64" \
  --product TewHook \
  -Xswiftc -sdk -Xswiftc "$SDK_PATH" \
  -Xswiftc -module-cache-path -Xswiftc /tmp/swift-mc

ARM_BIN="$ROOT_DIR/.build-arm64/release/Tew"
X86_BIN="$ROOT_DIR/.build-x86_64/release/Tew"
ARM_HOOK="$ROOT_DIR/.build-arm64/release/TewHook"
X86_HOOK="$ROOT_DIR/.build-x86_64/release/TewHook"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$CONTENTS_DIR/Resources"
lipo -create "$ARM_BIN" "$X86_BIN" -output "$MACOS_DIR/Tew"
lipo -create "$ARM_HOOK" "$X86_HOOK" -output "$MACOS_DIR/TewHook"
cp -R "$ROOT_DIR/Sources/Tew/Resources/ProviderLogos" "$CONTENTS_DIR/Resources/ProviderLogos"

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Tew</string>
    <key>CFBundleIdentifier</key>
    <string>com.tew.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Tew</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSInputMonitoringUsageDescription</key>
    <string>Tew optionally listens for keyDown timing and hand side (never character text) for left/right paw animation and precise keystroke counting (aggregate counts only).</string>
    <key>SUFeedURL</key>
    <string>https://raw.githubusercontent.com/7Eshaan/Tew/main/appcast.xml</string>
    <!-- No SUPublicEDKey/Sparkle yet: releases are ad-hoc signed; the manual
         appcast check in UpdateChecker only needs SUFeedURL. Add a real
         EdDSA key here only together with Sparkle + signed appcast entries. -->
</dict>
</plist>
EOF

SIGN_IDENTITY="${DEVELOPER_ID_IDENTITY:--}"
ENTITLEMENTS="$ROOT_DIR/packaging/Tew.entitlements"

if [ "$SIGN_IDENTITY" = "-" ]; then
  codesign --force --sign - "$MACOS_DIR/TewHook"
  codesign --force --sign - "$APP_DIR"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$MACOS_DIR/TewHook"
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$APP_DIR"
fi

lipo -info "$MACOS_DIR/Tew"
lipo -info "$MACOS_DIR/TewHook"
echo "Built universal signed app: $APP_DIR (identity: $SIGN_IDENTITY)"
