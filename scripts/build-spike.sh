#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/TewSpike.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"

# CommandLineTools 27.2 SDK references SwiftUIMacros which ships with Xcode.app;
# MacOSX26.5.sdk works standalone with CommandLineTools.
SDK_PATH="${SDKROOT:-$(xcrun --show-sdk-path)}"
if [ ! -e "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ] && [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]; then
  SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi

echo "Building TewSpike (release) with SDK: $SDK_PATH..."
TMPDIR=/tmp \
SDKROOT="$SDK_PATH" \
CLANG_MODULE_CACHE_PATH=/tmp/clang-mc \
swift build \
  --disable-sandbox \
  --package-path "$ROOT_DIR" \
  -c release \
  --scratch-path "$ROOT_DIR/.build" \
  -Xswiftc -sdk -Xswiftc "$SDK_PATH" \
  -Xswiftc -module-cache-path -Xswiftc /tmp/swift-mc

BIN_PATH="$ROOT_DIR/.build/release/TewSpike"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"
cp "$BIN_PATH" "$MACOS_DIR/TewSpike"

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>TewSpike</string>
    <key>CFBundleIdentifier</key>
    <string>com.tew.spike</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>TewSpike</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

codesign --force --sign - "$APP_DIR"
echo "Built and signed: $APP_DIR"
