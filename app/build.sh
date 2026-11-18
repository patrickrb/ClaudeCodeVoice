#!/bin/sh
# Build and install Voice Controls.app into ~/Applications.
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/Voice Controls.app"
swiftc -swift-version 5 -O -target arm64-apple-macos14 -o VoiceControls main.swift \
  -framework AppKit -framework SwiftUI -framework Carbon
pkill -x VoiceControls 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mv VoiceControls "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.voicecontrols</string>
  <key>CFBundleName</key><string>Voice Controls</string>
  <key>CFBundleDisplayName</key><string>Voice Controls</string>
  <key>CFBundleExecutable</key><string>VoiceControls</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "built $APP"
