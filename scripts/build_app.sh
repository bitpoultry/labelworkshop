#!/bin/bash
# Builds a release binary and wraps it in a double-clickable macOS app bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Label Workshop"
BUNDLE="build/${APP_NAME}.app"

# Every Norwegian interface string must have an English translation.
if command -v python3 >/dev/null 2>&1; then
  python3 scripts/check_localization.py
else
  echo "warning: python3 not found, skipping the localization check"
fi

swift build -c release
BIN="$(swift build -c release --show-bin-path)/LabelWorkshop"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BIN" "$BUNDLE/Contents/MacOS/LabelWorkshop"

# String tables (Norwegian source strings, English translations)
cp -R Resources/*.lproj "$BUNDLE/Contents/Resources/"

# App icon
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
"$BIN" --app-icon build/icon-1024.png
for size in 16 32 128 256 512; do
  sips -z $size $size build/icon-1024.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) build/icon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET" build/icon-1024.png

cat > "$BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
  <key>CFBundleIdentifier</key><string>local.labelworkshop.m110</string>
  <key>CFBundleExecutable</key><string>LabelWorkshop</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleDevelopmentRegion</key><string>nb</string>
  <key>CFBundleLocalizations</key><array><string>nb</string><string>en</string></array>
  <key>CFBundleShortVersionString</key><string>1.3</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSBluetoothAlwaysUsageDescription</key>
  <string>Label Workshop bruker Bluetooth for å finne og skrive ut på Phomemo M110.</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Label document</string>
      <key>CFBundleTypeExtensions</key><array><string>label</string></array>
      <key>CFBundleTypeRole</key><string>Editor</string>
    </dict>
  </array>
</dict>
</plist>
PLIST

codesign --force --sign - "$BUNDLE" >/dev/null 2>&1 || echo "warning: ad-hoc signing failed"
echo "Built $BUNDLE"
