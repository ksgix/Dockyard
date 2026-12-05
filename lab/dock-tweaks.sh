#!/bin/bash
# Experiments with Apple's real Dock. Meant for the lab VM, but each step only
# changes Dock preferences and can be undone with:  dock-tweaks.sh restore
#
#   dock-tweaks.sh backup        save the original Dock prefs (done automatically)
#   dock-tweaks.sh spacers       add a small spacer after the 2nd app and a wide one before the 5th
#   dock-tweaks.sh slot <index|end> [n]  n wide spacers in a row: room for a Dock Overlay widget
#   dock-tweaks.sh widgets [n]   original Dock + "| widget block of n spacers |" after the apps (default 19)
#   dock-tweaks.sh remove <App> …  unpin apps by name
#   dock-tweaks.sh nomag         turn magnification off (the overlay can't follow it smoothly)
#   dock-tweaks.sh hidden        hidden-app icons go translucent, no recents, no launch bounce
#   dock-tweaks.sh fast          instant auto-hide with no delay
#   dock-tweaks.sh look <size>   icon size in px (16–128) with magnification
#   dock-tweaks.sh side <left|bottom|right>
#   dock-tweaks.sh running-only  show only running apps (like a task switcher)
#   dock-tweaks.sh suck          "suck" minimize animation, minimize into the app icon
#   dock-tweaks.sh add <path.app>
#   dock-tweaks.sh list          print what's pinned
#   dock-tweaks.sh restore       put everything back exactly as it was
set -euo pipefail

BACKUP="$HOME/Library/Application Support/DockLab/com.apple.dock.original.plist"
D=com.apple.dock

backup() {
  mkdir -p "$(dirname "$BACKUP")"
  if [[ ! -f "$BACKUP" ]]; then
    defaults export $D "$BACKUP"
    echo "Saved original Dock prefs to $BACKUP"
  fi
}

apply() { [[ -n "${NO_APPLY:-}" ]] || killall Dock; echo "Done: $1"; }   # NO_APPLY=1: batch changes, restart once

tile() { # path → a persistent-apps tile dictionary
  printf '<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>%s</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>' "$1"
}

