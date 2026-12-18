// Draws a design: on the board, in the gallery and on the studio's canvas.
import SwiftUI

/// What the layers look things up in.
@MainActor
struct DesignWorld {
    var now: Date
    var stores: Stores
    var my: [String: String] = [:]
    var runs: [String: String] = [:]
    func look(_ name: String) -> Value { StudioData.look(name, now: now, stores: stores, my: my, runs: runs) }
}

/// A studio widget on the board.
struct StudioTile: View {
    let id: String
    let context: WidgetContext
    @ObservedObject private var designs = Designs.shared
    @Environment(\.unit) private var u
    /// Counts the clicks, so what they change shows at once.
    @State private var clicks = 0

    var body: some View {
        if let d = designs.get(id) {
            DesignClock(design: d) { now in
                let _ = clicks
                let my = Dictionary(d.settings.map { ($0.name, context.options.chosen["my." + $0.name] ?? $0.usual) }, uniquingKeysWith: { a, _ in a })
                let world = DesignWorld(now: now, stores: context.stores, my: my, runs: context.feeds.sample ? [:] : CommandRunner.of(d).answers)
                DesignFace(design: d, world: world) { layer in
                    StudioActions.run(layer.tap, design: d, stores: context.stores, look: world.look) { context.change("my." + $0, $1) }
                    clicks += 1
                }
            }
            .overlay(alignment: .bottom) {
                if designs.held.contains(d.id) {
                    HStack(spacing: 8 * u) {
                        Text("This widget wants to run commands").font(.system(size: 11 * u)).lineLimit(2)
                        Button("Review") { StudioWindow.shared.open(d.id) }.buttonStyle(TileButton()).fixedSize()
                    }
                    .foregroundStyle(.white).padding(8 * u).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 14 * u)).padding(8 * u)
                }
            }
        } else {
            Text("This design was deleted").font(.system(size: 13 * u)).foregroundStyle(.quiet).frame(maxWidth: .infinity, maxHeight: .infinity).glass()
        }
    }
}

/// Redraws every second when something on it changes that fast, and otherwise every minute.
struct DesignClock<Content: View>: View {
    let design: Design
    @ViewBuilder let content: (Date) -> Content

    private var fast: Bool {
        StudioData.lively(design.names) || design.layers.contains { l in
            // Seconds in a time, or a list that changes.
            l.kind == .text && Template(l.text).parts.contains { if case .formula(_, let s?) = $0 { s.contains("s") && !["bytes"].contains(s) } else { false } }
        }
    }

    var body: some View {
        if fast {
            TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down)), by: 1)) { content($0.date) }
        } else {
            TimelineView(.everyMinute) { _ in content(Date()) }
        }
    }
}

/// The whole widget, without the clock.
struct DesignFace: View {
    let design: Design
    let world: DesignWorld
    /// While editing, everything shows, and nothing waits or moves in.
    var editing = false
    var tap: (Layer) -> Void = { _ in }
    @Environment(\.unit) private var u
    @Environment(\.edge) private var edge

