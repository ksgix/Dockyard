# Dockyard

A native macOS dock replacement with live widget cards, built in Swift and SwiftUI.

One dark rounded bar: your apps on the left, a thin separator, then tall rounded cards. Hover a card for a mini window with more detail; click it to keep the mini window open.

## Cards

| Card | What it shows | Setup |
|---|---|---|
| Clock | Time and date; the mini window has a month calendar | None |
| Weather | Today's temperature over a live sky (rain falls, the sun turns, stars at night) and the next three days; full forecast in the mini window (Open-Meteo) | Settings → Weather, or leave it on your time zone's city |
| App folder | Four apps in a 2×2 grid, click one to open it; the mini window shows the whole folder | Settings → Widgets → App folder |
| TickTick Habits | A ring with the share of today's habits done; check habits off in the mini window | Settings → Accounts → TickTick |
| Now Playing | Artwork, title, artist, progress, round back / play / forward buttons | None. Follows Spotify or Apple Music; macOS asks once to allow control |
| GitHub | Contributions today, streak, heatmap; unread notifications with a token | Settings → Accounts: a username (public graph) or a token |
| Reminders | Count due today or overdue, the next two; tick them off on the card | Grant access when asked |
| Screen Time | A ring of today's active time against a daily goal; top apps in the mini window | Settings → Widgets → Screen time. Counted by Dockyard while it runs: macOS has no public Screen Time API |

**Like Dock items.** Drag apps and cards to rearrange them. Drag one off the bar and let go to remove it ("Remove" shows while you're far enough). Right-click the bar → Add Widget brings a card back. Right-click a card for Refresh, its settings, or Remove from Dock. Turn cards on or off and reorder them in Settings → Widgets too.

The size slider in Settings → General sets the app icons; cards are 1.7× as tall. If everything won't fit across the screen, the bar scales itself down.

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

**Widgets in the real Dock** (`Sources/DockOverlay`, prototype). Dockyard's card bar replaced this approach: Apple's Dock keeps every item icon-sized, and the floating widgets can't be dragged or removed like Dock items. The card models started here and now live in `Sources/Dockyard/Cards`. Dock icons are always square, so this one cheats. `dock-tweaks.sh widgets` adds a block of spacer tiles after your apps, with a small spacer on each side. Dock Overlay finds the block through the Dock's accessibility tree and floats the widgets over it, at the same height and baseline as the icons. It draws a separator line over each small spacer, so the widgets sit in a section of their own: `apps | widgets | running apps · Downloads · Trash`.

| Widget | Shows | Data |
|---|---|---|
| `nowplaying` | track, artwork, progress, play/pause/next; long titles scroll | Spotify or Apple Music through AppleScript, because macOS 15.4+ blocks other apps from the system Now Playing info |
| `weather` | a live sky: the sun turns, clouds drift, rain and snow fall, storms flash, stars at night | Open-Meteo, free and keyless. City from the time zone, or `defaults write app.dockyard.tile.overlay city "Berlin"`; `fahrenheit -bool true` for °F |
| `github` | contributions today plus a heatmap; unread notifications with a token | Dockyard's GitHub token from the Keychain, or a public graph via `… githubUser <login>` |
| `ticktick` | today's habits as rings; check them off in the mini window | TickTick Open API with Dockyard's TickTick sign-in |
| `folder` | four apps in one icon-sized slot; click one to open it, and the mini window has the rest | `… folder -array com.apple.finder com.apple.Music …` |
| `reminders` | due today and overdue; tick them off in the mini window | EventKit. macOS asks for Reminders access |
| `screentime` | today's active time and top apps | Counted by Dock Overlay itself: frontmost app while you're active, saved per day. macOS has no public Screen Time API |

**Mini windows.** Hover over a widget and a mini window opens above it, and closes again when the mouse leaves. A click pins it until you click somewhere else. Right-click a widget for Refresh and Quit.

```bash
./scripts/build-tiles.sh
./scripts/vm.sh push lab/dock-tweaks.sh && ./scripts/vm.sh push "build/tiles/Dock Overlay.app"
./scripts/vm.sh run 'bash files/dock-tweaks.sh widgets 19'   # original Dock + "| 19-icon widget block |", no magnification
./scripts/vm.sh run 'bash files/dock-tweaks.sh remove Music Photos Mail FaceTime Maps Contacts TV'   # they live in the folder now
./scripts/vm.sh run 'nohup "files/Dock Overlay.app/Contents/MacOS/DockOverlay" >/dev/null 2>&1 &'
```

Choose the widgets and their order with `defaults write app.dockyard.tile.overlay widgets -array nowplaying weather github ticktick folder reminders screentime`. Add `:<icons>` to change a width, e.g. `weather:2`; folders default to 1 and the rest to 3. Make the block in `dock-tweaks.sh widgets <n>` match the total width. Changes apply live. To preview a sky, run `defaults write app.dockyard.tile.overlay weatherDemo rain` (`clear`, `partly`, `cloudy`, `fog`, `snow`, `storm`, or add `-night`), and `defaults delete … weatherDemo` to go back. The older `clock` and `system` widgets still work.

It needs Accessibility permission. Started from the agent, Terminal's permission covers it; opened from Finder, it needs its own. Pass `--debug` to outline every Dock item, or `--log` to log hover and mini-window events to stderr. Known limits: it lags magnification (hence `nomag`), and it supports only a Dock at the bottom of the screen.

To screenshot the VM from the Mac, run `./scripts/vm.sh run 'screencapture -x files/shot.png'`. Terminal in the VM needs Screen Recording permission for this.

## Layout

```
Sources/Dockyard/
  App/        entry point, menu bar item
  Config/     JSON config (~/Library/Application Support/Dockyard), Keychain, TickTick sign-in, system Dock toggle
  Dock/       panel window, app icons, the bar, card tiles, drag and drop, mini windows
  Cards/      one file per card: data model + mini window (Cards.swift has the card faces)
  Settings/   settings window
  Widgets/    the widgets from before the card bar; kept on disk, excluded from the build
Sources/DockTile/  live Dock-icon tiles (clock, CPU)
Sources/DockOverlay/  prototype: wide widgets floated over spacer slots in the real Dock
lab/               Dock Lab scripts for the VM
scripts/           build, reset and VM helpers
```

### Adding a card

1. Add a case to `WidgetKind` in `Config/ConfigStore.swift` (title, symbol, `aspect` = width ÷ height).
2. Put its model and mini window (`DetailCard { … }`) in `Cards/YourCard.swift`; let `Cards` own and tick the model.
3. Draw the card face in `Cards/Cards.swift` and add it to the switches in `CardFace` and `CardDetail`.
