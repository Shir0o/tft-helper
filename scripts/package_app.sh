#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION_NAME="${VERSION_NAME:-1.0.0}"
VERSION_CODE="${VERSION_CODE:-1}"
SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}"
SKIP_ADHOC_SIGN="${SKIP_ADHOC_SIGN:-0}"
SKIP_ZIP="${SKIP_ZIP:-0}"

swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

APP_DIR="dist/TFTHelper.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$APP_DIR/Contents/Frameworks"

cp "$BIN_DIR/TFTHelperApp" "$APP_DIR/Contents/MacOS/TFTHelperApp"

shopt -s nullglob
for bundle in $BIN_DIR/*.bundle; do
  cp -R "$bundle" "$APP_DIR/Contents/Resources/"
done
shopt -u nullglob

cp assets/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"

SPARKLE_FRAMEWORK=""
if [ -d "$BIN_DIR/Sparkle.framework" ]; then
  SPARKLE_FRAMEWORK="$BIN_DIR/Sparkle.framework"
elif [ -d ".build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" ]; then
  SPARKLE_FRAMEWORK=".build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
fi
if [ -z "$SPARKLE_FRAMEWORK" ]; then
  echo "::error::Sparkle.framework not found in $BIN_DIR or .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64. Run 'swift build -c release --arch arm64' to fetch package artifacts." >&2
  exit 1
fi
cp -R "$SPARKLE_FRAMEWORK" "$APP_DIR/Contents/Frameworks/Sparkle.framework"

# Sparkle's XPC services are only used by sandboxed apps; TFT Helper is not
# sandboxed, so strip them out before signing.
rm -rf "$APP_DIR/Contents/Frameworks/Sparkle.framework/Versions/Current/XPCServices" \
  "$APP_DIR/Contents/Frameworks/Sparkle.framework/XPCServices"

if ! otool -l "$APP_DIR/Contents/MacOS/TFTHelperApp" | grep -q "@executable_path/../Frameworks"; then
  install_name_tool -add_rpath @executable_path/../Frameworks "$APP_DIR/Contents/MacOS/TFTHelperApp"
fi

SPARKLE_KEY_ENTRY=""
if [ -n "$SPARKLE_PUBLIC_ED_KEY" ]; then
  SPARKLE_KEY_ENTRY="  <key>SUPublicEDKey</key>
  <string>${SPARKLE_PUBLIC_ED_KEY}</string>"
fi

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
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
  <string>${VERSION_NAME}</string>
  <key>CFBundleVersion</key>
  <string>${VERSION_CODE}</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSScreenCaptureUsageDescription</key>
  <string>TFT Helper 只會錄製聯盟戰棋的遊戲視窗，影片僅儲存在這台 Mac 上。</string>
  <key>SUFeedURL</key>
  <string>https://github.com/Shir0o/tft-helper/releases/latest/download/appcast.xml</string>
  <key>SUEnableAutomaticChecks</key>
  <true/>
${SPARKLE_KEY_ENTRY}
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

if [ "$SKIP_ADHOC_SIGN" != "1" ]; then
  # No hardened runtime here: with it, macOS refuses to load a framework whose
  # signature has no team, and ad-hoc signatures never have one.
  SPARKLE="$APP_DIR/Contents/Frameworks/Sparkle.framework"
  if [ -f "$SPARKLE/Versions/B/Autoupdate" ]; then
    codesign --force --sign - "$SPARKLE/Versions/B/Autoupdate"
  fi
  if [ -d "$SPARKLE/Versions/B/Updater.app" ]; then
    codesign --force --sign - "$SPARKLE/Versions/B/Updater.app"
  fi
  codesign --force --sign - "$SPARKLE"
  codesign --force --sign - "$APP_DIR"
  codesign --verify --deep --strict --verbose=2 "$APP_DIR"
fi

if [ "$SKIP_ZIP" != "1" ]; then
  ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" dist/TFTHelper.app.zip
fi
