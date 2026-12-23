#!/bin/bash
# Build dist/YanKey.app and dist/YanKey-<version>.zip, print sha256 for the cask.
# Usage: Scripts/build-app.sh [version]
set -euo pipefail

VERSION="${1:-0.1.0}"
cd "$(dirname "$0")/.."

# Command Line Tools without Xcode lack the SwiftUI macro plugin in the newest SDK; use 26.x if present.
if [ -z "${SDKROOT:-}" ] && [ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk ] && ! xcode-select -p | grep -q Xcode.app; then
  export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
fi

ARCHS="--arch arm64 --arch x86_64"
swift build -c release $ARCHS
BIN="$(swift build -c release $ARCHS --show-bin-path)/YanKey"

APP=dist/YanKey.app
rm -rf dist && mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/YanKey"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.yankey.app</string>
  <key>CFBundleName</key><string>YanKey</string>
  <key>CFBundleExecutable</key><string>YanKey</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

# Ad-hoc sign. For smooth Gatekeeper behaviour replace "-" with a Developer ID identity and notarize.
codesign --force --sign "${CODESIGN_IDENTITY:--}" "$APP"

ZIP="dist/YanKey-$VERSION.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "built $ZIP"
shasum -a 256 "$ZIP"
