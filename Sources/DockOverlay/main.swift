// DockOverlay: widgets that sit *inside* Apple's real Dock.
//
// The real Dock only has square icons, so `lab/dock-tweaks.sh widgets` reserves room
// with spacer tiles, and this app floats a widget exactly over each one, sized like
// the icons around it (see Dock.swift). Hover over a widget, or click it, for its
// mini window. Spacer positions come from the Dock's accessibility tree, so this
// process (or the Terminal that starts it) needs Accessibility permission.
//
//   defaults write app.dockyard.tile.overlay widgets -array nowplaying weather github ticktick folder reminders screentime
//   (append ":<icons wide>" to change a width, e.g. "weather:2"; folders default to 1, others to 3)
//   DockOverlay --debug    outlines every Dock item
import AppKit
import ApplicationServices
import SwiftUI

// MARK: - Panels and hosts

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }

    static func make(level: Int = 1, shadow: Bool = false) -> OverlayPanel {
        let p = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = shadow
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + level)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        return p
    }
}

/// Hosts SwiftUI in a panel that never becomes key: takes the first click, reports hover,
/// and shows a menu on right-click.
final class Host: NSHostingView<AnyView> {
    var onHover: ((Bool) -> Void)?
    var menuProvider: (() -> NSMenu?)?
    private var area: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
    override func rightMouseDown(with event: NSEvent) {
        if let m = menuProvider?() { NSMenu.popUpContextMenu(m, with: event, for: self) } else { super.rightMouseDown(with: event) }
    }
}

// MARK: - App

@MainActor
final class Overlay: NSObject, NSApplicationDelegate {
    let stats = Stats()
    let nowPlaying = NowPlaying()
    let weather = Weather()
    let github = GitHub()
    let habits = Habits()
    let reminders = RemindersStore()
    let screenTime = ScreenTime()

    let debug = CommandLine.arguments.contains("--debug")
    var config = WidgetConfig.load()
    var layout = DockLayout()
    var widgetPanels: [(kind: WidgetKind, panel: OverlayPanel)] = []
    var separatorPanels: [OverlayPanel] = []
    var debugPanels: [OverlayPanel] = []
    var timers: [Timer] = []

    // Mini window state
    let detail = OverlayPanel.make(level: 3, shadow: true)
    var detailIndex: Int?
    var pinned = false
    var overWidget = false
    var overDetail = false
    var pending: DispatchWorkItem?
    var clickMonitor: Any?

