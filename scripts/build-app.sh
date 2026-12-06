#!/usr/bin/env bash
# Builds the app into ./build.
#   ./scripts/build-app.sh             -> build/Dockyard.app
#   ./scripts/build-app.sh --sandbox   -> build/Dockyard Sandbox.app (isolated, see README)
#   ./scripts/build-app.sh --install   -> also copies Dockyard.app to /Applications
set -euo pipefail
cd "$(dirname "$0")/.."

SANDBOX=0
INSTALL=0
for arg in "$@"; do
  case "$arg" in
    --sandbox) SANDBOX=1 ;;
    --install) INSTALL=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

CONFIG="${CONFIG:-release}"
if [[ $SANDBOX == 1 ]]; then
  NAME="Dockyard Sandbox"
  BUNDLE_ID="app.dockyard.Dockyard.sandbox"
else
  NAME="Dockyard"
  BUNDLE_ID="app.dockyard.Dockyard"
fi
APP="build/$NAME.app"

swift build -c "$CONFIG"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/$CONFIG/Dockyard" "$APP/Contents/MacOS/Dockyard"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -f Resources/AppIcon.icns ]]; then cp Resources/AppIcon.icns "$APP/Contents/Resources/"; fi

PLIST="$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $NAME" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $NAME" "$PLIST"
if [[ $SANDBOX == 1 ]]; then
  /usr/libexec/PlistBuddy -c "Add :DockyardSandbox bool true" "$PLIST"
fi

# Sign with a local Apple Development identity if there is one, so macOS keeps
# permissions (Automation, Reminders, Keychain) across rebuilds. Fall back to ad-hoc.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development|Developer ID Application/ {print $2; exit}')}"
codesign --force --deep --sign "${IDENTITY:--}" "$APP"
echo "Signed with: ${IDENTITY:-ad-hoc}"

if [[ $INSTALL == 1 ]]; then
  if [[ $SANDBOX == 1 ]]; then
    echo "The sandbox build isn't installed; run it from build/." >&2
  else
    # Quit the installed copy (by process name: a -f pattern can match the calling shell).
    pkill -x Dockyard 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Dockyard >/dev/null || break; sleep 0.3; done
    rm -rf /Applications/Dockyard.app
    cp -R "$APP" /Applications/
    echo "Installed to /Applications/Dockyard.app"
  fi
fi

echo "Built $APP"
