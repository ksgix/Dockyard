// Turning the calendar's pages. The bottom right corner turns to the next day and the top
// left one back. Click a corner, or take hold of it and pull: the paper folds where it would.
import AppKit
import SwiftUI

enum PageSide {
    case next, back
    var step: Int { self == .next ? 1 : -1 }
    var alignment: Alignment { self == .next ? .bottomTrailing : .topLeading }
}

/// A page with its corner pulled inwards. The crease runs halfway between where the corner
/// was and where it is now.
struct PageFold {
    let corner: CGPoint
    /// From the corner into the page, one long.
    let dx: CGFloat, dy: CGFloat
    /// From the corner to the crease.
    let depth: CGFloat
    /// 0 lying flat, 1 turned over completely.
    let progress: Double

    /// `pull`: how far the corner has moved into the page, in both directions. `bend` tilts the
    /// crease on the way, as a hand does.
    init?(in r: CGRect, side: PageSide, pull: CGSize, bend: Double = 0) {
        let length = hypot(pull.width, pull.height)
        guard length > 1.5 else { return nil }
        progress = min(1, length / Self.whole(r.size))
        let angle = min(1.45, max(0.12, atan2(pull.height, pull.width) - 0.3 * bend * sin(.pi * progress)))
        let sign: CGFloat = side == .next ? -1 : 1
        corner = side == .next ? CGPoint(x: r.maxX, y: r.maxY) : CGPoint(x: r.minX, y: r.minY)
        dx = sign * cos(angle)
        dy = sign * sin(angle)
        depth = length / 2
    }

    /// How far the corner goes before nothing of the page is left.
    static func whole(_ size: CGSize) -> CGFloat { (size.width + size.height) * 2.0.squareRoot() }

    /// `along` from the corner, towards the page.
    func point(_ along: CGFloat) -> CGPoint { CGPoint(x: corner.x + dx * along, y: corner.y + dy * along) }

    /// Everything on the corner's side of the crease.
    var cut: Path {
        let c = point(depth), far: CGFloat = 4000
        var p = Path()
        p.addLines([CGPoint(x: c.x - dy * far, y: c.y + dx * far), CGPoint(x: c.x + dy * far, y: c.y - dx * far),
                    CGPoint(x: c.x + dy * far - dx * far, y: c.y - dx * far - dy * far), CGPoint(x: c.x - dy * far - dx * far, y: c.y + dx * far - dy * far)])
        p.closeSubpath()
        return p
    }

    /// Mirrors what's cut off over the crease.
    var over: CGAffineTransform {
        let k = 2 * (depth + corner.x * dx + corner.y * dy)
        return CGAffineTransform(a: 1 - 2 * dx * dx, b: -2 * dx * dy, c: -2 * dx * dy, d: 1 - 2 * dy * dy, tx: k * dx, ty: k * dy)
    }
}

/// The page with its folds, and what lies under it.
struct PageFolds<Under: View>: ViewModifier, Animatable {
    var next: CGSize
    var back: CGSize
    var bend: Double
    let radius: CGFloat
    let under: Under

    var animatableData: AnimatablePair<AnimatablePair<CGSize.AnimatableData, CGSize.AnimatableData>, Double> {
        get { .init(.init(next.animatableData, back.animatableData), bend) }
        set {
            next.animatableData = newValue.first.first
            back.animatableData = newValue.first.second
            bend = newValue.second
        }
    }

