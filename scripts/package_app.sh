#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

APP_DIR="dist/TFTHelper.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_DIR/TFTHelperApp" "$APP_DIR/Contents/MacOS/TFTHelperApp"

shopt -s nullglob
for bundle in $BIN_DIR/*.bundle; do
  cp -R "$bundle" "$APP_DIR/Contents/Resources/"
  cp -R "$bundle" "$APP_DIR/"
done
shopt -u nullglob

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>com.shir0o.tft-helper</string>
  <key>CFBundleName</key>
  <string>TFTHelper</string>
  <key>CFBundleDisplayName</key>
  <string>TFT Helper</string>
  <key>CFBundleExecutable</key>
  <string>TFTHelperApp</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSScreenCaptureUsageDescription</key>
  <string>TFT Helper captures only the Teamfight Tactics game window for lightweight post-game recording.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" dist/TFTHelper.app.zip
