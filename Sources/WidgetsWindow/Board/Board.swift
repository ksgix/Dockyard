// The window the shortcut opens: the whole screen, blurred, with the widgets on it.
// It's created when you open it and destroyed when you close it, so a closed window
// costs nothing and nothing is drawn ahead of time.
import AppKit
import Combine
import SwiftUI

@MainActor
final class Board: NSObject, NSWindowDelegate {
    static let shared = Board()

    private var panel: BoardPanel?
    private var model: BoardModel?
    private var closing = false
    /// A file is being chosen: losing the keyboard to that isn't a reason to close.
    var waiting = false
    var isOpen: Bool { panel != nil && !closing }

    func start() {
        // Never leave it open over a sleeping or changed screen.
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { Board.shared.close(animated: false) }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Board.shared.close(animated: false) }
        }
    }

    func toggle() { isOpen ? close() : open() }

    func open() {
        if closing { tearDown() }
        guard panel == nil else { return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }

        let panel = BoardPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.delegate = self

        let model = BoardModel(items: ConfigStore.shared.items)
        let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        let blur = NSVisualEffectView(frame: root.bounds)
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        let host = BoardHost(rootView: BoardView(model: model))
        host.frame = root.bounds
        host.autoresizingMask = [.width, .height]
        host.sizingOptions = []
        blur.autoresizingMask = [.width, .height]
        // Beside the blur, not inside it: there, macOS blends text fields into the background.
        root.addSubview(blur)
        root.addSubview(host)
        panel.contentView = root
        panel.setFrame(screen.frame, display: false)
        self.panel = panel
        self.model = model

        Stores.shared.activate(model.items)
        model.follow()
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.24
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        model.reveal()
    }

    func close(animated: Bool = true) {
        guard let panel, !closing else { return }
        guard animated else { tearDown(); return }
        closing = true
        model?.leave()
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.2
            c.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }
        // By the clock: the animation doesn't say when it ends if the screen was locked meanwhile.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak panel] in
            // Reopened meanwhile: the new window isn't ours to close.
            if let self, self.closing, self.panel === panel { self.tearDown() }
        }
    }

    /// ⌘R: every widget reads its data again.
    @objc func refresh() {
        guard isOpen, let model, model.ripple() else { return }
        Stores.shared.refresh()
    }

    private func tearDown() {
        guard let panel else { return }
        closing = false
        model?.stop()
        model = nil
        self.panel = nil
        panel.delegate = nil
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
        Stores.shared.deactivate()
    }

    /// Another window took the keyboard (a permission prompt, Spotlight, our Settings):
    /// get out of its way.
    func windowDidResignKey(_ notification: Notification) { if !waiting { close() } }

    func waitingEnded() {
        waiting = false
        panel?.makeKeyAndOrderFront(nil)
    }

    /// ⌘E: move, resize, add and remove widgets right here.
    @objc func edit() {
        if let model, isOpen { model.edit(!model.editing) }
    }

    /// Opens ready to edit.
    func openEditing() {
        open()
        model?.edit(true)
    }

    func escape() {
        guard let model, model.editing else { close(); return }
        if model.adding { model.add(false) } else if LayoutEditor.shared.selected != nil { LayoutEditor.shared.selected = nil } else { model.edit(false) }
    }

    /// What the keys do when no text field wants them. False: nothing.
    func key(_ event: NSEvent) -> Bool {
        guard let model, isOpen, event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        let editor = LayoutEditor.shared
        switch event.keyCode {
        case 123, 124:
            let to = editor.page + (event.keyCode == 124 ? 1 : -1)
            guard editor.pages.indices.contains(to) else { return false }
            editor.go(to)
            return true
        case 51, 117:
            guard model.editing, let id = editor.selected else { return false }
            editor.remove(id)
            return true
        default: return false
        }
    }
}

