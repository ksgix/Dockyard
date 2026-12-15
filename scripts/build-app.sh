#!/usr/bin/env bash
# Builds the app into ./build.
#   ./scripts/build-app.sh             -> build/Widgets Window.app
#   ./scripts/build-app.sh --sandbox   -> build/Widgets Window Sandbox.app (isolated, see README)
#   ./scripts/build-app.sh --install   -> also copies Widgets Window.app to /Applications
#   ./scripts/build-app.sh --release   -> build/release/Widgets-Window-<version>.zip, to share: for
#                                         Apple silicon and Intel, without your identity in it
set -euo pipefail
cd "$(dirname "$0")/.."

SANDBOX=0
INSTALL=0
RELEASE=0
for arg in "$@"; do
  case "$arg" in
    --sandbox) SANDBOX=1 ;;
    --install) INSTALL=1 ;;
    --release) RELEASE=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

if [[ $RELEASE == 1 && $((SANDBOX + INSTALL)) != 0 ]]; then
  echo "--release goes on its own." >&2; exit 1
fi

CONFIG="${CONFIG:-release}"
if [[ $SANDBOX == 1 ]]; then
  NAME="Widgets Window Sandbox"
  BUNDLE_ID="app.dockyard.Dockyard.sandbox"
else
  NAME="Widgets Window"
  # The app was called Dockyard before. Its ID stays, as settings, tokens and permissions hang on it.
  BUNDLE_ID="app.dockyard.Dockyard"
fi
APP="build/$NAME.app"
BUILD=(-c "$CONFIG")
if [[ $RELEASE == 1 ]]; then
  APP="build/release/$NAME.app"
  BUILD=(-c release --arch arm64 --arch x86_64)
fi

swift build "${BUILD[@]}" --product WidgetsWindow
BIN="$(swift build "${BUILD[@]}" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/WidgetsWindow" "$APP/Contents/MacOS/WidgetsWindow"
# The debug notes have this Mac's folder paths in them.
if [[ $RELEASE == 1 ]]; then strip -S -x "$APP/Contents/MacOS/WidgetsWindow" 2>/dev/null; fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -f Resources/AppIcon.icns ]]; then cp Resources/AppIcon.icns "$APP/Contents/Resources/"; fi
# The Claude Code add-on, for the Claude widget's "Add it" button. Without its tests.
ADDON="$APP/Contents/Resources/dockyard-usage"
mkdir -p "$ADDON/.claude-plugin" "$ADDON/hooks"
cp claude-code/dockyard-usage/.claude-plugin/plugin.json "$ADDON/.claude-plugin/"
cp claude-code/dockyard-usage/hooks/hooks.json claude-code/dockyard-usage/hooks/register.ts "$ADDON/hooks/"

PLIST="$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $NAME" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $NAME" "$PLIST"
if [[ $SANDBOX == 1 ]]; then
  /usr/libexec/PlistBuddy -c "Add :WidgetsWindowSandbox bool true" "$PLIST"
fi

# Sign with a local Apple Development identity if there is one, so macOS keeps
# permissions (Automation, Reminders, Keychain) across rebuilds. Fall back to ad-hoc.
# A release is always ad-hoc: an Apple Development signature has its owner's email in it.
if [[ $RELEASE == 1 ]]; then SIGN_IDENTITY="-"; fi
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development|Developer ID Application/ {print $2; exit}')}"
codesign --force --deep --sign "${IDENTITY:--}" "$APP"
echo "Signed with: ${IDENTITY:-ad-hoc}"

if [[ $RELEASE == 1 ]]; then
  VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")"
  ZIP="build/release/Widgets-Window-$VERSION.zip"
  rm -f "$ZIP"
  ditto -c -k --norsrc --noextattr --noqtn --keepParent "$APP" "$ZIP"
  echo "Packed $ZIP"
  shasum -a 256 "$ZIP"
fi

if [[ $INSTALL == 1 ]]; then
  if [[ $SANDBOX == 1 ]]; then
    echo "The sandbox build isn't installed; run it from build/." >&2
  else
    # Quit the installed copy (by process name: a -f pattern can match the calling shell).
    # It was called Dockyard before; the new name replaces that copy.
    OLD="/Applications/Dockyard.app"
    if [[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$OLD/Contents/Info.plist" 2>/dev/null)" != "$BUNDLE_ID" ]]; then OLD=""; fi
    for name in WidgetsWindow ${OLD:+Dockyard}; do
      pkill -x "$name" 2>/dev/null || true
      for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x "$name" >/dev/null || break; sleep 0.3; done
    done
    if [[ -n "$OLD" ]]; then rm -rf "$OLD"; fi
    rm -rf "/Applications/$NAME.app"
    cp -R "$APP" /Applications/
    echo "Installed to /Applications/Widgets Window.app"
  fi
fi

echo "Built $APP"
