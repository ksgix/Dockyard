import SwiftUI

struct BoardView: View {
    @ObservedObject var model: BoardModel

    var body: some View {
        GeometryReader { g in
            let layout = model.layout
            let scale = layout.scale(in: g.size)
            ZStack {
                // A click on empty space closes the window.
                Color.black.opacity(0.22)
                    .contentShape(Rectangle())
                    .onTapGesture { Board.shared.close() }
                if model.kinds.isEmpty {
                    VStack(spacing: 14) {
                        Text("All widgets are switched off").font(.system(size: 22, weight: .semibold))
                        Button("Choose widgets") { SettingsWindowController.shared.show(tab: .widgets) }.controlSize(.large)
                    }
                    .foregroundStyle(.white)
                }
                ZStack(alignment: .topLeading) {
                    ForEach(model.kinds) { kind in
                        if let f = layout.frames[kind], model.shown.contains(kind) {
                            BoardTile(kind: kind)
                                .frame(width: f.width * scale, height: f.height * scale)
                                .modifier(Ripple(count: model.ripples, delay: model.rippleDelay(kind)))
                                .transition(.focus)
                                .offset(x: f.minX * scale, y: f.minY * scale)
                        }
                    }
                }
                .environment(\.unit, scale)
                .frame(width: layout.size.width * scale, height: layout.size.height * scale, alignment: .topLeading)
                .scaleEffect(model.leaving ? 1.05 : 1)
                .blur(radius: model.leaving ? 14 : 0)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}

/// Coming into focus: from large, soft and clear to sharp. With Reduce Motion, only a fade.
private struct Focus: ViewModifier {
    let away: Double
    @Environment(\.accessibilityReduceMotion) private var calm

    func body(content: Content) -> some View {
        content
            .scaleEffect(calm ? 1 : 1 + 0.16 * away)
            .blur(radius: calm ? 0 : 22 * away)
            .opacity(1 - away)
    }
}

/// Answers ⌘R: the widgets dip and come back one after another. With Reduce Motion they only dim.
private struct Ripple: ViewModifier {
    let count: Int
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var calm

    func body(content: Content) -> some View {
        let calm = calm
        return content.keyframeAnimator(initialValue: 0.0, trigger: count) { view, dip in
            view.scaleEffect(calm ? 1 : 1 - 0.045 * dip).opacity(1 - 0.35 * max(0, dip))
        } keyframes: { _ in
            LinearKeyframe(0, duration: max(0.01, delay))
            CubicKeyframe(1, duration: 0.14)
            SpringKeyframe(0, duration: 0.5, spring: .init(response: 0.4, dampingRatio: 0.6))
        }
    }
}

private extension AnyTransition {
    static var focus: AnyTransition { .modifier(active: Focus(away: 1), identity: Focus(away: 0)) }
}