    func applicationDidFinishLaunching(_ n: Notification) {
        let trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        if !trusted { print("DockOverlay needs Accessibility permission to find the Dock's spacers.") }
        tickModels()
        timers.append(.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickModels() }
        })
        // Follow the Dock: it moves when apps launch or quit, and when it hides.
        timers.append(.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.relayout() }
        })
        // Settings changed with `defaults write` take effect without a restart.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let c = WidgetConfig.load()
                if c != self.config { self.config = c; self.layout = DockLayout(); self.relayout() }
            }
        }
        // A click anywhere else closes a pinned mini window.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.hideDetail() }
        }
        relayout()
    }

    func applicationWillTerminate(_ n: Notification) { screenTime.save() }

    /// Only the models of widgets in use run, so unused ones never ask for permissions.
    private func tickModels() {
        let kinds = Set(config.map(\.kind))
        stats.tick()
        if kinds.contains(.nowplaying) { nowPlaying.tick() }
        if kinds.contains(.weather) { weather.tick() }
        if kinds.contains(.github) { github.tick() }
        if kinds.contains(.ticktick) { habits.tick() }
        if kinds.contains(.reminders) { reminders.tick() }
        if kinds.contains(.screentime) { screenTime.tick() }
    }

    // MARK: Layout

    /// Accessibility (top-left origin) → AppKit (bottom-left origin).
    private func appKit(_ r: CGRect) -> CGRect {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
    }

    private func relayout() {
        let items = DockScanner.items()
        var next = DockScanner.layout(items, widgets: config)
        // A hidden Dock reports its items below the bottom of the screen.
        let screenH = NSScreen.screens.first?.frame.height ?? 0
        next.slots = next.slots.filter { $0.rect.maxY <= screenH + 1 }
        next.separators = next.separators.filter { $0.maxY <= screenH + 1 }
        if debug { drawDebug(items) }
        guard next != layout else { return }
        layout = next

        while widgetPanels.count > next.slots.count { widgetPanels.removeLast().panel.orderOut(nil) }
        for (i, slot) in next.slots.enumerated() {
            let frame = appKit(slot.rect)
            if i >= widgetPanels.count || widgetPanels[i].kind != slot.kind {
                let panel = i < widgetPanels.count ? widgetPanels[i].panel : OverlayPanel.make()
                let host = Host(rootView: AnyView(EmptyView()))
                host.onHover = { [weak self] inside in self?.widgetHover(i, inside) }
                host.menuProvider = { [weak self] in self?.menu(for: slot.kind) }
                panel.contentView = host
                if i < widgetPanels.count { widgetPanels[i] = (slot.kind, panel) } else { widgetPanels.append((slot.kind, panel)) }
            }
            let panel = widgetPanels[i].panel
            // Rebuild the view when the size changes, since everything inside scales with it.
            if panel.frame.size != frame.size, let host = panel.contentView as? Host {
                host.rootView = AnyView(widgetView(slot.kind, s: frame.height / 48)
                    .contentShape(Rectangle())
                    .onTapGesture { [weak self] in self?.widgetClick(i) })
            }
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
        }

        while separatorPanels.count > next.separators.count { separatorPanels.removeLast().orderOut(nil) }
        for (i, rect) in next.separators.enumerated() {
            if i >= separatorPanels.count {
                let p = OverlayPanel.make()
                p.ignoresMouseEvents = true
                // Same look as the Dock's own separator: a 1 pt line of 35% white.
                p.contentView = NSHostingView(rootView: Rectangle().fill(Color.white.opacity(0.35)))
                separatorPanels.append(p)
            }
            separatorPanels[i].setFrame(appKit(rect), display: true)
            separatorPanels[i].orderFrontRegardless()
        }
        if let d = detailIndex, d < layout.slots.count { positionDetail(d) } else if detailIndex != nil { hideDetail(force: true) }
    }

    @ViewBuilder
    private func widgetView(_ kind: WidgetKind, s: CGFloat) -> some View {
        switch kind {
        case .nowplaying: NowPlayingWidget(np: nowPlaying, s: s)
        case .weather: WeatherWidget(w: weather, s: s)
        case .github: GitHubWidget(gh: github, s: s)
        case .ticktick: HabitsWidget(h: habits, s: s)
        case .folder: FolderWidget(s: s)
        case .reminders: RemindersWidget(r: reminders, s: s)
        case .screentime: ScreenTimeWidget(st: screenTime, s: s)
        case .clock: ClockWidget(stats: stats, s: s)
        case .system: SystemWidget(stats: stats, s: s)
        }
    }

    @ViewBuilder
    private func detailView(_ kind: WidgetKind) -> some View {
        switch kind {
        case .nowplaying: NowPlayingDetail(np: nowPlaying)
        case .weather: WeatherDetail(w: weather)
        case .github: GitHubDetail(gh: github)
        case .ticktick: HabitsDetail(h: habits)
        case .folder: FolderDetail()
        case .reminders: RemindersDetail(r: reminders)
        case .screentime: ScreenTimeDetail(st: screenTime)
        case .clock:
            DetailCard(title: "Clock") { Text(stats.now.formatted(date: .complete, time: .shortened)).font(.system(size: 14)) }
        case .system:
            DetailCard(title: "System") { Text("CPU \(Int(stats.cpu * 100))% · Memory \(Int(stats.memory * 100))%").font(.system(size: 14)) }
        }
    }

    // MARK: Mini window (hover shows it, click pins it)

    private func log(_ s: @autoclosure () -> String) {
        if CommandLine.arguments.contains("--log") { FileHandle.standardError.write(Data("\(Date().timeIntervalSince1970) \(s())\n".utf8)) }
    }

    private func widgetHover(_ i: Int, _ inside: Bool) {
        log("hover \(i) \(inside) detail=\(String(describing: detailIndex)) pinned=\(pinned) kind=\(i < layout.slots.count ? layout.slots[i].kind.rawValue : "?")")
        overWidget = inside
        if inside {
            if detailIndex != i, !pinned { schedule(0.3) { $0.showDetail(i) } }
        } else if !pinned {
            schedule(0.3) { $0.hideIfMouseLeft() }
        }
    }

    private func widgetClick(_ i: Int) {
        pending?.cancel()
        if detailIndex == i, pinned { hideDetail(force: true); return }
        showDetail(i)
        pinned = true
    }

    private func schedule(_ delay: Double, _ work: @escaping @MainActor (Overlay) -> Void) {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { if let self { work(self) } }
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func hideIfMouseLeft() {
        if !overWidget, !overDetail, !pinned { hideDetail(force: true) }
    }

    private func showDetail(_ i: Int) {
        log("show \(i)")
        guard i < layout.slots.count else { return }
        let kind = layout.slots[i].kind
        let host = Host(rootView: AnyView(
            detailView(kind)
                .background(Frosted())
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
        ))
        host.onHover = { [weak self] inside in
            guard let self else { return }
            self.overDetail = inside
            if !inside, !self.pinned { self.schedule(0.3) { $0.hideIfMouseLeft() } } else if inside { self.pending?.cancel() }
        }
        detail.contentView = host
        detailIndex = i
        positionDetail(i)
        detail.orderFrontRegardless()
    }

    private func positionDetail(_ i: Int) {
        guard let host = detail.contentView else { return }
        let size = host.fittingSize
        let slot = appKit(layout.slots[i].rect)
        let screen = NSScreen.screens.first?.visibleFrame ?? .zero
        let dockTop = (NSScreen.screens.first?.frame.height ?? 0) - layout.slots[i].dockTop
        var x = slot.midX - size.width / 2
        x = min(max(x, screen.minX + 8), screen.maxX - size.width - 8)
        detail.setFrame(CGRect(x: x, y: dockTop + 10, width: size.width, height: size.height), display: true)
    }

    /// Clicks outside our windows close the mini window, unless the mouse is over it.
    private func hideDetail(force: Bool = false) {
        log("hide force=\(force) overDetail=\(overDetail) overWidget=\(overWidget)")
        guard detailIndex != nil else { return }
        if !force, overDetail || overWidget { return }
        pending?.cancel()
        detail.orderOut(nil)
        detail.contentView = nil
        detailIndex = nil
        pinned = false
        overDetail = false
    }

    // MARK: Menu and debug

    private func menu(for kind: WidgetKind) -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: kind.title, action: nil, keyEquivalent: "")
        m.addItem(.separator())
        if kind == .nowplaying, nowPlaying.player != nil {
            m.addItem(ClosureMenuItem(nowPlaying.playing ? "Pause" : "Play") { [weak self] in self?.nowPlaying.send("playpause") })
            m.addItem(ClosureMenuItem("Next Track") { [weak self] in self?.nowPlaying.send("next track") })
            m.addItem(.separator())
        }
        m.addItem(ClosureMenuItem("Refresh") { [weak self] in
            guard let self else { return }
            switch kind {
            case .weather: self.weather.refresh()
            case .github: self.github.refresh()
            case .ticktick: self.habits.refresh()
            case .reminders: self.reminders.refresh()
            case .nowplaying: self.nowPlaying.poll()
            default: break
            }
        })
        m.addItem(ClosureMenuItem("Quit Dock Overlay") { NSApp.terminate(nil) })
        return m
    }

    private func drawDebug(_ items: [DockItem]) {
        debugPanels.forEach { $0.orderOut(nil) }
        debugPanels = items.map { item in
            let p = OverlayPanel.make(level: 2)
            p.ignoresMouseEvents = true
            p.contentView = NSHostingView(rootView: Rectangle().strokeBorder(item.subrole == "AXSpacerDockItem" ? .yellow : .red, lineWidth: 1))
            p.setFrame(appKit(item.frame), display: true)
            p.orderFrontRegardless()
            return p
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = Overlay()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