    var body: some View {
        let face = ZStack(alignment: .topLeading) {
            Rectangle().fill(design.background.style)
            ForEach(design.layers) { l in
                if !l.hidden, editing || shows(l) { LayerView(layer: l, world: world, editing: editing, tap: { tap(l) }) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        if design.glass { face.glass() } else { face.clipShape(RoundedRectangle(cornerRadius: 26 * edge, style: .continuous)) }
    }

    private func shows(_ l: Layer) -> Bool {
        if !l.showIf.isEmpty, let f = Parsed.formula(l.showIf), !f.value(world.look).isTrue { return false }
        return !l.rules.contains { $0.does == "hide" && (Parsed.formula($0.when)?.value(world.look).isTrue ?? false) }
    }
}

/// Formulas and texts already read: they're asked for every second.
@MainActor
enum Parsed {
    private static var formulas: [String: Formula?] = [:], texts: [String: Template] = [:], pictures: [Int: NSImage] = [:]
    static func formula(_ s: String) -> Formula? {
        if let f = formulas[s] { return f }
        if formulas.count > 2000 { formulas = [:] }
        let f = try? Formula.read(s)
        formulas[s] = .some(f)
        return f
    }
    static func text(_ s: String) -> Template {
        if let t = texts[s] { return t }
        if texts.count > 2000 { texts = [:] }
        let t = Template(s)
        texts[s] = t
        return t
    }
    static func picture(_ s: String) -> NSImage? {
        if let p = pictures[s.hashValue] { return p }
        guard let comma = s.firstIndex(of: ","), let d = Data(base64Encoded: String(s[s.index(after: comma)...])), let i = NSImage(data: d) else { return nil }
        if pictures.count > 60 { pictures = [:] }
        pictures[s.hashValue] = i
        return i
    }
}

struct LayerView: View {
    let layer: Layer
    let world: DesignWorld
    var editing = false
    var tap: () -> Void = {}
    @Environment(\.unit) private var u
    @Environment(\.letters) private var letters
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var here = false
    @State private var over = false

    var body: some View {
        let l = ruled
        let away = !editing && !calm && l.entrance != "none" && !here
        moving(l)
            .frame(width: l.w * u, height: l.h * u)
            .rotationEffect(.degrees(l.turn + (over && l.hover == "turn" ? 8 : 0)))
            .scaleEffect(over && l.hover == "grow" ? 1.08 : away && l.entrance == "grow" ? 0.4 : 1)
            .shadow(color: .black.opacity(l.shadow > 0 ? 0.5 : 0), radius: l.shadow * u, y: l.shadow * 0.4 * u)
            .shadow(color: (Color(hex: l.fill.a) ?? .white).opacity(over && l.hover == "glow" ? 0.9 : 0), radius: 14 * u)
            .blur(radius: l.blur * u)
            .opacity(l.opacity * (away ? 0 : 1))
            .contentShape(Rectangle())
            .modifier(Clicks(on: !editing && l.tap.kind != "none", tap: tap))
            .onHover { on in if l.hover != "none" || l.tap.kind != "none" { withAnimation(.spring(response: 0.35, dampingFraction: 0.65)) { over = on } } }
            .offset(x: l.x * u + (away && l.entrance == "slide" ? -60 * u : 0), y: l.y * u + (away && l.entrance == "rise" ? 40 * u : 0) - (over && l.hover == "lift" ? 5 * u : 0))
            .onAppear {
                guard !here else { return }
                withAnimation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.15 + l.delay)) { here = true }
            }
    }

    /// With the colours and opacity its rules give it now.
    private var ruled: Layer {
        var l = layer
        for r in l.rules where Parsed.formula(r.when)?.value(world.look).isTrue ?? false {
            switch r.does {
            case "color": l.fill = .color(r.value, l.fill.kind == "none" ? 1 : l.fill.opacity)
            case "opacity": l.opacity = min(1, max(0, Double(r.value) ?? 1))
            default: break
            }
        }
        return l
    }

    @ViewBuilder private func moving(_ l: Layer) -> some View {
        if l.loop == "none" || calm { content(l) } else { Looping(loop: l.loop, speed: l.speed) { content(l).environment(\.unit, u) } }
    }

    private func number(_ f: String) -> Double? { Parsed.formula(f)?.value(world.look).number }
    /// 0...1 between empty and full.
    private func part(_ l: Layer) -> Double {
        guard let n = number(l.value), l.high != l.low else { return 0 }
        return min(1, max(0, (n - l.low) / (l.high - l.low)))
    }
    private func list(_ l: Layer) -> [Double] { if case .list(let v)? = Parsed.formula(l.value)?.value(world.look) { v } else { [] } }

    @ViewBuilder private func content(_ l: Layer) -> some View {
        let stroke = StrokeStyle(lineWidth: l.line * u, lineCap: .round, lineJoin: .round)
        switch l.kind {
        case .text:
            let t = Parsed.text(l.text).text(world.look)
            Text(t.isEmpty && editing ? " " : t)
                .font(font(l)).foregroundStyle(l.fill.style)
                .multilineTextAlignment(l.align == "center" ? .center : l.align == "trailing" ? .trailing : .leading)
                .lineLimit(l.lines).minimumScaleFactor(l.lines == 1 ? 0.5 : 0.8)
                .contentTransition(.numericText())
                .animation(calm ? nil : .easeOut(duration: 0.25), value: t)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: l.align == "center" ? .center : l.align == "trailing" ? .trailing : .leading)
        case .symbol:
            let name = Parsed.text(l.text).text(world.look)
            Image(systemName: NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil ? "questionmark" : name)
                .resizable().scaledToFit().fontWeight(weight(l)).foregroundStyle(l.fill.style)
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .shape:
            let s = outline(l)
            ZStack { if l.shape != "line" { s.fill(l.fill.style) }; if l.shape == "line" { s.stroke(l.fill.style, style: stroke) } else if l.stroke.kind != "none" { s.stroke(l.stroke.style, style: stroke) } }
        case .image:
            Group {
                if let i = picture(l) { Image(nsImage: i).resizable().scaledToFill() } else { ZStack { Rectangle().fill(.white.opacity(0.1)); Image(systemName: "photo").foregroundStyle(.quiet) } }
            }
            .frame(width: l.w * u, height: l.h * u)
            .clipShape(outline(l))
            .overlay { if l.stroke.kind != "none" { outline(l).stroke(l.stroke.style, style: stroke) } }
        case .bar:
            GeometryReader { g in
                let r = l.corner > 0 ? l.corner * u : min(g.size.width, g.size.height) / 2, p = part(l)
                let s = RoundedRectangle(cornerRadius: r, style: .continuous)
                ZStack(alignment: g.size.width >= g.size.height ? .leading : .bottom) {
                    s.fill(l.track.style)
                    s.fill(l.fill.style).frame(width: g.size.width >= g.size.height ? g.size.width * p : nil, height: g.size.width >= g.size.height ? nil : g.size.height * p)
                }
                .clipShape(s)
                .animation(calm ? nil : .easeOut(duration: 0.4), value: p)
            }
        case .ring:
            let p = part(l)
            ZStack {
                Circle().stroke(l.track.style, style: stroke)
                Circle().trim(from: 0, to: p).stroke(l.fill.style, style: stroke).rotationEffect(.degrees(-90)).opacity(p > 0.001 ? 1 : 0)
            }
            .padding(l.line * u / 2)
            .animation(calm ? nil : .easeOut(duration: 0.4), value: p)
        case .graph:
            let v = list(l), top = max(l.high > l.low && l.high != 0 ? l.high : 0, l.high == 0 ? v.max() ?? 1 : 0)
            ZStack {
                Line(values: v, low: l.low, high: top, closed: true).fill(l.fill.style).opacity(0.25)
                Line(values: v, low: l.low, high: top, closed: false).stroke(l.fill.style, style: stroke)
            }
        case .columns:
            let v = Array(list(l).suffix(max(2, Int(l.w / max(2, l.line * 2))))), top = l.high != 0 ? l.high : max(v.max() ?? 1, 0.0001)
            GeometryReader { g in
                HStack(alignment: .bottom, spacing: l.line * u * 0.6) {
                    ForEach(v.indices, id: \.self) { i in
                        Capsule().fill(l.fill.style).frame(height: max(l.line * u, g.size.height * min(1, max(0, (v[i] - l.low) / max(0.0001, top - l.low)))))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        case .slider: LevelSlider(layer: l, level: number("volume").map { $0 / 100 } ?? 0, off: editing)
        case .clock:
            ZStack {
                ForEach(0..<12, id: \.self) { i in
                    Capsule().fill(l.track.style).frame(width: l.line * u, height: l.h * 0.08 * u).offset(y: -l.h * 0.44 * u).rotationEffect(.degrees(Double(i) * 30))
                }
                Hands(color: NSColor(Color(hex: l.fill.a) ?? .white), accent: NSColor(Color(hex: l.fill.b) ?? .orange), seconds: l.lines != 2, width: l.line / 2)
            }
        case .month: MonthGrid(date: world.now, style: l.fill.style, accent: Color(hex: l.fill.b) ?? .accentColor)
        case .list:
            DesignList(rows: StudioData.rows(l.value, now: world.now, stores: world.stores), layer: l, font: font(l))
        case .liquid:
            Liquid(level: part(l), color: NSColor(Color(hex: l.fill.a) ?? .green)).opacity(l.fill.opacity).clipShape(outline(l))
                .overlay { if l.stroke.kind != "none" { outline(l).stroke(l.stroke.style, style: stroke) } }
        case .glow: Glow(colors: [l.fill.a, l.fill.b, l.track.a].compactMap { Color(hex: $0) }.map { NSColor($0) }, speed: l.speed).opacity(l.fill.opacity).clipShape(outline(l))
        case .particles: Particles(style: l.text.isEmpty ? "snow" : l.text, color: NSColor(Color(hex: l.fill.a) ?? .white), speed: l.speed, size: l.line / 2)
        }
    }

    private func picture(_ l: Layer) -> NSImage? {
        switch l.text {
        case "": nil
        case "music.cover": world.stores.nowPlaying.artwork
        case "app.icon": NSWorkspace.shared.frontmostApplication?.icon
        default: Parsed.picture(l.text)
        }
    }

    private func weight(_ l: Layer) -> Font.Weight {
        ["thin": .thin, "light": .light, "regular": .regular, "medium": .medium, "semibold": .semibold, "bold": .bold, "heavy": .heavy, "black": .black][l.weight] ?? .semibold
    }
    private func font(_ l: Layer) -> Font {
        switch l.face {
        case "compressed": .numeral(l.size * u * letters, weight(l))
        case "rounded": .system(size: l.size * u * letters, weight: weight(l), design: .rounded).monospacedDigit()
        case "serif": .system(size: l.size * u * letters, weight: weight(l), design: .serif).monospacedDigit()
        case "monospaced": .system(size: l.size * u * letters, weight: weight(l), design: .monospaced)
        default: .system(size: l.size * u * letters, weight: weight(l)).monospacedDigit()
        }
    }
    private func outline(_ l: Layer) -> AnyShape {
        switch l.shape {
        case "ellipse": AnyShape(Ellipse())
        case "capsule": AnyShape(Capsule())
        case "triangle": AnyShape(Corners(points: [(0.5, 0), (1, 1), (0, 1)]))
        case "star": AnyShape(Corners(points: Corners.star))
        case "line": AnyShape(Corners(points: [(0, 0.5), (1, 0.5)]))
        default: AnyShape(RoundedRectangle(cornerRadius: l.corner * u, style: .continuous))
        }
    }
}

private struct DesignList: View {
    let rows: [StudioData.Row]
    let layer: Layer
    let font: Font
    @Environment(\.unit) private var u

    var body: some View {
        let s: CGFloat = layer.size * u
        let fits: Int = max(1, Int((layer.h + layer.size * 0.45) / (layer.size * 1.65)))
        VStack(alignment: .leading, spacing: s * 0.45) {
            ForEach(rows.prefix(fits)) { r in row(r, s) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ r: StudioData.Row, _ s: CGFloat) -> some View {
        HStack(spacing: s * 0.5) {
            if let c = r.color { Circle().fill(c).frame(width: s * 0.45, height: s * 0.45) }
            Text(r.title).lineLimit(1)
            Spacer(minLength: 4 * u)
            Text(r.side).monospacedDigit().opacity(0.6).lineLimit(1).fixedSize()
        }
        .font(font).foregroundStyle(layer.fill.style).frame(height: s * 1.2)
    }
}

/// A click, and the way a button gives under it.
private struct Clicks: ViewModifier {
    let on: Bool
    let tap: () -> Void
    func body(content: Content) -> some View {
        if on { Button(action: tap) { content }.buttonStyle(PressScale()) } else { content }
    }
}

struct Corners: Shape {
    static let star: [(Double, Double)] = (0..<10).map { (i: Int) -> (Double, Double) in
        let r: Double = i % 2 == 0 ? 0.5 : 0.21
        let a: Double = Double(i) * .pi / 5 - .pi / 2
        return (0.5 + r * cos(a), 0.5 + r * sin(a))
    }
    let points: [(Double, Double)]
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines(points.map { CGPoint(x: r.minX + r.width * $0.0, y: r.minY + r.height * $0.1) })
            if points.count > 2 { p.closeSubpath() }
        }
    }
}

/// A smooth line through values, filling the width.
struct Line: Shape {
    let values: [Double]
    var low = 0.0, high = 1.0
    var closed = false

    func path(in r: CGRect) -> Path {
        guard values.count > 1, high > low else { return Path() }
        let dots = values.enumerated().map { i, v in
            CGPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(values.count - 1), y: r.maxY - r.height * CGFloat(min(1, max(0, (v - low) / (high - low)))))
        }
        // Slopes that never overshoot: flat where the line turns, and at most three times as steep as either side.
        let steps = (1..<dots.count).map { (dots[$0].y - dots[$0 - 1].y) / max(0.0001, dots[$0].x - dots[$0 - 1].x) }
        let slopes = dots.indices.map { i -> CGFloat in
            guard i > 0, i < dots.count - 1 else { return i == 0 ? steps[0] : steps[steps.count - 1] }
            let a = steps[i - 1], b = steps[i]
            return a * b <= 0 ? 0 : 2 * a * b / (a + b)
        }
        return Path { p in
            p.move(to: dots[0])
            for i in 1..<dots.count {
                let a = dots[i - 1], b = dots[i], third = (b.x - a.x) / 3
                p.addCurve(to: b, control1: CGPoint(x: a.x + third, y: a.y + slopes[i - 1] * third), control2: CGPoint(x: b.x - third, y: b.y - slopes[i] * third))
            }
            if closed { p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath() }
        }
    }
}

private struct LevelSlider: View {
    let layer: Layer
    let level: Double
    let off: Bool
    @State private var held: Double?
    @Environment(\.unit) private var u

    var body: some View {
        GeometryReader { g in
            let tall = g.size.height > g.size.width, v = held ?? level
            let s = RoundedRectangle(cornerRadius: layer.corner > 0 ? layer.corner * u : min(g.size.width, g.size.height) / 2, style: .continuous)
            ZStack(alignment: tall ? .bottom : .leading) {
                s.fill(layer.track.style)
                Rectangle().fill(layer.fill.style).frame(width: tall ? nil : g.size.width * v, height: tall ? g.size.height * v : nil)
            }
            .clipShape(s).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                let to = min(1, max(0, tall ? 1 - d.location.y / g.size.height : d.location.x / g.size.width))
                held = to
                Speaker.volume = to
            }.onEnded { _ in held = nil }, including: off ? .none : .all)
        }
        .accessibilityElement().accessibilityLabel("Volume").accessibilityValue("\(Int(level * 100)) percent")
        .accessibilityAdjustableAction { Speaker.volume = level + ($0 == .increment ? 0.06 : -0.06) }
    }
}

