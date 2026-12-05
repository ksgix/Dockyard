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

## Replacing the macOS Dock

Settings → General → "Hide the macOS Dock while Dockyard is running". This sets the system Dock to auto-hide with a 1000-second delay and restores your previous setting when Dockyard quits. If something goes wrong:

```bash
defaults delete com.apple.dock autohide-delay; killall Dock
```

Or use the menu bar icon → Restore macOS Dock.

## Layout

```
Sources/Dockyard/
  App/        entry point, menu bar item
  Config/     JSON config (~/Library/Application Support/Dockyard), Keychain, system Dock toggle
  Dock/       panel window, app icons, widget tile chrome
  Widgets/    one file per widget (store + compact view + popover)
  Settings/   settings window
```

### Adding a widget

1. Add a case to `WidgetKind` in `Config/ConfigStore.swift` (title, symbol, default).
2. Create `Widgets/YourWidget.swift` with a view wrapped in `WidgetTile(title:) { compact } detail: { popover }`.
3. Add it to the `switch` in `WidgetView` (`Dock/DockView.swift`).
