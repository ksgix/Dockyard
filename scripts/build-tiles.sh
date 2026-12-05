#!/usr/bin/env bash
# Builds one small .app per live Dock tile into build/tiles/.
#   ./scripts/build-tiles.sh            -> build/tiles/Clock Tile.app, CPU Tile.app, Dock Overlay.app
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product DockTile
swift build -c release --product DockOverlay
OUT="build/tiles"
mkdir -p "$OUT"
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development|Developer ID Application/ {print $2; exit}')}"

make_tile() { # kind  display-name
  local kind="$1" name="$2" app="$OUT/$2.app" exe="${3:-DockTile}" extra="${4:-}"
  rm -rf "$app"
  mkdir -p "$app/Contents/MacOS"
  cp ".build/release/$exe" "$app/Contents/MacOS/$exe"
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>$exe</string>
  <key>CFBundleIdentifier</key><string>app.dockyard.tile.$kind</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>DockTileKind</key><string>$kind</string>
$extra
</dict></plist>
PLIST
  codesign --force --sign "${IDENTITY:--}" "$app" >/dev/null
  echo "Built $app"
}

make_tile clock "Clock Tile"
make_tile cpu "CPU Tile"
# Not a tile: an accessory app (no Dock icon) that floats wide widgets over spacer slots.
make_tile overlay "Dock Overlay" DockOverlay "  <key>LSUIElement</key><true/>
  <key>NSRemindersFullAccessUsageDescription</key><string>Shows reminders due today in the Dock.</string>
  <key>NSAppleEventsUsageDescription</key><string>Shows what Spotify or Music is playing.</string>"
