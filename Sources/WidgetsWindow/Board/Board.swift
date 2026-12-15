// The window the shortcut opens: the whole screen, blurred, with the widgets on it.
// It's created when you open it and destroyed when you close it, so a closed window
// costs nothing and nothing is drawn ahead of time.
import AppKit
import SwiftUI

@MainActor
final class Board: NSObject, NSWindowDelegate {
    static let shared = Board()

    private var panel: BoardPanel?
    private var model: BoardModel?
    private var closing = false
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

        let model = BoardModel(kinds: ConfigStore.shared.enabled)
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

        Stores.shared.activate()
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
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.2
            c.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak panel] in
            MainActor.assumeIsolated {
                // Reopened meanwhile: the new window isn't ours to close.
                if let self, self.closing, self.panel === panel { self.tearDown() }
            }
        })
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
    func windowDidResignKey(_ notification: Notification) { close() }
}

/// Takes the keyboard without bringing Widgets Window to the front.
final class BoardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { Board.shared.close() }
    /// The default keeps windows below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class BoardHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Which widgets exist yet. A widget's view is created when it's added to `shown`.
@MainActor
final class BoardModel: ObservableObject {
    let kinds: [BoardKind]
    let layout: BoardLayout
    @Published private(set) var shown: Set<BoardKind> = []
    @Published private(set) var leaving = false
    /// Counts the refreshes; each one sends a ripple through the widgets.
    @Published private(set) var ripples = 0
    private var rippled = Date.distantPast
    private var task: Task<Void, Never>?

    init(kinds: [BoardKind]) {
        self.kinds = kinds
        layout = BoardLayout(kinds)
    }

    /// Brings the widgets into focus one after another, spreading from the top left.
    func reveal() {
        let order = kinds.sorted { key($0) < key($1) }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(70))
            for kind in order {
                guard let self, !Task.isCancelled else { return }
                withAnimation(calm ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.82)) {
                    _ = self.shown.insert(kind)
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
    func rippleDelay(_ kind: BoardKind) -> Double {
        let f = layout.frames[kind] ?? .zero
        return Double((f.midX + f.midY) / max(1, layout.size.width + layout.size.height)) * 0.45
    }

    private func key(_ kind: BoardKind) -> CGFloat {
        let f = layout.frames[kind] ?? .zero
        return f.minX + f.minY * 1.2
    }

    /// Everything at once, without animation (for snapshots).
    func showAll() { shown = Set(kinds) }

    func leave() {
        task?.cancel()
        withAnimation(.easeIn(duration: 0.2)) { leaving = true }
    }

    func stop() {
        task?.cancel()
        shown = []
    }
}