    func body(content: Content) -> some View {
        content
            .clipShape(Page(next: next, back: back, bend: bend, radius: radius))
            .background {
                GeometryReader { g in
                    under.overlay {
                        ForEach(folds(g.size), id: \.side) { shade($0.fold, g.size) }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .opacity(next == .zero && back == .zero ? 0 : 1)
            }
            .overlay {
                GeometryReader { g in
                    ForEach(folds(g.size), id: \.side) { flap($0.fold, g.size) }
                }
                .allowsHitTesting(false)
            }
    }

    private func folds(_ size: CGSize) -> [(side: PageSide, fold: PageFold)] {
        let r = CGRect(origin: .zero, size: size)
        return [(PageSide.next, next), (.back, back)].compactMap { side, pull in PageFold(in: r, side: side, pull: pull, bend: bend).map { (side, $0) } }
    }

    /// The shadow of the lifted paper on the page below.
    private func shade(_ f: PageFold, _ size: CGSize) -> some View {
        let reach = min(f.depth, 70 * radius / 10)
        return f.cut.fill(LinearGradient(colors: [.black.opacity(0.34), .black.opacity(0.1), .clear],
                                         startPoint: unit(f.point(f.depth), size), endPoint: unit(f.point(f.depth - reach), size)))
            .allowsHitTesting(false)
    }

    /// The back of the paper. It's lightest where it curves up from the crease.
    private func flap(_ f: PageFold, _ size: CGSize) -> some View {
        let page = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: radius, style: .continuous)
        let gone = min(1, max(0, (f.progress - 0.62) / 0.33))
        let back = page.intersection(f.cut).applying(f.over)
        return back.fill(LinearGradient(stops: [.init(color: Color(white: 0.74), location: 0), .init(color: Color(white: 0.9), location: 0.1), .init(color: Color(white: 0.995), location: 0.28),
                                         .init(color: Color(white: 0.95), location: 0.6), .init(color: Color(white: 0.87), location: 1)],
                                 startPoint: unit(f.point(f.depth), size), endPoint: unit(f.point(f.depth * 2), size)))
            .background {
                // Its shadow, from a few soft edges: a blurred one costs frames while the page turns.
                ForEach(1..<4) { i in
                    back.stroke(.black.opacity(0.075), style: StrokeStyle(lineWidth: radius * 0.5 * CGFloat(i), lineJoin: .round))
                        .offset(x: f.dx * radius * 0.2, y: f.dy * radius * 0.2)
                }
            }
            .opacity(1 - gone * gone * (3 - 2 * gone))
    }

    private func unit(_ p: CGPoint, _ size: CGSize) -> UnitPoint { UnitPoint(x: p.x / max(1, size.width), y: p.y / max(1, size.height)) }

    private struct Page: Shape {
        let next: CGSize, back: CGSize, bend: Double, radius: CGFloat
        func path(in r: CGRect) -> Path {
            var page = Path(roundedRect: r, cornerRadius: radius, style: .continuous)
            for (side, pull) in [(PageSide.next, next), (.back, back)] {
                if let f = PageFold(in: r, side: side, pull: pull, bend: bend) { page = page.subtracting(f.cut) }
            }
            return page
        }
    }
}

/// A pile of day pages. `page` draws the one for a day, counted from today; it also gets a way
/// back to today.
struct PageStack<Page: View>: View {
    @ViewBuilder let page: (Int, @escaping () -> Void) -> Page
    @State private var day = 0
    @State private var turn: Turn?
    /// The corner that's being turned, or pulled.
    @State private var pull = CGSize.zero
    @State private var bend = 0.0
    /// False for a moment after a turn, so the new page's corners lift from lying flat.
    @State private var settled = true
    @State private var number = 0
    @Environment(\.hover) private var hover
    @Environment(\.unit) private var u

    private struct Turn: Equatable {
        let side: PageSide
        let to: Int
        /// Where the corner was when it was taken hold of.
        let start: CGFloat
        /// How far the other corner is lifted meanwhile.
        let other: CGFloat
        var landing = false
    }

    var body: some View {
        GeometryReader { g in
            page(day) { go(to: 0, g.size) }
                .modifier(PageFolds(next: pull(.next), back: pull(.back), bend: bend, radius: 10 * u, under: under))
                .overlay { corner(.next, g.size) }
                .overlay { corner(.back, g.size) }
        }
        .preference(key: RaisedKey.self, value: turn != nil)
    }

    private var under: some View {
        ZStack {
            RemindersTile.paper
            ForEach([PageSide.next, .back], id: \.self) { side in
                Text(Self.date(day + side.step).formatted(.dateTime.day()))
                    .font(.numeral((side == .next ? 19 : 14) * u, .semibold)).foregroundStyle(.black.opacity(0.62))
                    .padding(.horizontal, 5 * u).padding(.vertical, side == .next ? 1 * u : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side.alignment)
            }
            // The whole page, once it starts turning.
            if let turn { page(turn.to) {}.transition(.identity) }
        }
    }

