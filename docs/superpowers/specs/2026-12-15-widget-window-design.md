# The widget window

**Why.** The bar was a place to keep beautiful widgets, but a bar makes them tiny, and desktop
widgets cover the wallpaper. So: no bar. Press a shortcut, the screen blurs, the widgets appear.
Press it again and they're gone.

**Decided with the owner (15 Dec 2026)**
- ⌥W opens and closes it (⌘W would break closing tabs and windows). Changeable in Settings.
- Blurred live desktop behind, animated reveal, widgets that move in real time, low CPU.
- Nothing is rendered before opening. Each widget is built when its turn in the reveal comes.
- The bar goes, and Apple's Dock comes back. The bar version stays on `main` until this is merged.

**Approaches considered**
1. One overlay window, created on open and destroyed on close. Chosen: closed means nothing exists.
2. A hidden window kept ready. Opens a little faster, but that is pre-rendering.
3. WidgetKit widgets. No live motion and no typing; they'd sit on the wallpaper.

**How it works**
- `HotKey` registers the shortcut with Carbon (no permission needed).
- `Board` creates a non-activating full-screen panel on the pointer's screen, so the app you were
  in stays active and gets the keyboard back. Esc, a click on empty space, the shortcut, or
  another window taking the keyboard (a permission prompt, Spotlight) closes it.
- The reveal is a focus pull: the desktop goes out of focus, then each widget comes into focus.
- `Stores` keeps the last data in memory, shows it at once, then refreshes. Its timer and
  listeners run only while the window is open. Screen time is the exception: it counts on app
  switches plus a 30 s timer.
- Continuous motion (sky, battery, music bars) is Core Animation; the clock draws once a second.
- Settings live in `widgets.json`. The bar's `config.json` is read once for the city, GitHub
  user, screen time goal and TickTick client ID, and never written.

**Look.** Each widget is its own material rather than one card style repeated: the weather is the
sky, the music is the cover, the calendar is paper, the battery fills like a tank, the clock is
round. Numbers are set in SF's compressed width.

**Not now:** dragging widgets around in the window, more widgets.
