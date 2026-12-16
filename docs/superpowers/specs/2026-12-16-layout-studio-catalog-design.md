# Layout, studio and catalogue

**Asked for (16 Dec 2026).** Take out widgets you don't need, change the layout, and change the
widgets themselves. A studio to make your own widgets from what macOS has built in. Many more
animated widgets for other apps, with a choice of source: Spotify or Apple Music, Polar or Strava.

The owner was away and left the decisions to the builder. They're marked *my call*.

## Parts

1. **Board items.** A widget on the board is an item: a kind, a place and size on a grid, and its own
   options. Items live on pages. The old list (`board` in `widgets.json`) is read once and placed
   exactly as the old packing did, so nobody's window changes when they update.
2. **Editing.** The same editor works in two places: on the board itself (full size) and in
   Settings → Layout. Drag to move, pull the corner to resize, × to remove, click for options.
   A moved widget pushes the ones under it to the nearest free place. Undo works. *My call.*
3. **Catalogue.** One `WidgetSpec` per widget: name, group, sizes, options, data and view. The
   gallery, the options form and the board all read it, so adding a widget is one entry.
4. **Feeds.** One class per data source. It fetches only while a widget that uses it is on the open
   page. Two widgets with the same source and options share one feed. Every feed can fill itself
   with made-up data, for the gallery and for `--demo`.
5. **Studio.** A window with layers, a canvas and an inspector. A design is a list of elements with
   text templates, data from macOS, conditions, animations and click actions. It's saved as JSON
   and can be shared as a file. A shared design that runs commands asks before it does.

## Rules kept from before

- Nothing exists while the window is closed: no timers, no drawing, no fetching. Screen time and
  running timers are the exceptions.
- Core Animation does the continuous movement, at 30 frames a second, so the app itself stays idle.
- Reduce Motion stops the movement.
- Tokens go to the Keychain. The board's file has only choices in it.

## Not possible, so not promised

- Apple Health isn't on the Mac. Its data comes from a file an iPhone app writes to iCloud Drive.
- Garmin has no personal access. Its data comes through Intervals.icu.
- Fitbit's API was switched off in November 2026.
- macOS doesn't let apps read what any player is playing, so each music app has its own way in.