    static func date(_ day: Int) -> Date { Calendar.current.date(byAdding: .day, value: day, to: Date()) ?? Date() }

    // MARK: The corners

    /// Both lift under the pointer, and more when it's near.
    private func lift(_ side: PageSide) -> CGFloat {
        guard hover.over, settled else { return 0 }
        let near = side == .next ? 2 - hover.spot.x - hover.spot.y < 0.62 : 2 + hover.spot.x + hover.spot.y < 0.62
        return (near && !hover.calm ? 62 : side == .next ? 40 : 30) * u
    }

    private func pull(_ side: PageSide) -> CGSize {
        if let turn {
            return turn.side == side ? pull : CGSize(width: turn.other, height: turn.other)
        }
        let l = lift(side)
        return CGSize(width: l, height: l)
    }

    private func corner(_ side: PageSide, _ size: CGSize) -> some View {
        Color.clear
            .frame(width: 92 * u, height: 92 * u)
            .contentShape(Corner(side: side))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag($0.translation, side, size) }
                .onEnded { release($0, side, size) })
            .help(side == .next ? "Next day" : "Previous day")
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(side == .next ? "Next day" : "Previous day")
            .accessibilityAction { take(side); finish(size) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side.alignment)
    }

    private struct Corner: Shape {
        let side: PageSide
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.addLines(side == .next ? [CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
                : [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY)])
            p.closeSubpath()
            return p
        }
    }

    // MARK: Turning

    /// To the next day on that side, unless it says which.
    private func take(_ side: PageSide, to: Int? = nil) {
        land()   // the last one, if it's still on its way
        number += 1
        let start = lift(side)
        pull = CGSize(width: start, height: start)
        turn = Turn(side: side, to: to ?? day + side.step, start: start, other: lift(side == .next ? .back : .next))
    }

    private func drag(_ moved: CGSize, _ side: PageSide, _ size: CGSize) {
        if turn == nil || turn?.landing == true { take(side) }
        guard let turn, !hover.calm else { return }
        let sign: CGFloat = side == .next ? -1 : 1, most = size.width + size.height
        withAnimation(.interactiveSpring(response: 0.16, dampingFraction: 0.9)) {
            pull = CGSize(width: min(most, max(4, turn.start + sign * moved.width)), height: min(most, max(4, turn.start + sign * moved.height)))
        }
    }

    private func release(_ g: DragGesture.Value, _ side: PageSide, _ size: CGSize) {
        guard let turn, !turn.landing else { return }
        let sign: CGFloat = side == .next ? -1 : 1
        let clicked = hypot(g.translation.width, g.translation.height) < 5
        // Pulled far enough, or thrown.
        let thrown = sign * (g.predictedEndTranslation.width + g.predictedEndTranslation.height) / 2
        if clicked || thrown > (size.width + size.height) * 0.26 { finish(size); return }
        let mine = number
        self.turn?.landing = true
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8), completionCriteria: .logicallyComplete) {
            pull = CGSize(width: turn.start, height: turn.start)
        } completion: {
            if mine == number { self.turn = nil }
        }
    }

    private func go(to: Int, _ size: CGSize) {
        land()
        guard to != day else { return }
        take(to > day ? .next : .back, to: to)
        finish(size)
    }

    private func finish(_ size: CGSize) {
        guard turn != nil else { return }
        turn?.landing = true
        let mine = number, far = size.width + size.height
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { pull = CGSize(width: far, height: far); land(); return }
        withAnimation(.timingCurve(0.4, 0.05, 0.3, 1, duration: 0.8), completionCriteria: .logicallyComplete) {
            pull = CGSize(width: far, height: far)
            bend = 1
        } completion: {
            if mine == number { land() }
        }
    }

    /// The page below becomes the one on top, which looks the same, or the pulled one lies down again.
    private func land() {
        guard let turn else { return }
        let turned = turn.landing && pull.width > turn.start + 1
        var now = Transaction()
        now.disablesAnimations = true
        withTransaction(now) {
            if turned { day = turn.to }
            self.turn = nil
            pull = .zero
            bend = 0
            settled = !turned
        }
        guard turned else { return }
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { settled = true }
        }
    }
}

/// A widget that reaches past its edges for a moment, over the ones next to it.
struct RaisedKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
