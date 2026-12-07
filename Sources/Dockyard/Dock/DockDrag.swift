// Drag to rearrange, drag off to remove: like items in Apple's Dock.
//
// While you drag, a copy of the item follows the pointer in its own little window and
// the bar opens a gap where it would land. Let go over the bar to move it there, or
// away from the bar to remove it (with the Dock's "poof").
import AppKit
import SwiftUI

enum DockItemID: Hashable {
    case app(String)
    case card(WidgetKind)

    var key: String {
        switch self {
        case .app(let id): "app:\(id)"
        case .card(let kind): "card:\(kind.rawValue)"
        }
    }
}

/// Item frames in the dock window (SwiftUI global space: top-left origin).
struct ItemFramesKey: PreferenceKey {
    static var defaultValue: [DockItemID: CGRect] = [:]
    static func reduce(value: inout [DockItemID: CGRect], nextValue: () -> [DockItemID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Reports this item's frame and makes it draggable.
    func dockItem(_ id: DockItemID, ghost: @escaping () -> AnyView) -> some View {
        modifier(DockItemModifier(id: id, ghost: ghost))
    }
}

private struct DockItemModifier: ViewModifier {
    let id: DockItemID
    let ghost: () -> AnyView
    @ObservedObject private var drag = DockDrag.shared

    func body(content: Content) -> some View {
        let dragging = drag.item == id
        content
            .background(GeometryReader { g in
                Color.clear.preference(key: ItemFramesKey.self, value: [id: g.frame(in: .global)])
            })
            .opacity(dragging ? 0 : 1)
            .simultaneousGesture(
                DragGesture(minimumDistance: 5, coordinateSpace: .global)
                    .onChanged { _ in
                        if drag.item == nil { drag.begin(id, ghost: ghost()) } else { drag.update() }
                    }
                    .onEnded { _ in drag.end() }
            )
    }
}

@MainActor
final class DockDrag: ObservableObject {
    static let shared = DockDrag()

    /// What's being dragged, or nil.
    @Published private(set) var item: DockItemID?
    /// Where it would land in its own group (apps or cards); nil while it's off the bar.
    @Published private(set) var target: Int?

    weak var panel: NSPanel?
    var frames: [DockItemID: CGRect] = [:]
    /// The bar's frame in the dock window (top-left origin).
    var barRect: CGRect = .zero

    private let ghostPanel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 5)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return p
    }()
    private let ghostState = GhostState()
    private var grab = CGPoint.zero          // pointer offset inside the item
    private var watchdog: Timer?

    // MARK: Order while dragging

    /// The group's IDs as they should be drawn now: the dragged item moved to the target,
    /// or left in place (and drawn collapsed) while it's off the bar.
    func arranged(_ ids: [DockItemID]) -> [DockItemID] {
        guard let item, let from = ids.firstIndex(of: item), let target else { return ids }
        var out = ids
        out.remove(at: from)
        out.insert(item, at: min(target, out.count))
        return out
    }

    /// True while the dragged item is off the bar, so its slot should close up.
    func isCollapsed(_ id: DockItemID) -> Bool { item == id && target == nil }

    // MARK: Drag lifecycle

