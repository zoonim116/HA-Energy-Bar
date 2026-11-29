#!/bin/zsh
# Builds "dist/HA Energy Bar.app" (release, ad-hoc signed).
# ./build_app.sh            — build
# ./build_app.sh install    — build and copy to /Applications, then launch
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP="dist/HA Energy Bar.app"
NAME="HA Energy Bar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/HomeEnergyBar "$APP/Contents/MacOS/"
cp -R Resources/Fonts Resources/Icons "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>HA Energy Bar</string>
  <key>CFBundleDisplayName</key><string>HA Energy Bar</string>
  <key>CFBundleIdentifier</key><string>app.homeenergy.menubar</string>
  <key>CFBundleExecutable</key><string>HomeEnergyBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>ATSApplicationFontsPath</key><string>Fonts</string>
  <key>NSAppTransportSecurity</key>
  <dict><key>NSAllowsArbitraryLoads</key><true/><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSLocalNetworkUsageDescription</key><string>Connects to your Home Assistant on the local network.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x HomeEnergyBar 2>/dev/null || true
  rm -rf "/Applications/$NAME" /Applications/HomeEnergyBar.app  # also the pre-rename bundle
  cp -R "$APP" /Applications/
  open "/Applications/$NAME"
  echo "Installed to /Applications"
fi