/// This month, with today marked.
struct MonthGrid: View {
    let date: Date
    var style = AnyShapeStyle(.white)
    var accent = Color.accentColor
    var marksToday = true
    /// Days with a dot under them.
    var busy: Set<Int> = []

    var body: some View {
        GeometryReader { g in
            let c = Calendar.current
            let first = c.dateInterval(of: .month, for: date)?.start ?? date
            let lead = (c.component(.weekday, from: first) - c.firstWeekday + 7) % 7
            let count = c.range(of: .day, in: .month, for: date)?.count ?? 30, today = marksToday ? c.component(.day, from: date) : 0
            let rows = (lead + count + 6) / 7, w = g.size.width / 7, h = g.size.height / CGFloat(rows + 1), font = min(w, h) * 0.52
            let names = c.veryShortStandaloneWeekdaySymbols
            ZStack(alignment: .topLeading) {
                ForEach(0..<7, id: \.self) { i in
                    Text(names[(i + c.firstWeekday - 1) % 7]).font(.system(size: font * 0.85, weight: .medium)).opacity(0.5)
                        .frame(width: w, height: h).offset(x: CGFloat(i) * w)
                }
                ForEach(1...count, id: \.self) { d in
                    let i = lead + d - 1
                    Text("\(d)").font(.system(size: font, weight: d == today ? .bold : .regular)).monospacedDigit()
                        .foregroundStyle(d == today ? AnyShapeStyle(.white) : style)
                        .frame(width: w, height: h)
                        .background { if d == today { Circle().fill(accent).frame(width: min(w, h) * 0.94, height: min(w, h) * 0.94) } }
                        .overlay(alignment: .bottom) { if busy.contains(d), d != today { Circle().fill(accent).frame(width: font * 0.26, height: font * 0.26).offset(y: font * 0.06) } }
                        .offset(x: CGFloat(i % 7) * w, y: CGFloat(i / 7 + 1) * h)
                }
            }
            .foregroundStyle(style)
        }
    }
}
