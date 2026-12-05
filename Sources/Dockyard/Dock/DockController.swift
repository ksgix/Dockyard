import AppKit
import SwiftUI
import Combine

/// Borderless, non-activating panel that floats at the Dock's window level on every Space.
final class DockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Tracks UI state shared across the dock (e.g. whether a popover is open, so autohide waits).
@MainActor
final class DockUIState: ObservableObject {
    static let shared = DockUIState()
    @Published var openPopovers = 0
}

@MainActor
final class DockController {
    private let panel: DockPanel
    private var contentSize = CGSize(width: 600, height: 90)
    private var isHidden = false
    private var manuallyHidden = false
    private var lastInside = Date()
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()

    init() {
        panel = DockPanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 90),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        let root = DockRootView { [weak self] size in
            Task { @MainActor in self?.contentSizeChanged(size) }
        }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.layout(animated: false) }
        }

        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickAutohide() }
        }

        ConfigStore.shared.$config
            .map(\.autohide)
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.isHidden = false
                    self?.layout(animated: true)
                }
            }
            .store(in: &cancellables)
    }

    func show() {
        layout(animated: false)
        panel.orderFrontRegardless()
    }

    /// Debug aid: `Dockyard --snapshot /path/out.png` renders the dock to a PNG.
    func snapshot(to path: String) {
        guard let view = panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    func toggleVisible() {
        manuallyHidden.toggle()
        if manuallyHidden { panel.orderOut(nil) } else { show() }
    }

    private var screen: NSScreen? {
        // The first screen is the one with the menu bar, where the Dock normally lives.
        NSScreen.screens.first ?? NSScreen.main
    }

    private func contentSizeChanged(_ size: CGSize) {
        guard size.width > 0, size.height > 0, size != contentSize else { return }
        contentSize = size
        layout(animated: false)
    }

    private func targetFrame() -> NSRect {
        guard let sf = screen?.frame else { return panel.frame }
        let x = (sf.midX - contentSize.width / 2).rounded()
        let y = isHidden ? sf.minY - contentSize.height + 1 : sf.minY
        return NSRect(x: x, y: y, width: contentSize.width, height: contentSize.height)
    }

    private func layout(animated: Bool) {
        let frame = targetFrame()
        panel.ignoresMouseEvents = isHidden
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
                panel.animator().alphaValue = isHidden ? 0 : 1
            }
        } else {
            panel.setFrame(frame, display: true)
            panel.alphaValue = isHidden ? 0 : 1
        }
    }

    private func tickAutohide() {
        guard !manuallyHidden else { return }
        guard ConfigStore.shared.config.autohide else {
            if isHidden { isHidden = false; layout(animated: true) }
            return
        }
        guard let sf = screen?.frame else { return }
        let mouse = NSEvent.mouseLocation

        if isHidden {
            let nearEdge = mouse.y <= sf.minY + 2 && mouse.x >= sf.minX && mouse.x <= sf.maxX
            if nearEdge {
                isHidden = false
                lastInside = Date()
                layout(animated: true)
            }
        } else {
            let inside = panel.frame.insetBy(dx: -8, dy: -8).contains(mouse)
                || DockUIState.shared.openPopovers > 0
            if inside {
                lastInside = Date()
            } else if Date().timeIntervalSince(lastInside) > 0.7 {
                isHidden = true
                layout(animated: true)
            }
        }
    }
}
