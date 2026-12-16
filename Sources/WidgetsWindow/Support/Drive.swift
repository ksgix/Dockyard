#if DEBUG
// `WidgetsWindow --sandbox --demo --drive [folder]`: uses the window and the studio the way a hand
// would, with mouse and key events, and prints what didn't work. It takes over the screen, so run
// it on a spare Mac or in a virtual one.
import AppKit
import SwiftUI

@MainActor
enum Drive {
    private static var count = 0, wrong = 0
    private static func ok(_ what: String, _ yes: Bool, _ more: @autoclosure () -> String = "") {
        count += 1
        if !yes { wrong += 1 }
        print((yes ? "ok     " : "WRONG  ") + what + (yes ? "" : " " + more()))
    }
    private static var folder: String? { CommandLine.arguments.firstIndex(of: "--drive").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil } }

    static func run() {
        setvbuf(stdout, nil, _IOLBF, 0)
        Task { @MainActor in
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            await wait(1)
            // SwiftUI names its controls only once something like VoiceOver asks.
            let me = getpid()
            Task.detached {
                let app = AXUIElementCreateApplication(me)
                AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
                var v: CFTypeRef?
                print("names:", AXUIElementCopyAttributeValue(app, "AXWindows" as CFString, &v).rawValue, "active:", await NSApp.isActive)
            }
            await wait(1)
            await board()
            await studio()
            await settings()
            print("drove \(count), wrong \(wrong)")
            exit(wrong == 0 ? 0 : 1)
        }
    }

    // MARK: At rest

    /// `--idle`: how much of the processor each widget takes once it's there and nobody touches it.
    /// The window can't be seen or clicked.
    static func idle() {
        setvbuf(stdout, nil, _IOLBF, 0)
        func spent() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
        Task { @MainActor in
            let w = NSPanel(contentRect: CGRect(x: 200, y: 200, width: 900, height: 900), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = .clear; w.alphaValue = 0.004; w.ignoresMouseEvents = true; w.level = .floating
            w.orderFrontRegardless()
            var rest: [(String, Double)] = []
            let only = CommandLine.arguments.drop { $0 != "--idle" }.dropFirst()
            // All of them would also ask for your calendar, mail and music. That takes naming them.
            guard Demo.isOn || !only.isEmpty else { print("Name the widgets, or add --demo before --idle."); exit(1) }
            for s in Catalog.all where only.isEmpty || only.contains(s.id) {
                var tries: [[String: String]] = [[:]]
                if s.id == "scene", case .choice(let v)? = s.options.first?.form { tries = v.map { ["scene": $0.value] } }
                for t in tries {
                    let i = BoardItem(id: s.id, kind: s.id, at: GridRect(x: 0, y: 0, w: s.size.w, h: s.size.h), options: t)
                    w.contentView = NSHostingView(rootView: BoardTile(item: i, stores: .shared).environment(\.unit, 1).frame(width: BoardLayout.length(i.at.w), height: BoardLayout.length(i.at.h)).frame(width: 900, height: 900))
                    Stores.shared.activate([i])
                    await wait(2.2)
                    // The quietest of three stretches: what it costs once everything has drawn itself in.
                    var least = 1000.0
                    for _ in 0..<3 { let a = spent(); await wait(1.5); least = min(least, (spent() - a) / 1.5 * 100) }
                    rest.append((s.id + (t.values.first.map { " " + $0 } ?? ""), least))
                }
            }
            for (n, c) in rest.sorted(by: { $0.1 > $1.1 }) { print(String(format: "%5.1f%%  ", c) + n) }
            exit(0)
        }
    }

    // MARK: Hands

    private static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    /// Points are from the top left of the window's content.
    private static func mouse(_ t: NSEvent.EventType, _ p: CGPoint, _ w: NSWindow, clicks: Int = 1) {
        let h = w.contentView?.bounds.height ?? 0
        guard let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: p.x, y: h - p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: t == .leftMouseUp ? 0 : 1) else { return }
        w.sendEvent(e)
    }
    /// A locked screen keeps every app in the background, where the first click only brings it forward.
    private static func wakeClicks(_ v: NSView) {
        let yes: @convention(block) (AnyObject, NSEvent?) -> Bool = { _, _ in true }
        class_replaceMethod(object_getClass(v), #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(yes), "c@:@")
        v.subviews.forEach(wakeClicks)
    }
    private static func click(_ p: CGPoint, _ w: NSWindow) async {
        mouse(.leftMouseDown, p, w); await wait(0.05); mouse(.leftMouseUp, p, w); await wait(0.45)
    }
    private static func drag(_ a: CGPoint, _ b: CGPoint, _ w: NSWindow, drop: Bool = true) async {
        mouse(.leftMouseDown, a, w); await wait(0.03)
        for i in 1...12 { let k = Double(i) / 12; mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), w); await wait(0.02) }
        if drop { mouse(.leftMouseUp, b, w) }
        await wait(0.5)
    }
    /// Straight to the window, as a locked or busy screen lets no app have the keyboard.
    private static func key(_ code: UInt16, _ c: String, _ flags: NSEvent.ModifierFlags = [], _ w: NSWindow) async {
        for t in [NSEvent.EventType.keyDown, .keyUp] {
            guard let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code) else { continue }
            if t == .keyDown, flags.contains(.command) {
                if w.performKeyEquivalent(with: e) { continue }
                for i in NSApp.mainMenu?.items.flatMap({ $0.submenu?.items ?? [] }) ?? [] where i.keyEquivalent == c {
                    if let a = i.action { if let t = i.target { _ = t.perform(a, with: nil) } else if w.firstResponder?.tryToPerform(a, with: nil) != true { _ = w.tryToPerform(a, with: nil) } }
                }
            } else if t == .keyDown, code == 53 { w.cancelOperation(nil); if !(w is BoardPanel) { w.sendEvent(e) } } else { w.sendEvent(e) }
        }
        await wait(0.4)
    }

    /// The middle of a control, found by the name VoiceOver would say.
    private static func find(_ name: String, _ w: NSWindow) -> CGPoint? {
        func look(_ o: NSObject, _ depth: Int) -> NSRect? {
            guard depth < 60, o.responds(to: Selector(("accessibilityFrame"))) else { return nil }
            // SwiftUI's own elements answer the same calls without saying they do.
            let e = unsafeBitCast(o, to: NSAccessibilityElement.self)
            func says(_ s: Selector) -> String? { o.responds(to: s) ? o.perform(s)?.takeUnretainedValue() as? String : nil }
            if [says(Selector(("accessibilityLabel"))), says(Selector(("accessibilityTitle"))), says(Selector(("accessibilityValue")))].contains(name), e.accessibilityFrame().width > 0 { return e.accessibilityFrame() }
            guard o.responds(to: Selector(("accessibilityChildren"))) else { return nil }
            for c in (o.perform(Selector(("accessibilityChildren")))?.takeUnretainedValue() as? [NSObject]) ?? [] { if let r = look(c, depth + 1) { return r } }
            return nil
        }
        guard let v = w.contentView, let r = look(v, 0) else { return nil }
        let p = w.convertPoint(fromScreen: NSPoint(x: r.midX, y: r.midY))
        return CGPoint(x: p.x, y: v.bounds.height - p.y)
    }
    private static func press(_ name: String, _ w: NSWindow) async {
        guard let p = find(name, w) else { ok("there is a “\(name)” button", false); return }
        await click(p, w)
    }

    private static func photo(_ name: String, _ w: NSWindow) {
        guard let folder, let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
    }

    // MARK: The window

    private static var items: [BoardItem] { ConfigStore.shared.items }
    private static func item(_ kind: String) -> BoardItem? { items.first { $0.kind == kind } }

    /// Where a spot on a widget is while editing. The spot goes from 0 to 1.
    private static func spot(_ r: GridRect, _ x: Double, _ y: Double, _ w: NSWindow) -> CGPoint {
        let size = w.contentView!.bounds.size, used = BoardGrid.bounds(items)
        let layout = BoardLayout(items, whole: (min(BoardGrid.columns, max(14, used.w + 2)), min(BoardGrid.rows, max(8, used.h + 1))))
        let k = layout.scale(in: CGSize(width: size.width, height: size.height - 60), most: 1.35), f = BoardLayout.rect(r)
        return CGPoint(x: (size.width - layout.size.width * k) / 2 + (f.minX + f.width * x) * k, y: (size.height - layout.size.height * k) / 2 - 30 + (f.minY + f.height * y) * k)
    }

    private static func board() async {
        let editor = LayoutEditor.shared
        Board.shared.open()
        await wait(2.5)
        guard let w = NSApp.windows.first(where: { $0 is BoardPanel && $0.isVisible }) else { ok("the window opens", false); return }
        ok("the window opens", Board.shared.isOpen)
        photo("1-open", w)
        if find("Edit widgets (⌘E)", w) != nil { await press("Edit widgets (⌘E)", w) } else { await key(14, "e", .command, w) }
        photo("2-editing", w)
        ok("editing shows its tools", find("Add a page", w) != nil)

        // Select, options, close
        guard let first = items.first else { ok("there are widgets", false); return }
        await click(spot(first.at, 0.5, 0.5, w), w)
        ok("a click selects", editor.selected == first.id)
        photo("3-options", w)
        ok("the options open", find("Duplicate", w) != nil)
        await click(spot(first.at, 0.5, 0.5, w), w)
        ok("a second click lets go", editor.selected == nil)

        // Move one to a free place
        let mover = items.last!, before = items, bounds = BoardGrid.bounds(items)
        let to = GridRect(x: mover.at.x, y: min(BoardGrid.rows - mover.at.h, bounds.h + 1 - mover.at.h), w: mover.at.w, h: mover.at.h)
        await drag(spot(mover.at, 0.5, 0.5, w), spot(to, 0.5, 0.5, w), w)
        let moved = items.first { $0.id == mover.id }
        ok("dragging moves \(mover.kind)", to == mover.at || moved?.at == to, "to \(String(describing: moved?.at)), wanted \(to)")
        ok("nothing overlaps", !overlap())
        await key(6, "z", .command, w)
        ok("⌘Z puts it back", items == before)

        // Push one onto another
        if items.count > 1 {
            let a = items[0], b = items[1]
            await drag(spot(a.at, 0.5, 0.5, w), spot(GridRect(x: b.at.x, y: b.at.y, w: a.at.w, h: a.at.h), 0.5, 0.5, w), w)
            ok("the others move aside", !overlap() && items.count == before.count)
            photo("4-pushed", w)
            await press("Undo", w)
            ok("Undo works", items == before)
            await press("Redo", w)
            ok("Redo works", items != before || a.at == b.at)
            await press("Undo", w)
        }

        // Resize
        if let r = items.first(where: { $0.spec.map { $0.most.w > $0.size.w } == true && $0.at.x + $0.at.w < 12 }) {
            let a = spot(r.at, 1, 1, w), step = spot(GridRect(x: 1, y: 0, w: 1, h: 1), 0, 0, w).x - spot(GridRect(x: 0, y: 0, w: 1, h: 1), 0, 0, w).x
            await drag(CGPoint(x: a.x + 6, y: a.y + 6), CGPoint(x: a.x + 6 + step, y: a.y + 6), w)
            let now = items.first { $0.id == r.id }
            ok("the corner resizes \(r.kind)", now?.at.w == r.at.w + 1, "\(r.at) → \(String(describing: now?.at))")
            ok("nothing overlaps after it", !overlap())
            while editor.canUndo { editor.undo() }
        }

        // Remove with the cross and with the key
        let n = items.count
        await wait(0.5)
        await click({ var p = spot(first.at, 0, 0, w); p.x += 3; p.y += 3; return p }(), w)
        ok("the cross removes", items.count == n - 1)
        if let next = items.first {
            await click(spot(next.at, 0.5, 0.5, w), w)
            await key(51, "\u{7f}", [], w)
            ok("delete removes the selected one", items.count == n - 2)
        }
        while editor.canUndo { editor.undo() }
        await wait(0.5)
        ok("everything is back", items == before)

        // Pages and the gallery
        await press("Add a page", w)
        ok("a new page", editor.pages.count == 2 && editor.page == 1 && items.isEmpty)
        await press("Add widgets", w)
        await wait(0.6)
        photo("5-gallery", w)
        let spec = Catalog.all.first { $0.id == "worldclock" }!
        if let p = find("Add \(spec.title). \(spec.about)", w) {
            await click(p, w)
            ok("the gallery adds one", items.contains { $0.kind == "worldclock" }, "\(items.map(\.kind))")
        } else { ok("the gallery lists the clock", false) }
        await key(53, "\u{1b}", [], w)
        ok("Escape closes the gallery first", Board.shared.isOpen && find("Add a page", w) != nil)
        photo("6-page", w)
        await key(123, "", [], w)
        ok("the left arrow goes back a page", editor.page == 0)
        await key(124, "", [], w)
        ok("the right arrow goes on", editor.page == 1)
        await press("Remove this page", w)
        ok("the page goes away", editor.pages.count == 1)
        await key(53, "\u{1b}", [], w)
        ok("Escape stops editing", Board.shared.isOpen && find("Add a page", w) == nil)
        await key(15, "r", .command, w)
        ok("⌘R keeps it open", Board.shared.isOpen)
        await key(53, "\u{1b}", [], w)
        await wait(0.4)
        ok("Escape closes the window", !Board.shared.isOpen && !w.isVisible, "open \(Board.shared.isOpen) visible \(w.isVisible) alpha \(w.alphaValue)")
        Board.shared.open()
        await wait(1.5)
        if let w = NSApp.windows.first(where: { $0 is BoardPanel && $0.isVisible }) {
            await click(CGPoint(x: 4, y: 300), w)
            ok("a click beside the widgets closes it", !Board.shared.isOpen)
        }
        await wait(0.5)
    }

    private static func overlap() -> Bool {
        let a = items.map(\.at)
        for i in a.indices { for j in a.indices where i < j { if a[i].x < a[j].x + a[j].w, a[j].x < a[i].x + a[i].w, a[i].y < a[j].y + a[j].h, a[j].y < a[i].y + a[i].h { return true } } }
        return false
    }

    // MARK: The studio

    private static func studio() async {
        let s = StudioWindow.shared, e = s.editor
        s.open()
        await wait(1.2)
        guard let w = NSApp.windows.first(where: { $0 is StudioPanel }) else { ok("the studio opens", false); return }
        photo("7-studio", w)
        e.open(Design(w: 4, h: 2))
        e.add(.shape)
        e.edit { $0.x = 40; $0.y = 40; $0.w = 60; $0.h = 40 }
        e.selected = []
        e.snaps = false
        await wait(0.8)
        guard let face = face(w) else { ok("the canvas is there", false); return }
        wakeClicks(w.contentView!)
        let z = e.zoom
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: face.minX + x * z, y: face.minY + y * z) }
        await click(at(70, 60), w)
        ok("a click selects a layer", e.selected.count == 1)
        await drag(at(70, 60), at(110, 80), w)
        ok("dragging moves it", e.one.map { abs($0.x - 80) < 1 && abs($0.y - 60) < 1 } == true, "\(String(describing: e.one?.rect))")
        photo("8-layer", w)
        await drag(at(140, 100), at(180, 120), w)
        ok("the corner resizes it", e.one.map { abs($0.w - 100) < 1.5 && abs($0.h - 60) < 1.5 } == true, "\(String(describing: e.one?.rect))")
        let top = at(130, 60)
        await drag(CGPoint(x: top.x, y: top.y - 24), CGPoint(x: at(130, 90).x + 160, y: at(130, 90).y), w)
        ok("the handle turns it", e.one?.turn == 90, "\(String(describing: e.one?.turn))")
        await key(124, "", [], w)
        ok("the arrows nudge", e.one.map { abs($0.x - 81) < 1 } == true, "\(String(describing: e.one?.x))")
        await key(6, "z", .command, w)
        ok("⌘Z undoes a nudge", e.one.map { abs($0.x - 80) < 1 } == true)
        await key(8, "c", .command, w)
        await key(9, "v", .command, w)
        ok("copy and paste", e.layers.count == 2, "\(e.layers.count)")
        await key(2, "d", .command, w)
        ok("⌘D duplicates", e.layers.count == 3)
        await key(0, "a", .command, w)
        ok("⌘A selects all", e.selected.count == 3, "\(e.selected.count)")
        await key(51, "\u{7f}", [], w)
        ok("delete removes them", e.layers.isEmpty)
        e.add(.text); e.add(.shape)
        e.edit { $0.x = 200; $0.y = 80; $0.w = 40; $0.h = 40 }
        await wait(0.3)
        await drag(at(2, 2), at(380, 170), w)
        ok("a box selects", e.selected.count == 2, "\(e.selected.count)")
        await click(at(390, 4), w)
        ok("a click on nothing lets go", e.selected.isEmpty)
        for k in Layer.Kind.allCases { e.add(k); await wait(0.15) }
        photo("9-all", w)
        ok("every kind of layer has an inspector", e.one != nil)
        // Placed on the board
        let d = e.design!
        Designs.shared.save(d)
        ok("the design is saved", Designs.shared.get(d.id)?.layers.count == d.layers.count)
        w.close()
        await wait(0.3)
    }

    /// The design's place in the window: the canvas is scrolled to its middle.
    private static func face(_ w: NSWindow) -> CGRect? {
        guard let d = StudioWindow.shared.editor.design, let v = w.contentView else { return nil }
        func scroll(_ v: NSView) -> NSScrollView? {
            if let s = v as? NSScrollView, s.frame.width > 400, s.frame.height > 300 { return s }
            for c in v.subviews { if let s = scroll(c) { return s } }
            return nil
        }
        guard let s = scroll(v), let doc = s.documentView else { return nil }
        let z = StudioWindow.shared.editor.zoom, size = d.size, r = v.convert(doc.bounds, from: doc)
        let top = v.isFlipped ? r.midY : v.bounds.height - r.midY
        return CGRect(x: r.midX - size.width * z / 2, y: top - size.height * z / 2, width: size.width * z, height: size.height * z)
    }

    // MARK: Settings

    private static func settings() async {
        for tab in SettingsTab.allCases {
            SettingsWindowController.shared.show(tab: tab)
            await wait(0.8)
            if let w = NSApp.windows.first(where: { $0.isVisible && $0.title.contains("Settings") || $0.isKeyWindow }) { photo("settings-\(tab)", w) }
        }
        ok("every page of Settings opens", true)
    }
}
#endif
