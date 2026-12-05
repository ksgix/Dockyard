# Dockyard

A native macOS dock replacement with live widgets, built in Swift and SwiftUI.

Pinned and running apps sit on the left and widgets on the right. Click any widget for a detailed popover.

## Widgets

| Widget | What it shows | Setup |
|---|---|---|
| Spotify | Current track, artwork, play/pause/skip, progress | None (macOS asks once to allow control) |
| Weather | Current conditions + 6-day forecast (Open-Meteo) | Settings → Weather → pick a city |
| Claude Usage | Tokens in the current 5-hour block, today, last 7 days, by model. Read from Claude Code's local logs in `~/.claude/projects` | Optional block budget in Settings → General |
| GitHub | Review requests, your open PRs, assigned issues, notifications, contribution graph | Settings → Accounts: paste a token or "Use GitHub CLI Login" |
| TickTick | Today/overdue tasks; complete or add tasks | Settings → Accounts: register an app at developer.ticktick.com with redirect `http://localhost:8723/callback`, then Connect |
| Reminders | Incomplete reminders; complete or add | Grant access when asked |
| Servers | HTTP status + latency, or `tcp://host:port` reachability, checked every minute | Settings → Servers |
| System | CPU, memory, disk, battery | None |
| Clock & Calendar | Time, date, month view | None |
| Focus Timer | Pomodoro with notifications | Off by default |
| Quick Note | Scratchpad | Off by default |
| Clipboard History | Last 30 copied texts, kept in memory only; skips password-manager items | Off by default |
| Downloads | Recent downloads; click to open, drag out | None |
| Trash | Click to open, drop files to trash, right-click to empty | None |

Turn widgets on or off and reorder them in Settings → Widgets.

## Build & run

```bash
./scripts/build-app.sh            # builds build/Dockyard.app
open build/Dockyard.app
./scripts/build-app.sh --install  # copies to /Applications (needed for "Open at login")
```

The script signs with your Apple Development identity if you have one, so macOS remembers permissions across rebuilds.

For quick iteration: `swift build && .build/debug/Dockyard`.
`Dockyard --snapshot out.png` renders the dock to a PNG after 4 seconds.

## Sandbox mode (try it without risk)

```bash
./scripts/build-app.sh --sandbox
open "build/Dockyard Sandbox.app"
```

The sandbox build is a separate app (`app.dockyard.Dockyard.sandbox`) with an orange SANDBOX label on the dock.

| | Normal | Sandbox |
|---|---|---|
| Settings | `~/Library/Application Support/Dockyard` | `~/Library/Application Support/Dockyard-Sandbox` |
| Tokens | login Keychain | a 0600 file in the sandbox folder |
| Hide the macOS Dock | available | disabled |
| Open at login | available | disabled |
| Empty Trash / move to Trash | available | disabled |
| macOS permissions | own entry | separate entry, reset by the script |

To wipe the sandbox completely (quit it, delete its folder, reset its permissions):

```bash
./scripts/reset.sh
```

The sandbox still uses your real accounts. Completing a TickTick task or a reminder there completes it for real.
For full OS isolation, run Dockyard inside a macOS virtual machine (see Dock Lab below). Nothing in Dockyard needs that, though: it doesn't use root, kernel extensions or SIP changes.

## Replacing the macOS Dock

Settings → General → "Hide the macOS Dock while Dockyard is running".
Before its first change, Dockyard saves a copy of your Dock settings to `~/Library/Application Support/Dockyard/com.apple.dock.backup.plist`.
It then sets the system Dock to auto-hide with a 1000-second delay, and restores your previous setting when Dockyard quits.
If something goes wrong:

```bash
./scripts/reset.sh --restore-dock
```

Or use the menu bar icon → Restore macOS Dock. To remove every trace of Dockyard (settings, Keychain tokens, permissions, the app), run `./scripts/reset.sh --everything`. It asks before deleting anything.

## Dock Lab: experiments with Apple's real Dock, in a VM

`lab/` holds experiments that change Apple's own Dock rather than replacing it. They are meant to run in a throwaway macOS virtual machine, so your Mac's Dock is never touched.

**VM setup (once).**

