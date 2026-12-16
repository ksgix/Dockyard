// The widgets in their places. While editing, they can be dragged, resized and removed, and the
// ones in the way move aside as you go. Used by the window and by Settings.
import SwiftUI

struct BoardCanvas<Wrapped: View>: View {
    let items: [BoardItem]
    var shown: Set<String>?
    let scale: CGFloat
    var stores = Stores.shared
    var editing = false
    /// What the window adds to each widget: its entrance and ripple.
    @ViewBuilder var wrap: (BoardItem, BoardTile) -> Wrapped
    @ObservedObject private var editor = LayoutEditor.shared
    @State private var drag: Drag?
    @State private var over: String?
    @Environment(\.accessibilityReduceMotion) private var calm

    private struct Drag {
        var id: String, from: GridRect, resizing: Bool
        var by = CGSize.zero
        /// Where it would land, and everything else with it. Nil when there's no room.
        var to: GridRect, then: [BoardItem]?
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if editing, let d = drag {
                let f = scaled(BoardLayout.rect(d.to))
                RoundedRectangle(cornerRadius: 26 * scale, style: .continuous)
                    .fill((d.then == nil ? Color.red : .white).opacity(0.12))
                    .strokeBorder((d.then == nil ? Color.red : .white).opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .frame(width: f.width, height: f.height).offset(x: f.minX, y: f.minY)
            }
            ForEach(drag?.then ?? items) { item in
                if shown?.contains(item.id) ?? true { place(item) }
            }
        }
        .environment(\.unit, scale)
    }

    private func place(_ item: BoardItem) -> some View {
        let held = drag?.id == item.id
        let f = held ? heldFrame : scaled(BoardLayout.rect(item.at))
        return wrap(item, BoardTile(item: item, stores: stores, still: editing))
            .frame(width: f.width, height: f.height)
            .allowsHitTesting(!editing)
            .overlay { if editing { handles(item) } }
            .shadow(color: .black.opacity(held ? 0.45 : 0), radius: held ? 24 : 0, y: held ? 12 : 0)
            .offset(x: f.minX, y: f.minY)
            .zIndex(held ? 10 : 0)
            .animation(held || calm ? nil : .spring(response: 0.34, dampingFraction: 0.8), value: item.at)
    }

    private var heldFrame: CGRect {
        guard let d = drag else { return .zero }
        var f = scaled(BoardLayout.rect(d.from))
        guard d.resizing else { return f.offsetBy(dx: d.by.width, dy: d.by.height) }
        let spec = editor.item(d.id)?.spec
        let least: WidgetSpec.Size = spec?.least ?? (1, 1), most: WidgetSpec.Size = spec?.most ?? (BoardGrid.columns, BoardGrid.rows)
        f.size.width = min(BoardLayout.length(most.w) * scale, max(BoardLayout.length(least.w) * scale, f.width + d.by.width))
        f.size.height = min(BoardLayout.length(most.h) * scale, max(BoardLayout.length(least.h) * scale, f.height + d.by.height))
        return f
    }

    private func scaled(_ r: CGRect) -> CGRect { r.applying(CGAffineTransform(scaleX: scale, y: scale)) }

    // MARK: Handles

    private func handles(_ item: BoardItem) -> some View {
        let on = editor.selected == item.id
        // On a small canvas the knobs would cover the widgets.
        let knobs = scale > 0.62 || on || over == item.id
        // Readable on a small canvas too.
        let s = max(0.75, min(1.1, scale))
        return RoundedRectangle(cornerRadius: 26 * scale, style: .continuous)
            .fill(.white.opacity(0.001))
            .strokeBorder(on ? Color.accentColor : .white.opacity(0.35), lineWidth: on ? 3 : 1.5)
            .contentShape(Rectangle())
            .gesture(mover(item, resizing: false))
            .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { editor.selected = on ? nil : item.id } }
            .overlay(alignment: .topLeading) {
                Button { editor.remove(item.id) } label: { knob("xmark", s) }
                    .buttonStyle(PressScale()).help("Remove").accessibilityLabel("Remove \(item.spec?.title ?? "widget")")
                    .offset(x: -8 * s, y: -8 * s).opacity(knobs ? 1 : 0)
            }
            .overlay(alignment: .bottomTrailing) {
                if resizes(item) {
                    knob("arrow.up.left.and.arrow.down.right", s)
                        .contentShape(Circle().inset(by: -8))
                        .gesture(mover(item, resizing: true)).help("Drag to resize")
                        .offset(x: 8 * s, y: 8 * s).opacity(knobs ? 1 : 0)
                }
            }
            .onHover { h in if h { over = item.id } else if over == item.id { over = nil } }
            .contextMenu {
                Button("Options") { editor.selected = item.id }
                Button("Duplicate") { editor.duplicate(item.id) }
                if editor.pages.count > 1 {
                    Menu("Move to") {
                        ForEach(editor.pages.indices.filter { $0 != editor.page }, id: \.self) { p in Button(editor.title(p)) { editor.move(item.id, toPage: p) } }
                    }
                }
                Divider()
                Button("Remove", role: .destructive) { editor.remove(item.id) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(item.spec?.title ?? "Widget")
            .accessibilityAction(named: "Options") { editor.selected = item.id }
    }

    private func knob(_ symbol: String, _ s: CGFloat) -> some View {
        Image(systemName: symbol).font(.system(size: 10 * s, weight: .bold)).foregroundStyle(.black)
            .frame(width: 24 * s, height: 24 * s).background(.white, in: Circle())
            .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
    }

    private func resizes(_ item: BoardItem) -> Bool { item.spec.map { $0.least != $0.most } ?? false }

    private func mover(_ item: BoardItem, resizing: Bool) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { g in
                var d = drag ?? Drag(id: item.id, from: item.at, resizing: resizing, to: item.at, then: items)
                guard d.id == item.id else { return }
                d.by = g.translation
                let step = BoardLayout.step * scale
                let dx = Int((g.translation.width / step).rounded()), dy = Int((g.translation.height / step).rounded())
                var to = d.from
                if d.resizing {
                    let size: WidgetSpec.Size = editor.item(d.id)?.spec?.clamped(d.from.w + dx, d.from.h + dy) ?? (d.from.w, d.from.h)
                    to.w = min(size.w, BoardGrid.columns - to.x); to.h = min(size.h, BoardGrid.rows - to.y)
                } else {
                    to.x = min(BoardGrid.columns - to.w, max(0, to.x + dx)); to.y = min(BoardGrid.rows - to.h, max(0, to.y + dy))
                }
                // Only when it's over another cell: working out who moves isn't free.
                if to != d.to { d.to = to; d.then = BoardGrid.put(d.id, at: to, in: items) }
                drag = d
            }
            .onEnded { _ in
                guard let d = drag else { return }
                withAnimation(calm ? nil : .spring(response: 0.34, dampingFraction: 0.8)) {
                    drag = nil
                    if d.to != d.from { editor.put(d.id, at: d.to) }
                }
            }
    }
}
