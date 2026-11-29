#!/bin/zsh
# Builds "dist/HA Energy Bar.app": release, universal (Apple Silicon + Intel), ad-hoc signed.
#
#   ./build_app.sh                    build the .app
#   ./build_app.sh install            build, copy to /Applications and launch
#   ./build_app.sh package [version]  build and pack dist/HA-Energy-Bar-<version>.{dmg,zip}
#
# Version: the argument, else the latest git tag (v1.2.0 → 1.2.0), else 0.0.0.
set -euo pipefail
cd "$(dirname "$0")"

MODE="${1:-build}"
VERSION="${2:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.0.0}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

NAME="HA Energy Bar"
APP="dist/$NAME.app"

ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}" 2>&1 | grep -v "x86_64 architecture is deprecated" || true
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)/HomeEnergyBar"
[[ -x "$BIN" ]] || { echo "Build failed: $BIN not found" >&2; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp -R Resources/Fonts Resources/Icons "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>app.homeenergy.menubar</string>
  <key>CFBundleExecutable</key><string>HomeEnergyBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>ATSApplicationFontsPath</key><string>Fonts</string>
  <key>NSAppTransportSecurity</key>
  <dict><key>NSAllowsArbitraryLoads</key><true/><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSLocalNetworkUsageDescription</key><string>Connects to your Home Assistant on the local network.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Built $APP ($VERSION, build $BUILD_NUMBER, $(lipo -archs "$APP/Contents/MacOS/HomeEnergyBar"))"

case "$MODE" in
  install)
    pkill -x HomeEnergyBar 2>/dev/null || true
    rm -rf "/Applications/$NAME.app" /Applications/HomeEnergyBar.app  # also the pre-rename bundle
    cp -R "$APP" /Applications/
    open "/Applications/$NAME.app"
    echo "Installed to /Applications"
    ;;
  package)
    BASE="dist/HA-Energy-Bar-$VERSION"
    rm -f "$BASE.zip" "$BASE.dmg"
    ditto -c -k --keepParent "$APP" "$BASE.zip"
    # DMG with a drag-to-Applications layout.
    STAGE="$(mktemp -d)"
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$BASE.dmg"
    rm -rf "$STAGE"
    (cd dist && shasum -a 256 "${BASE:t}.zip" "${BASE:t}.dmg" > "${BASE:t}.sha256")
    echo "Packaged:"; ls -lh "$BASE".*
    ;;
  build) ;;
  *) echo "Unknown mode: $MODE (build | install | package [version])" >&2; exit 1 ;;
esac
