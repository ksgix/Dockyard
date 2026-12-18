// What a widget does while the pointer is over it: it leans away under the pointer, like
// a card pressed on one side, and catches a soft light there. Nothing runs while the
// pointer is still.
import SwiftUI

/// The pointer, for widgets that answer it in their own way. Read it in small views: they
/// update with every mouse move.
struct Hover: Equatable {
    var over = false
    /// -1...1 from the widget's centre, y down.
    var spot = CGPoint.zero
    var calm = false
    /// Over the widget, and allowed to move things.
    var moves: Bool { over && !calm }
}

private struct HoverKey: EnvironmentKey { static let defaultValue = Hover() }

extension EnvironmentValues {
    var hover: Hover {
        get { self[HoverKey.self] }
        set { self[HoverKey.self] = newValue }
    }
}

struct PointerLight: ViewModifier {
    let shape: TileShape
    var off = false
    /// Where the pointer is: -1...1 from the centre, both ways. Stays put after it leaves,
    /// so the light fades where it was.
    @State private var spot = CGPoint.zero
    @State private var over = false
    @State private var raised = false
    @Environment(\.unit) private var u
    @Environment(\.edge) private var edge
    @Environment(\.accessibilityReduceMotion) private var calm

    func body(content: Content) -> some View {
        let lean = over && !off && !calm && ConfigStore.shared.config.tilt ? 1.0 : 0
        GeometryReader { g in
            content
                .environment(\.hover, Hover(over: over, spot: spot, calm: calm))
                .overlay { light(g.size).allowsHitTesting(false) }
                .rotation3DEffect(.degrees(5 * spot.x * lean), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .rotation3DEffect(.degrees(-5 * spot.y * lean), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                .scaleEffect(1 + 0.015 * lean)
                // Outside the lean, so the widget doesn't move under its own measurement.
                .frame(width: g.size.width, height: g.size.height)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        let to = CGPoint(x: min(1, max(-1, p.x / max(1, g.size.width) * 2 - 1)),
                                         y: min(1, max(-1, p.y / max(1, g.size.height) * 2 - 1)))
                        // Every redraw reports the pointer again; answering those would never end.
                        guard !over || abs(to.x - spot.x) + abs(to.y - spot.y) > 0.004 else { return }
                        // Arriving: the light appears here rather than sliding over.
                        if !over { spot = to }
                        withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.8)) { spot = to; over = true }
                    case .ended:
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { over = false }
                    }
                }
        }
        // The cover's light falls behind the widgets next to it.
        .onPreferenceChange(RaisedKey.self) { on in MainActor.assumeIsolated { raised = on } }
        .zIndex(raised ? 2 : over ? 1 : shape == .cover ? -1 : 0)
    }

    /// Ready-made glows that slide under the pointer: moving one is far cheaper than
    /// drawing a new gradient for every frame.
    private func light(_ size: CGSize) -> some View {
        ZStack {
            if shape == .page {
                // Paper can't get any whiter, so the rest of the page dims instead.
                glow([.clear, .black.opacity(0.13), .black.opacity(0.13)], reach: max(size.width, size.height) * 2, size).clipShape(outline)
            } else {
                glow([.white.opacity(0.16), .white.opacity(0.05), .clear], reach: 270 * u, size).clipShape(outline)
                // The edge nearest the pointer catches the most.
                glow([.white.opacity(0.75), .clear], reach: 230 * u, size).mask(outline.stroke(lineWidth: 3 * u)).clipShape(outline)
            }
        }
        .opacity(over && !off ? 1 : 0)
    }

    private func glow(_ colors: [Color], reach: CGFloat, _ size: CGSize) -> some View {
        Color.clear.overlay {
            Rectangle().fill(RadialGradient(colors: colors, center: .center, startRadius: 0, endRadius: reach))
                .frame(width: reach * 2, height: reach * 2)
                .offset(x: spot.x * size.width / 2, y: spot.y * size.height / 2)
        }
    }

    /// The widget's own outline.
    private var outline: AnyShape {
        switch shape {
        case .circle: AnyShape(Circle())
        case .sky: AnyShape(RoundedRectangle(cornerRadius: 34 * edge, style: .continuous))
        case .cover: AnyShape(RoundedRectangle(cornerRadius: 14 * edge, style: .continuous))
        case .page: AnyShape(RoundedRectangle(cornerRadius: 10 * edge, style: .continuous))
        case .card: AnyShape(RoundedRectangle(cornerRadius: 26 * edge, style: .continuous))
        }
    }
}
