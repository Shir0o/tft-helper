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
done
shopt -u nullglob

cp assets/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh-Hant</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.utilities</string>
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
  <string>1.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSScreenCaptureUsageDescription</key>
  <string>TFT Helper 只會錄製聯盟戰棋的遊戲視窗，影片僅儲存在這台 Mac 上。</string>
</dict>
</plist>
PLIST

if [ ! -s "$APP_DIR/Contents/Resources/AppIcon.icns" ]; then
  echo "error: AppIcon.icns is missing from the app" >&2
  exit 1
fi
if [ -z "$(find "$APP_DIR/Contents/Resources" -path '*.bundle/*' -name set19.json)" ]; then
  echo "error: the Core resource bundle with set19.json is missing from the app" >&2
  exit 1
fi

codesign --force --deep --sign - "$APP_DIR"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" dist/TFTHelper.app.zip
