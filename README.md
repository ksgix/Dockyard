# Dockyard

A native macOS Dock replacement, built in Swift and SwiftUI. One dark rounded bar holds your apps and a row of live widget cards: weather, music, habits, reminders, GitHub, screen time and battery.

![Dockyard: the bar at the bottom of the screen, with the weather, music, TickTick tasks and habits, reminders, GitHub and battery mini windows open above it](docs/screenshot.png)

It behaves like the Dock you already know. You can drag items to rearrange them, drag them off to remove them, and right-click for menus. Running apps get a dot, and apps that quit but left something running get a faded one (right-click → Quit stops the rest). Maximised and tiled windows stop at the top of the bar.

## Features

- **Apps and cards in one bar.** Pinned apps sit on the left, then running apps that aren't pinned, a thin separator and the cards. If everything won't fit across the screen, the bar scales itself down.
- **Your Dock's apps, already there.** When Dockyard starts, it pins the apps you keep in Apple's Dock, in the same order. Apps you unpin in Dockyard afterwards stay out.
- **Trash.** It sits at the right end and shows whether it's full. Click it to open it, drop files on it to delete them (or a disk to eject it), and right-click it to empty it. Dockyard always asks before emptying.
- **Mini windows.** Hover over a card to see more detail above it. Click the card to keep the mini window open until you click somewhere else. Mini windows hide while you type.
- **Windows stay above the bar.** Windows you resize, zoom or tile into the bar end at its top edge. A window dropped with its bottom edge on the bar snaps up onto it like a magnet. One pushed past the bottom of the screen stays where you put it, as with Apple's Dock. This needs the Accessibility permission.
- **Out of the way when you need the space.** The bar can hide automatically, and it can also hide when a full-screen or maximised window covers it. Touch the bottom edge of the screen to bring it back.
- **Icon colours.** Right-click an app and choose Icon Colour to recolour its icon without replacing it. You can pick mono or one of 11 soft tints. Icon Colour for All Apps is in the bar's right-click menu. You can also set a custom image for any app.
- **Apple's Dock tucked away.** Dockyard can hide Apple's Dock while it runs, and it puts your settings back when it quits (see [Replacing the macOS Dock](#replacing-the-macos-dock)).
- **Light on resources.** Data comes from system notifications wherever possible instead of polling. The weather sky, the music bars and long titles only move while the pointer is on the bar or a mini window is open, and stop when nothing is on screen.

## Cards

![The bar: pinned apps, then the weather, Now Playing, habits, reminders, GitHub, screen time and battery, and app folder cards](docs/bar.png)

| Card | What it shows | Setup |
|---|---|---|
| Weather | Today's temperature over a live sky (rain falls, the sun turns, stars at night) and the next three days, with the full forecast in the mini window. Data from [Open-Meteo](https://open-meteo.com), no key needed | Settings → Weather: search for a city, or leave it on your time zone's city. Celsius or Fahrenheit |
| Now Playing | Artwork, title, artist, progress, and back / play / forward buttons. A small meter shows the level when you change the volume | None. It follows Spotify and updates instantly. While Spotify is open, the card replaces its app icon; right-click the card to open or quit Spotify. macOS asks once to let Dockyard control it |
| TickTick Habits | A ring with the share of today's habits done, and how many tasks are left. The mini window lists your open tasks (overdue, today's and undated ones) with circles to tick them off and a trash icon to delete them (with Undo), plus an "Add a task" box with High, Medium and Low flags that adds to your Inbox, and your habits, which you can check off for past days too | Settings → Accounts → TickTick |
| Reminders | How many are due today or overdue, and the next two. Tick them off on the card | Allow access when macOS asks |
| GitHub | Contributions today, your streak and a heatmap. With a token it also shows unread notifications | Settings → Accounts: a username (public graph) or a token |
| App Folder | The first four apps in a 2×2 grid. The mini window shows the whole folder; click an app there to open it | Settings → Widgets → App folder |
| Screen Time & Battery | A ring of today's active time against a daily goal, plus the battery level and the time left. The card turns orange under 20% and red at 10%. The mini window shows the top apps, and battery health and cycle count | Settings → Widgets → Screen time. Dockyard counts the time itself while it runs, because macOS has no public Screen Time API |

**Arranging cards.** Drag apps and cards to rearrange them. To remove one, drag it off the bar and let go once "Remove" shows. To bring a card back, right-click the bar and choose Add Widget. Right-click a card for Refresh, its settings or Remove from Dock. You can also switch cards on or off and reorder them in Settings → Widgets.

Missing a widget you'd use? Anyone is welcome to add one: see [Contributing](#contributing).

The size slider in Settings → General sets the size of the app icons, and cards are 1.7 times as tall.

## Requirements

- macOS 14 Sonoma or later
- Xcode or the Swift command-line tools, version 5.9 or later, to build it

## Build and install

```bash
./scripts/build-app.sh --install
```

This builds `build/Dockyard.app` and copies it to `/Applications`. The copy in `/Applications` is the one you need for Open Dockyard at login. To build only the app, leave out `--install` and open `build/Dockyard.app` directly.

The script signs the app with your Apple Development identity if you have one. That way macOS remembers Dockyard's permissions across rebuilds.

### Permissions

Dockyard asks for each permission only when a feature needs it:

| Permission | Used for |
|---|---|
| Accessibility | Keeping windows above the bar, and opening a Finder window on the current desktop when the others are on another one. Without it, everything else still works |
| Automation (Spotify) | Showing and controlling what's playing |
| Automation (Finder) | Emptying the Trash. macOS asks the first time you do it |
| Reminders | The Reminders card |

Tokens for GitHub and TickTick are kept in your login Keychain.

## Replacing the macOS Dock

Turn on Settings → General → **Hide the macOS Dock while Dockyard is running**.

macOS has no API to remove its Dock, so Dockyard does the following:

1. It saves a copy of your Dock settings to `~/Library/Application Support/Dockyard/com.apple.dock.backup.plist`. It does this once, before its first change.
2. It sets Apple's Dock to auto-hide with a 1000-second delay.
3. Mission Control always shows Apple's Dock, so Dockyard also makes it as small as possible and moves it to the left edge. It turns off magnification too.

When Dockyard quits, it puts each of these settings back the way it was. This includes being quit with `kill`, from Activity Monitor or by logging out. You can also restore Apple's Dock at any time with the menu bar icon → **Restore macOS Dock**.

If Dockyard didn't quit cleanly, use one of these:

```bash
./scripts/reset.sh --restore-dock    # turns auto-hide back off
defaults import com.apple.dock ~/Library/Application\ Support/Dockyard/com.apple.dock.backup.plist && killall Dock   # every Dock setting from the backup
```

To remove every trace of Dockyard, run `./scripts/reset.sh --everything`. It removes the settings, Keychain tokens, permissions, the login item and the app, and asks before deleting anything.

## Sandbox mode

You can try Dockyard without it touching anything on your Mac:

```bash
./scripts/build-app.sh --sandbox
open "build/Dockyard Sandbox.app"
```

The sandbox build is a separate app (`app.dockyard.Dockyard.sandbox`) with an orange SANDBOX label on the bar.

| | Normal | Sandbox |
|---|---|---|
| Settings | `~/Library/Application Support/Dockyard` | `~/Library/Application Support/Dockyard-Sandbox` |
| Tokens | login Keychain | a file only you can read, in the sandbox folder |
| Hide the macOS Dock | available | disabled |
| Keep windows above the dock | available | disabled |
| Open at login | available | disabled |
| macOS permissions | its own entry | a separate entry, reset by the script |

To wipe the sandbox completely (quit it, delete its folder and reset its permissions), run `./scripts/reset.sh`.

The sandbox still uses your real accounts. If you complete a TickTick habit or a reminder there, it's completed for real.

## Development

```bash
swift build && .build/debug/Dockyard
```

Run the app binary with these flags to render or fake things while working on it:

| Flag | Does |
|---|---|
| `--demo` | Fills every card with made-up data and changes nothing on your Mac: it saves no settings, leaves Apple's Dock alone and reads none of your accounts. The screenshots above come from it |
| `--snapshot out.png` | Renders the bar to a PNG after 4 seconds |
| `--open-card <kind> [--card-snapshot out.png]` | Opens a card's mini window, pinned (`weather`, `nowplaying`, `habits`, `reminders`, `github`, `folder`, `screentime`) |
| `--sky-snapshot out.png` | Renders every weather sky to one sheet |
| `--icon-sheet out.png [cell]` | Renders every app icon in every icon colour |
| `--fake-battery <percent>` | Shows the battery as if it were at that level, on battery power |
| `--fake-volume-change` | Shows the volume meter without changing the volume |
| `--set-icon <bundle id> <image or .app>` | Sets a custom icon, then quits |
| `--ticktick-check` | Prints the HTTP status of the TickTick calls and how many tasks came back (never the token or task names) |

To remake the screenshots, run `--demo` with `--snapshot`, or with `--open-card` and `--card-snapshot`, for each card.

To log what window limiting does, run `defaults write app.dockyard.Dockyard debugWindowLimiter -bool true`. The log goes to `windowlimiter.log` in the data folder.

### Layout

```
Sources/Dockyard/
  App/          entry point, menu bar item, debug flags
  Config/       JSON config, Keychain, TickTick sign-in, Apple's Dock (hide, tuck, restore)
  Dock/         the bar's panel, app icons and colours, cards, drag and drop, mini windows,
                keeping windows above the bar
  Cards/        one file per card: data model + mini window (Cards.swift draws the card faces)
  Settings/     settings window
Sources/DockTile/     prototype: live Dock-icon tiles (clock, CPU)
Sources/DockOverlay/  prototype: wide widgets floated over spacer slots in Apple's real Dock
lab/                  Dock Lab scripts for the VM
scripts/              build, reset and VM helpers
```

### Adding a card

1. Add a case to `WidgetKind` in `Config/ConfigStore.swift`, with its title, symbol and `aspect` (width ÷ height).
2. Put its model and mini window (`DetailCard { … }`) in `Cards/YourCard.swift`, and have `Cards` own and tick the model.
3. Draw the card face in `Cards/Cards.swift`, and add it to the switches in `CardFace` and `CardDetail`.
4. Give it some made-up data in `Support/Demo.swift`, so `--demo` and the screenshots show it too.

## Dock Lab: experiments with Apple's real Dock, in a VM

`lab/` holds experiments that change Apple's own Dock rather than replace it. They're meant to run in a throwaway macOS virtual machine, so your Mac's Dock is never touched.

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

**Dock tweaks** (`lab/dock-tweaks.sh`, run inside the VM). The first run saves the original Dock settings, and `restore` puts them back.

| Command | Effect |
|---|---|
| `spacers` | small and wide spacer tiles between apps |
| `hidden` | translucent hidden apps, no recents, no launch bounce |
| `fast` | instant auto-hide |
| `look <px>` | icon size with magnification |
| `side left\|bottom\|right` | Dock position |
| `running-only` | show only running apps |
| `suck` | "suck" minimise effect, minimise into the app icon |
| `add <path.app>` / `list` | pin an app / print pinned items |
| `restore` | original Dock back |

```bash
./scripts/vm.sh push lab/dock-tweaks.sh
./scripts/vm.sh run 'bash files/dock-tweaks.sh spacers'
./scripts/vm.sh run 'bash files/dock-tweaks.sh restore'
```

**Live Dock tiles** (`Sources/DockTile`). These are small apps whose icon in the real Dock is a live widget: a clock, or CPU usage with a graph. Each one redraws `NSApp.dockTile`. Right-click the icon for its menu, or click it for a detail panel.

```bash
./scripts/build-tiles.sh                       # build/tiles/Clock Tile.app, CPU Tile.app
./scripts/vm.sh push "build/tiles/Clock Tile.app"
./scripts/vm.sh run 'cp -R "files/Clock Tile.app" ~/Applications/ && open ~/Applications/"Clock Tile.app"'
```

**Widgets in the real Dock** (`Sources/DockOverlay`, prototype). This approach came before Dockyard's card bar, which replaced it. Apple's Dock keeps every item icon-sized, and floating widgets can't be dragged or removed like Dock items. The card models started here and now live in `Sources/Dockyard/Cards`.

Dock icons are always square, so this prototype cheats:

1. `dock-tweaks.sh widgets` adds a block of spacer tiles after your apps, with a small spacer on each side.
2. Dock Overlay finds the block through the Dock's accessibility tree. It floats the widgets over it, at the same height and baseline as the icons.
3. It draws a separator line over each small spacer, so the widgets sit in a section of their own: `apps | widgets | running apps · Downloads · Trash`.

```bash
./scripts/build-tiles.sh
./scripts/vm.sh push lab/dock-tweaks.sh && ./scripts/vm.sh push "build/tiles/Dock Overlay.app"
./scripts/vm.sh run 'bash files/dock-tweaks.sh widgets 19'
./scripts/vm.sh run 'nohup "files/Dock Overlay.app/Contents/MacOS/DockOverlay" >/dev/null 2>&1 &'
```

Choose the widgets and their order with `defaults write app.dockyard.tile.overlay widgets -array nowplaying weather github ticktick folder reminders screentime`. To change a widget's width, add `:<icons>`, for example `weather:2`. Folders are 1 icon wide by default and the rest are 3. Make the block in `dock-tweaks.sh widgets <n>` match the total width.

Dock Overlay needs the Accessibility permission. It falls behind while the Dock magnifies, and only supports a Dock at the bottom of the screen.

## Contributing

Everyone is welcome to add new widgets. A calendar, a pomodoro timer, system stats, a crypto price, your own team's dashboard: if it's useful at a glance, it belongs in the bar. [Adding a card](#adding-a-card) shows the four steps, and the existing cards in `Sources/Dockyard/Cards` are small examples to copy from.

Open a pull request with your card, or an issue if you have an idea but not the code. Bug fixes and improvements to the existing cards are just as welcome.

## License

[MIT](LICENSE)