/// Takes the keyboard without bringing Widgets Window to the front.
final class BoardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { Board.shared.escape() }
    override func keyDown(with event: NSEvent) { if !Board.shared.key(event) { super.keyDown(with: event) } }
    @objc func undo(_ sender: Any?) { LayoutEditor.shared.undo() }
    @objc func redo(_ sender: Any?) { LayoutEditor.shared.redo() }
    /// The default keeps windows below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class BoardHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Which widgets exist yet. A widget's view is created when it's added to `shown`.
@MainActor
final class BoardModel: ObservableObject {
    @Published private(set) var items: [BoardItem]
    @Published private(set) var layout: BoardLayout
    @Published private(set) var shown: Set<String> = []
    @Published private(set) var leaving = false
    /// Counts the refreshes; each one sends a ripple through the widgets.
    @Published private(set) var ripples = 0
    private var rippled = Date.distantPast
    private var task: Task<Void, Never>?
    @Published private(set) var page = ConfigStore.shared.config.page
    /// Which way the pages went, for their entrance.
    @Published private(set) var forward = true
    @Published private(set) var editing = false
    /// The gallery is open.
    @Published private(set) var adding = false
    private var watch: AnyCancellable?

    func edit(_ on: Bool) {
        guard on != editing else { return }
        LayoutEditor.shared.selected = nil
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            editing = on
            if !on { adding = false }
        }
    }

    func add(_ on: Bool) { withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) { adding = on; if on { LayoutEditor.shared.selected = nil } } }

    /// Follows the settings: an edit, another page, or an option.
    func follow() {
        watch = ConfigStore.shared.$config.dropFirst().removeDuplicates { $0.pages == $1.pages && $0.page == $1.page }.sink { [weak self] c in
            MainActor.assumeIsolated { self?.changed(c) }
        }
    }

    private func changed(_ c: Config) {
        guard c.pages.indices.contains(c.page) else { return }
        let new = c.pages[c.page].items, turned = c.page != page
        forward = c.page >= page
        if turned {
            task?.cancel()
            withAnimation(.easeIn(duration: 0.16)) { shown = [] }
            page = c.page
        }
        items = new
        layout = BoardLayout(new)
        if turned { reveal(after: 150) } else if shown != Set(new.map(\.id)) { shown.formUnion(new.map(\.id)) }
        // The new value isn't in the store yet.
        DispatchQueue.main.async { if Stores.shared.active { Stores.shared.activate(new) } }
    }

    init(items: [BoardItem]) {
        self.items = items
        layout = BoardLayout(items)
    }

    /// Brings the widgets into focus one after another, spreading from the top left.
    func reveal(after wait: Int = 70) {
        let order = items.map(\.id).sorted { key($0) < key($1) }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(wait))
            for id in order {
                guard let self, !Task.isCancelled else { return }
                withAnimation(calm ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.82)) {
                    _ = self.shown.insert(id)
                }
                try? await Task.sleep(for: .milliseconds(calm ? 0 : 45))
            }
        }
    }

    /// False when the last one was only just now, as when ⌘R is held down.
    func ripple() -> Bool {
        guard Date().timeIntervalSince(rippled) > 1 else { return false }
        rippled = Date()
        ripples += 1
        return true
    }

    /// How long after ⌘R the ripple reaches a widget.
    func rippleDelay(_ id: String) -> Double {
        let f = layout.frames[id] ?? .zero
        return Double((f.midX + f.midY) / max(1, layout.size.width + layout.size.height)) * 0.45
    }

    private func key(_ id: String) -> CGFloat {
        let f = layout.frames[id] ?? .zero
        return f.minX + f.minY * 1.2
    }

    /// Everything at once, without animation (for snapshots).
    func showAll() { shown = Set(items.map(\.id)) }

    func leave() {
        task?.cancel()
        withAnimation(.easeIn(duration: 0.2)) { leaving = true }
    }

    func stop() {
        task?.cancel()
        watch = nil
        shown = []
    }
}
