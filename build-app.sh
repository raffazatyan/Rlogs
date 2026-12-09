#!/bin/bash
# Builds Rlogs.app and installs it into ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(cat VERSION)
BUILD=$(date +%Y%m%d%H%M)
swift build -c release
APP="build.noindex/Rlogs.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Rlogs "$APP/Contents/MacOS/Rlogs"
cp design/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Rlogs</string>
  <key>CFBundleDisplayName</key><string>Rlogs</string>
  <key>CFBundleIdentifier</key><string>local.rlogs</string>
  <key>CFBundleExecutable</key><string>Rlogs</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSLocalNetworkUsageDescription</key><string>Rlogs finds Flutter apps on simulators and devices to show their network requests.</string>
  <key>NSBonjourServices</key><array><string>_dartVmService._tcp</string></array>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
[ "${NO_INSTALL:-0}" = 1 ] && exit 0
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Rlogs.app"
cp -R "$APP" "$HOME/Applications/"
echo "Installed: ~/Applications/Rlogs.app"
