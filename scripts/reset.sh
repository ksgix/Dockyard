#!/usr/bin/env bash
# Undo whatever Widgets Window did to this Mac.
#
#   ./scripts/reset.sh                 Wipe the SANDBOX: quit it, delete its data
#                                      folder, and reset its macOS permissions.
#   ./scripts/reset.sh --restore-dock  Put the macOS Dock back the way it was
#                                      (from Widgets Window's backup if there is one).
#   ./scripts/reset.sh --everything    Full uninstall of the normal Widgets Window too:
#                                      restores the Dock, deletes settings, Keychain
#                                      tokens, permissions, the login item and the app
#                                      in /Applications. Asks before doing anything.
set -uo pipefail

SUPPORT="$HOME/Library/Application Support"
SANDBOX_DIR="$SUPPORT/Dockyard-Sandbox"
MAIN_DIR="$SUPPORT/Dockyard"
SANDBOX_ID="app.dockyard.Dockyard.sandbox"
MAIN_ID="app.dockyard.Dockyard"

say() { printf '• %s\n' "$*"; }

# Only undoes the two settings Widgets Window changes (autohide-delay and autohide), so
# anything else you changed in the Dock since then (pinned apps etc.) is kept.
# The full backup stays in place in case you want it:
#   defaults import com.apple.dock "$HOME/Library/Application Support/Dockyard/com.apple.dock.backup.plist"
restore_dock() {
  local backup="$MAIN_DIR/com.apple.dock.backup.plist"
  if ! defaults read com.apple.dock autohide-delay >/dev/null 2>&1; then
    say "The Dock's auto-hide delay isn't set. Nothing to restore."
    return
  fi
  defaults delete com.apple.dock autohide-delay
  say "Removed the Dock auto-hide delay"
  if [[ -f "$backup" ]]; then
    local was
    was=$(/usr/libexec/PlistBuddy -c "Print :autohide" "$backup" 2>/dev/null || echo false)
    defaults write com.apple.dock autohide -bool "$was"
    say "Set Dock auto-hide back to: $was (from the backup)"
  fi
  killall Dock
}

wipe_sandbox() {
  pkill -f "Widgets Window Sandbox.app/Contents/MacOS/WidgetsWindow" 2>/dev/null && say "Quit Widgets Window Sandbox"
  if [[ -d "$SANDBOX_DIR" ]]; then
    rm -rf "$SANDBOX_DIR"
    say "Deleted $SANDBOX_DIR"
  fi
  defaults delete "$SANDBOX_ID" >/dev/null 2>&1 && say "Deleted sandbox preferences"
  tccutil reset All "$SANDBOX_ID" >/dev/null 2>&1 && say "Reset sandbox permissions (Reminders, Automation…)"
  say "Sandbox is clean."
}

wipe_everything() {
  echo "This removes ALL Widgets Window data from this Mac:"
  echo "  - restores your macOS Dock settings"
  echo "  - deletes $MAIN_DIR and $SANDBOX_DIR"
  echo "  - deletes Widgets Window's tokens from your login Keychain (GitHub, TickTick, Polar and the others you connected)"
  echo "  - resets its permissions and removes /Applications/Widgets Window.app"
  read -r -p "Continue? [y/N] " answer
  [[ "$answer" =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }

  pkill -f "/Widgets Window.app/Contents/MacOS/WidgetsWindow" 2>/dev/null && say "Quit Widgets Window"
  restore_dock
  wipe_sandbox
  # Every account the app saved has the same service name.
  local tokens=0
  while security delete-generic-password -s Dockyard >/dev/null 2>&1; do tokens=$((tokens + 1)); done
  say "Removed $tokens Keychain items"
  rm -rf "$MAIN_DIR" && say "Deleted $MAIN_DIR"
  defaults delete "$MAIN_ID" >/dev/null 2>&1 && say "Deleted preferences"
  tccutil reset All "$MAIN_ID" >/dev/null 2>&1 && say "Reset permissions"
  if [[ -d "/Applications/Widgets Window.app" ]]; then
    rm -rf "/Applications/Widgets Window.app" && say "Removed /Applications/Widgets Window.app"
  fi
  say "Done. If you had turned on 'Open at login', also remove Widgets Window under System Settings → General → Login Items."
}

case "${1:-}" in
  "") wipe_sandbox ;;
  --restore-dock) restore_dock ;;
  --everything) wipe_everything ;;
  *) echo "Usage: $0 [--restore-dock | --everything]" >&2; exit 1 ;;
esac