1. Install [UTM](https://mac.getutm.app). Create a macOS VM with Apple Virtualization, using Apple's restore image (IPSW) from Apple's own servers.
2. In the VM's settings, share this project's `.vm/share` folder. `.vm/` is gitignored.
3. Inside the VM, open Terminal and keep this running:

   ```bash
   bash "/Volumes/My Shared Files/share/agent.sh"
   ```

The agent runs the commands the Mac drops into the shared folder and writes their output back. It uses no network, SSH or passwords. Stop it with Ctrl-C.

**Driving it from the Mac.**

```bash
./scripts/vm.sh run 'defaults read com.apple.dock tilesize'   # run in the VM, print the output
./scripts/vm.sh push lab/dock-tweaks.sh                       # copy into the VM's share/files/
```

**Dock tweaks** (`lab/dock-tweaks.sh`, run inside the VM). The first run saves the original Dock prefs. `restore` puts them back.

| Command | Effect |
|---|---|
| `spacers` | small and wide spacer tiles between apps |
| `hidden` | translucent hidden apps, no recents, no launch bounce |
| `fast` | instant auto-hide |
| `look <px>` | icon size with magnification |
| `side left\|bottom\|right` | Dock position |
| `running-only` | show only running apps |
| `suck` | "suck" minimize effect, minimize into the app icon |
| `add <path.app>` / `list` | pin an app / print pinned items |
| `restore` | original Dock back |

```bash
./scripts/vm.sh push lab/dock-tweaks.sh
./scripts/vm.sh run 'bash files/dock-tweaks.sh spacers'
./scripts/vm.sh run 'bash files/dock-tweaks.sh restore'
```

**Live Dock tiles** (`Sources/DockTile`). These are small apps whose icon in the real Dock is a live widget: a clock, or CPU usage with a graph. Each one redraws `NSApp.dockTile`. Right-click the icon for its menu; click it for a detail panel.

```bash
./scripts/build-tiles.sh                       # build/tiles/Clock Tile.app, CPU Tile.app
./scripts/vm.sh push "build/tiles/Clock Tile.app"
./scripts/vm.sh run 'cp -R "files/Clock Tile.app" ~/Applications/ && open ~/Applications/"Clock Tile.app"'
```

**Wide widgets in the real Dock** (`Sources/DockOverlay`). Dock icons are always square, so this one cheats. `dock-tweaks.sh slot` reserves room with a run of spacer tiles. Dock Overlay finds each run of 2 or more spacers through the Dock's accessibility tree, and floats a widget exactly over it, the same height and baseline as the icons. Widgets fill the slots left to right. The default order is clock, now playing, weather, then CPU/memory. Click a widget to open its app (Calendar, the player, or Activity Monitor); right-click it for a menu. **Now playing** reads Spotify or Apple Music through AppleScript, because macOS 15.4+ blocks other apps from the system Now Playing info. It shows artwork, a progress bar and play/pause/next buttons; long titles scroll. **Weather** comes from Open-Meteo (free, no key). It shows the city from the time zone, unless you set one with `defaults write app.dockyard.tile.overlay city "Berlin"` (add `fahrenheit -bool true` for °F). Every widget is as wide as its slot, so equal slots give equal widgets. `slot <index> <n>` places single slots by hand. The first time, macOS asks to let Terminal (or Dock Overlay) control the player.

```bash
./scripts/vm.sh push lab/dock-tweaks.sh && ./scripts/vm.sh push "build/tiles/Dock Overlay.app"
./scripts/vm.sh run 'bash files/dock-tweaks.sh widgets 3'   # original Dock + 4 equal slots, 3 icons wide, no magnification
./scripts/vm.sh run 'nohup "files/Dock Overlay.app/Contents/MacOS/DockOverlay" >/dev/null 2>&1 &'
```

It needs Accessibility permission. Started from the agent, Terminal's permission covers it; opened from Finder, it needs its own. Pass `--debug` to outline every Dock item. Change the widget order with `defaults write app.dockyard.tile.overlay widgets -array nowplaying system clock`. Known limits: it lags magnification (hence `nomag`), and it supports only a Dock at the bottom of the screen.

To screenshot the VM from the Mac, run `./scripts/vm.sh run 'screencapture -x files/shot.png'`. Terminal in the VM needs Screen Recording permission for this.

## Layout

```
Sources/Dockyard/
  App/        entry point, menu bar item
  Config/     JSON config (~/Library/Application Support/Dockyard), Keychain, system Dock toggle
  Dock/       panel window, app icons, widget tile chrome
  Widgets/    one file per widget (store + compact view + popover)
  Settings/   settings window
Sources/DockTile/  live Dock-icon tiles (clock, CPU)
Sources/DockOverlay/  wide widgets floated over spacer slots in the real Dock
lab/               Dock Lab scripts for the VM
scripts/           build, reset and VM helpers
```

### Adding a widget

1. Add a case to `WidgetKind` in `Config/ConfigStore.swift` (title, symbol, default).
2. Create `Widgets/YourWidget.swift` with a view wrapped in `WidgetTile(title:) { compact } detail: { popover }`.
3. Add it to the `switch` in `WidgetView` (`Dock/DockView.swift`).
