// The mini window above a card: it opens when the pointer rests on a card and closes
// when it leaves (unless it moves into the mini window). A click on a card keeps it
// open until you click the card again or anywhere else.
import AppKit
import SwiftUI

@MainActor
final class CardPopover {
    static let shared = CardPopover()

    weak var dockPanel: NSPanel?
    private(set) var kind: WidgetKind?
    private var pinned = false
    private var overCard: WidgetKind?
    private var overWindow = false
    private var pending: DispatchWorkItem?
    private var clickMonitor: Any?

    private let panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 3)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        return p
    }()

    // MARK: Events from cards

    func hover(_ kind: WidgetKind, _ inside: Bool) {
        if inside { overCard = kind } else if overCard == kind { overCard = nil }
        guard !DockUIState.shared.dragging else { return }
        if inside {
            if self.kind != kind, !pinned { schedule(0.35) { $0.show(kind) } }
            else { pending?.cancel() }
        } else {
            schedule(0.3) { $0.hideIfLeft() }
        }
    }

    func click(_ kind: WidgetKind) {
        if self.kind == kind, pinned { hide(force: true); return }
        show(kind)
        pinned = true
    }

    // MARK: Show / hide

    private func schedule(_ delay: Double, _ work: @escaping @MainActor (CardPopover) -> Void) {
        pending?.cancel()
        let item = DispatchWorkItem { Task { @MainActor in work(CardPopover.shared) } }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func hideIfLeft() {
        if overCard == nil, !overWindow, !pinned { hide(force: true) }
    }

    private func show(_ kind: WidgetKind) {
        pending?.cancel()
        pinned = false
        let content = CardDetail(kind: kind)
            .background(Frosted())
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
            .onHover { inside in
                Task { @MainActor in
                    let p = CardPopover.shared
                    p.overWindow = inside
                    if !inside { p.schedule(0.3) { $0.hideIfLeft() } }
                }
            }
        let host = FirstClickHost(rootView: AnyView(content))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        self.kind = kind
        position()
        panel.orderFrontRegardless()
        DockUIState.shared.popoverOpen = true

        if clickMonitor == nil {
            // A click in another app closes the mini window.
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
                Task { @MainActor in CardPopover.shared.hide(force: true) }
            }
        }
    }

    /// Centres the mini window above its card, kept on screen. Called again when the bar moves.
    func position() {
        guard let kind, let dock = dockPanel, let host = panel.contentView,
              let card = DockDrag.shared.frames[.card(kind)] else { return }
        let size = host.fittingSize
        let screen = dock.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        let midX = dock.frame.minX + card.midX
        let x = min(max(midX - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8)
        let cardTop = dock.frame.maxY - card.minY
        panel.setFrame(NSRect(x: x.rounded(), y: (cardTop + 12).rounded(), width: size.width, height: size.height), display: true)
    }

    func hide(force: Bool = false) {
        pending?.cancel()
        guard kind != nil, force || (!overWindow && overCard == nil) else { return }
        panel.orderOut(nil)
        panel.contentView = nil
        kind = nil
        pinned = false
        overWindow = false
        DockUIState.shared.popoverOpen = false
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
    }
}

/// Lets the first click on a button in the mini window work without activating Dockyard first.
final class FirstClickHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