    func begin(_ id: DockItemID, ghost: AnyView) {
        guard let panel, let frame = frames[id] else { return }
        item = id
        CardPopover.shared.hide(force: true)
        DockUIState.shared.dragging = true
        let mouse = NSEvent.mouseLocation
        let origin = screenRect(frame, in: panel)
        grab = CGPoint(x: mouse.x - origin.minX, y: mouse.y - origin.minY)

        ghostState.removing = false
        let host = NSHostingView(rootView: GhostView(state: ghostState, content: ghost))
        host.frame.size = NSSize(width: frame.width + 40, height: frame.height + 34)
        ghostPanel.contentView = host
        ghostPanel.setContentSize(host.frame.size)
        update()
        ghostPanel.orderFrontRegardless()

        // If the mouse-up never reaches the gesture (the view was rebuilt), finish anyway.
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            Task { @MainActor in
                if NSEvent.pressedMouseButtons & 1 == 0 { DockDrag.shared.end() }
            }
        }
    }

    func update() {
        guard let item, let panel else { return }
        let mouse = NSEvent.mouseLocation
        // Keep the grabbed point under the pointer. The ghost window has 20 pt of room on
        // each side and 34 pt on top for the "Remove" label.
        ghostPanel.setFrameOrigin(NSPoint(x: mouse.x - grab.x - 20, y: mouse.y - grab.y))

        let window = panel.frame
        let bar = barRect.isEmpty ? window : CGRect(x: window.minX + barRect.minX, y: window.maxY - barRect.maxY,
                                                    width: barRect.width, height: barRect.height)
        let onBar = mouse.y < bar.maxY + 24 && mouse.x > bar.minX - 30 && mouse.x < bar.maxX + 30
        let newTarget = onBar ? insertionIndex(for: item, mouseX: mouse.x - window.minX) : nil
        if newTarget != target {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { target = newTarget }
        }
        let removing = !onBar && canRemove(item)
        if removing != ghostState.removing { (removing ? NSCursor.disappearingItem : NSCursor.arrow).set() }
        ghostState.removing = removing
    }

    func end() {
        guard let item else { return }
        watchdog?.invalidate()
        watchdog = nil
        if let target {
            commit(item, to: target)
            ghostPanel.orderOut(nil)
        } else if canRemove(item) {
            // Lift and fade, then remove.
            let ghost = ghostPanel
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.2
                ghost.animator().alphaValue = 0
                ghost.animator().setFrameOrigin(NSPoint(x: ghost.frame.minX, y: ghost.frame.minY + 16))
            }, completionHandler: {
                Task { @MainActor in
                    ghost.orderOut(nil)
                    ghost.alphaValue = 1
                    ghost.contentView = nil
                }
            })
            remove(item)
        } else {
            ghostPanel.orderOut(nil)
        }
        NSCursor.arrow.set()
        if target != nil || !canRemove(item) { ghostPanel.contentView = nil }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            self.item = nil
            self.target = nil
        }
        DockUIState.shared.dragging = false
    }

    // MARK: Helpers

    private func group(of id: DockItemID) -> [DockItemID] {
        let config = ConfigStore.shared.config
        switch id {
        case .app: return config.pinnedApps.filter { AppsModel.shared.app(for: $0) != nil && !AppsModel.shared.coveredByCard($0) }.map { .app($0) }
        case .card: return config.widgets.filter(\.enabled).map { .card($0.kind) }
        }
    }

    /// Counts the other items of the group whose middle is left of the pointer.
    private func insertionIndex(for item: DockItemID, mouseX: CGFloat) -> Int? {
        let others = group(of: item).filter { $0 != item }
        guard group(of: item).contains(item) else { return nil }
        return others.filter { id in (frames[id].map { $0.midX < mouseX }) ?? false }.count
    }

    private func canRemove(_ id: DockItemID) -> Bool { group(of: id).contains(id) }

    private func commit(_ item: DockItemID, to index: Int) {
        let store = ConfigStore.shared
        switch item {
        case .app(let id):
            var visible = group(of: item).compactMap { if case .app(let a) = $0 { a } else { nil } }
            visible.removeAll { $0 == id }
            visible.insert(id, at: min(index, visible.count))
            // Apps not in the bar right now (not installed, or Spotify behind its card) keep their place.
            let shown = Set(visible)
            var next = visible.makeIterator()
            store.config.pinnedApps = store.config.pinnedApps.compactMap { shown.contains($0) ? next.next() : $0 }
        case .card(let kind):
            var on = store.config.widgets.filter(\.enabled)
            let off = store.config.widgets.filter { !$0.enabled }
            guard let from = on.firstIndex(where: { $0.kind == kind }) else { return }
            let entry = on.remove(at: from)
            on.insert(entry, at: min(index, on.count))
            store.config.widgets = on + off
        }
    }

    private func remove(_ item: DockItemID) {
        switch item {
        case .app(let id): AppsModel.shared.unpin(id)
        case .card(let kind): DockActions.removeCard(kind)
        }
    }

    private func screenRect(_ r: CGRect, in panel: NSPanel) -> CGRect {
        CGRect(x: panel.frame.minX + r.minX, y: panel.frame.maxY - r.maxY, width: r.width, height: r.height)
    }
}

private final class GhostState: ObservableObject {
    @Published var removing = false
}

/// The copy that follows the pointer, with a "Remove" label once it's off the bar.
private struct GhostView: View {
    @ObservedObject var state: GhostState
    let content: AnyView

    var body: some View {
        VStack(spacing: 6) {
            Text("Remove")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(Capsule().fill(Color.black.opacity(0.75)))
                .opacity(state.removing ? 1 : 0)
                .frame(height: 22)
            content
                .opacity(state.removing ? 0.55 : 0.92)
                .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.easeOut(duration: 0.15), value: state.removing)
    }
}

/// Changes made from menus or drags.
@MainActor
enum DockActions {
    static func removeCard(_ kind: WidgetKind) {
        guard let i = ConfigStore.shared.config.widgets.firstIndex(where: { $0.kind == kind }) else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            ConfigStore.shared.config.widgets[i].enabled = false
        }
    }

    static func addCard(_ kind: WidgetKind) {
        var widgets = ConfigStore.shared.config.widgets
        guard let i = widgets.firstIndex(where: { $0.kind == kind }) else { return }
        var entry = widgets.remove(at: i)
        entry.enabled = true
        // New cards go at the end of the ones already showing.
        let lastOn = widgets.lastIndex(where: \.enabled).map { $0 + 1 } ?? 0
        widgets.insert(entry, at: lastOn)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            ConfigStore.shared.config.widgets = widgets
        }
        Cards.shared.refresh(kind)
    }
}