backup
case "${1:-}" in
  backup) ;;
  spacers)
    # Insert spacer tiles between real apps (PlistBuddy ships with macOS; no Python needed).
    tmp="$(mktemp -t dock).plist"
    defaults export $D "$tmp"
    pb() { /usr/libexec/PlistBuddy -c "$1" "$tmp" >/dev/null; }
    insert_spacer() { # index type
      pb "Add :persistent-apps:$1 dict"
      pb "Add :persistent-apps:$1:tile-type string $2"
      pb "Add :persistent-apps:$1:tile-data dict"
    }
    insert_spacer 2 small-spacer-tile
    insert_spacer 6 spacer-tile
    defaults import $D "$tmp"
    rm -f "$tmp"
    apply "spacers added" ;;
  slot)
    # Reserve room for a wide widget: <count> full spacers in a row at <index> (or "end").
    # Dock Overlay draws one widget over each run of 2+ spacers.
    tmp="$(mktemp -t dock).plist"
    defaults export $D "$tmp"
    idx="${2:-2}" n="${3:-3}"
    if [[ "$idx" == end ]]; then
      idx=$(/usr/libexec/PlistBuddy -c "Print :persistent-apps" "$tmp" | grep -c '^    Dict {')
    fi
    for _ in $(seq 1 "$n"); do
      /usr/libexec/PlistBuddy -c "Add :persistent-apps:$idx dict" \
        -c "Add :persistent-apps:$idx:tile-type string spacer-tile" \
        -c "Add :persistent-apps:$idx:tile-data dict" "$tmp" >/dev/null
    done
    defaults import $D "$tmp"
    rm -f "$tmp"
    apply "$n-wide widget slot at position $idx" ;;
  widgets)
    # Dock Overlay's layout: the original Dock, then after the last app a small spacer (drawn
    # as a separator line) and one block of <n> spacers for the widgets to fill. The default 19
    # fits six widgets 3 icons wide plus a 1-icon folder, then another small spacer to close it.
    n="${2:-19}"
    defaults import $D "$BACKUP"
    tmp="$(mktemp -t dock).plist"
    defaults export $D "$tmp"
    end=$(/usr/libexec/PlistBuddy -c "Print :persistent-apps" "$tmp" | grep -c '^    Dict {')
    /usr/libexec/PlistBuddy -c "Add :persistent-apps:$end dict" -c "Add :persistent-apps:$end:tile-type string small-spacer-tile" \
      -c "Add :persistent-apps:$end:tile-data dict" "$tmp" >/dev/null
    defaults import $D "$tmp"
    rm -f "$tmp"
    NO_APPLY=1 bash "$0" slot end "$n" >/dev/null
    # Closing separator: running apps that aren't pinned appear right after the last pinned item.
    tmp="$(mktemp -t dock).plist"
    defaults export $D "$tmp"
    end=$(/usr/libexec/PlistBuddy -c "Print :persistent-apps" "$tmp" | grep -c '^    Dict {')
    /usr/libexec/PlistBuddy -c "Add :persistent-apps:$end dict" -c "Add :persistent-apps:$end:tile-type string small-spacer-tile" \
      -c "Add :persistent-apps:$end:tile-data dict" "$tmp" >/dev/null
    defaults import $D "$tmp"
    rm -f "$tmp"
    defaults write $D magnification -bool false
    apply "widget block of $n icons after the apps, between separators" ;;
  remove)
    # Unpin apps by name, e.g.: remove FaceTime Maps "App Store"
    shift
    tmp="$(mktemp -t dock).plist"
    defaults export $D "$tmp"
    count=$(/usr/libexec/PlistBuddy -c "Print :persistent-apps" "$tmp" | grep -c '^    Dict {')
    for (( i = count - 1; i >= 0; i-- )); do
      url=$(/usr/libexec/PlistBuddy -c "Print :persistent-apps:$i:tile-data:file-data:_CFURLString" "$tmp" 2>/dev/null || true)
      for name in "$@"; do
        if [[ "$url" == *"/${name// /%20}.app/"* ]]; then
          /usr/libexec/PlistBuddy -c "Delete :persistent-apps:$i" "$tmp"
          break
        fi
      done
    done
    defaults import $D "$tmp"
    rm -f "$tmp"
    apply "unpinned $*" ;;
  nomag)
    defaults write $D magnification -bool false
    apply "magnification off" ;;
  hidden)
    defaults write $D showhidden -bool true
    defaults write $D show-recents -bool false
    defaults write $D launchanim -bool false
    apply "translucent hidden apps, no recents, no bounce" ;;
  fast)
    defaults write $D autohide -bool true
    defaults write $D autohide-delay -float 0
    defaults write $D autohide-time-modifier -float 0.25
    apply "fast auto-hide" ;;
  look)
    size="${2:-48}"
    defaults write $D tilesize -int "$size"
    defaults write $D magnification -bool true
    defaults write $D largesize -int $(( size * 2 > 128 ? 128 : size * 2 ))
    apply "icon size $size with magnification" ;;
  side)
    defaults write $D orientation -string "${2:-left}"
    apply "dock on the ${2:-left}" ;;
  running-only)
    defaults write $D static-only -bool true
    apply "running apps only" ;;
  suck)
    defaults write $D mineffect -string suck
    defaults write $D minimize-to-application -bool true
    apply "suck animation, minimize into app" ;;
  add)
    [[ -d "${2:-}" ]] || { echo "Usage: $0 add /Applications/Some.app" >&2; exit 1; }
    defaults write $D persistent-apps -array-add "$(tile "$2")"
    apply "pinned $2" ;;
  list)
    defaults read $D persistent-apps | grep -E '"_CFURLString"|tile-type' | sed 's/^ *//' ;;
  restore)
    defaults import $D "$BACKUP"
    apply "restored original Dock" ;;
  *)
    sed -n '2,19p' "$0"; exit 1 ;;
esac
