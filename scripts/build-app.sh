#!/usr/bin/env bash
# Builds Dockyard.app into ./build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
APP="build/Dockyard.app"

swift build -c "$CONFIG"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/$CONFIG/Dockyard" "$APP/Contents/MacOS/Dockyard"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"

# Sign with a local Apple Development identity if there is one, so macOS keeps
# permissions (Automation, Reminders, Keychain) across rebuilds. Fall back to ad-hoc.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development|Developer ID Application/ {print $2; exit}')}"
codesign --force --deep --sign "${IDENTITY:--}" "$APP"
echo "Signed with: ${IDENTITY:-ad-hoc}"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Dockyard 2>/dev/null || true
  rm -rf /Applications/Dockyard.app
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/Dockyard.app"
fi

echo "Built $APP"
