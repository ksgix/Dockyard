import AppKit
import SwiftUI

/// Water that leaks in from the top. A drop swells at the edge, lets go and falls, and rings run out
/// from where it lands and come back from the walls. A glass more is poured in.
///
/// Each drop and its waves are worked out once, as it lets go, and handed to Core Animation. So the
/// app does nothing per frame, and between drops only the surface slides.
struct WaterTank: NSViewRepresentable {
    let level: Double
    let color: NSColor
    /// Off in the gallery, where many widgets show at once.
    var leaks = true
    func makeNSView(context: Context) -> WaterTankView { WaterTankView() }
    func updateNSView(_ v: WaterTankView, context: Context) {
        let e = context.environment
        v.set(level: level, color: color, unit: e.unit, leaks: leaks, still: e.accessibilityReduceMotion)
        v.tip(e.hover.moves ? e.hover.spot.x : 0)
    }
}

/// Rings on the water: where and when something fell in, and how the surface moves after it.
struct Rings {
    struct Hit { let time: Double, x: CGFloat, size: CGFloat }
    static let lasts = 3.2
    var hits: [Hit] = []

    /// The rings at one moment: how high each is, how far it has run and how wide it is.
    struct Moment {
        var waves: [(x: CGFloat, high: CGFloat, front: CGFloat, spread: CGFloat)] = []
        var width: CGFloat = 0, long: CGFloat = 1, most: CGFloat = 1

        /// How much higher the water is at x.
        func height(_ x: CGFloat) -> CGFloat {
            var sum: CGFloat = 0
            for w in waves {
                // One wave each way. They start as one, so there's no kink where it fell.
                // The others are the same waves, back from the walls.
                for from in [w.x, -w.x, 2 * width - w.x] {
                    let one = x - from - w.front, other = from - x - w.front
                    if abs(one) < w.spread * 2.6 { sum -= w.high * exp(-one * one / (w.spread * w.spread)) * cos(one / long) }
                    if abs(other) < w.spread * 2.6 { sum -= w.high * exp(-other * other / (w.spread * w.spread)) * cos(other / long) }
                }
            }
            // However much falls in, it never jumps out of the tank.
            return sum == 0 ? 0 : most * tanh(sum / most)
        }
    }

    func at(_ time: Double, width: CGFloat, most: CGFloat) -> Moment {
        let long = min(width * 0.2, 64)
        var m = Moment(width: width, long: long / (2 * .pi), most: most)
        for h in hits {
            let t = time - h.time
            guard t > 0, t < Self.lasts else { continue }
            // Quick to start, then it dies down, and it's all gone at the end.
            let high = h.size * 0.85 * (1 - exp(-t / 0.05)) * exp(-t / 1.05) * min(1, (Self.lasts - t) / 0.6)
            m.waves.append((h.x, high, width * 0.5 * t, long * (0.6 + 0.55 * t)))
        }
        return m
    }
}

final class WaterTankView: NSView {
    private let tank = CALayer(), back = CAShapeLayer(), front = CAShapeLayer()
    private let bead = CAShapeLayer(), drop = CAShapeLayer(), stream = CAShapeLayer()
    private let spray = (0..<9).map { _ in CALayer() }
    private var level = 0.0, color = NSColor.blue, unit: CGFloat = 1, leaks = false, still = false
    private var isSet = false, built = CGSize.zero, angle: CGFloat = 0
    private var rings = Rings(), began = 0.0, pouring = (from: 0.0, to: 0.0)
    private var rise = (low: CGFloat(0), from: 0.0, to: 0.0)
    private var next: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        // What falls goes behind the water, so it sinks in.
        for l in [bead, stream, drop] + spray + [tank] { layer?.addSublayer(l) }
        tank.addSublayer(back)
        tank.addSublayer(front)
        for l in [drop] + spray { l.opacity = 0 }
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    deinit { next?.invalidate() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func set(level: Double, color: NSColor, unit: CGFloat, leaks: Bool, still: Bool) {
        let old = self.level, changed = level != old
        guard !isSet || changed || color != self.color || unit != self.unit || leaks != self.leaks || still != self.still else { return }
        let onlyLevel = isSet && unit == self.unit && leaks == self.leaks && still == self.still
        let was = shown(CACurrentMediaTime())
        (self.level, self.color, self.unit, self.leaks, self.still) = (level, color, unit, leaks, still)
        defer { isSet = true }
        guard onlyLevel, built == bounds.size, bounds.width > 1, !still, window != nil else { build(); return }
        paint(over: 0.8)
        if level > old { pour(from: was) } else if changed {
            stream.removeAllAnimations()
            pouring.to = 0
            move(since: was, after: 0, over: 0.9)
        }
    }

    override func layout() {
        super.layout()
        if bounds.size != built { build() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { next?.invalidate(); next = nil } else { build() }
    }

    /// The water runs to the side the pointer presses down, and sloshes on its way there.
    func tip(_ side: CGFloat) {
        let to = side * 0.11
        guard abs(to - angle) > 0.006 || (to == 0 && angle != 0) else { return }
        let slosh = CASpringAnimation(keyPath: "transform.rotation.z")
        slosh.fromValue = tank.presentation()?.value(forKeyPath: "transform.rotation.z") ?? angle
        slosh.toValue = to
        slosh.stiffness = 70
        slosh.damping = 4.5
        slosh.duration = min(3, slosh.settlingDuration)
        angle = to
        quietly { tank.setValue(to, forKeyPath: "transform.rotation.z") }
        tank.add(slosh, forKey: "slosh")
    }

    // MARK: The surface

    private var size: CGSize { bounds.size }
    private var surface: CGFloat { size.height * min(1, max(0, level)) }
    private static let slide = (back: 9.0, front: 6.0)

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private func build() {
        guard bounds.width > 1 else { return }
        built = bounds.size
        next?.invalidate()
        rings.hits = []
        pouring = (0, 0)
        rise = (0, 0, 0)
        began = CACurrentMediaTime()
        quietly {
            for l in [tank, back, front, bead, stream, drop] + spray { l.removeAllAnimations() }
            // Its middle is the middle of the surface: it tips around that, and rises by moving.
            tank.bounds = CGRect(x: 0, y: 0, width: size.width, height: 0)
            tank.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            tank.position = CGPoint(x: size.width / 2, y: surface)
            back.path = wave(isBack: true, at: began)
            front.path = wave(isBack: false, at: began)
            bead.path = nil
            stream.path = nil
            let r = 5.2 * unit
            drop.path = Self.tear(r)
            for (i, s) in spray.enumerated() {
                let d = (i % 3 == 0 ? 4.4 : 3) * unit
                s.bounds = CGRect(x: 0, y: 0, width: d, height: d)
                s.cornerRadius = d / 2
            }
        }
        paint(over: 0)
        guard !still else { return }
        for (l, seconds) in [(back, Self.slide.back), (front, Self.slide.front)] {
            let a = CABasicAnimation(keyPath: "transform.translation.x")
            a.fromValue = 0
            a.toValue = -size.width
            a.duration = seconds
            a.beginTime = began
            a.repeatCount = .infinity
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            l.add(a, forKey: "slide")
        }
        wait(1.2)
    }

    private func paint(over seconds: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(seconds == 0)
        CATransaction.setAnimationDuration(seconds)
        back.fillColor = color.withAlphaComponent(0.45).cgColor
        front.fillColor = color.cgColor
        let light = (color.blended(withFraction: 0.28, of: .white) ?? color).cgColor
        for l in [bead, stream, drop] { l.fillColor = light }
        for s in spray { s.backgroundColor = light }
        CATransaction.commit()
    }

    /// The water from its surface at 0 down. Wider and deeper than the tank, so no edge shows when it
    /// tips or sinks. It slides by exactly one wavelength, and the rings stay where they are in the tank.
    private func wave(isBack: Bool, at time: Double) -> CGPath {
        let w = size.width, h = size.height
        let seconds = isBack ? Self.slide.back : Self.slide.front
        let slid = w * CGFloat(((time - began) / seconds).truncatingRemainder(dividingBy: 1))
        let high = h * (isBack ? 0.035 : 0.028) * 0.8, shift: CGFloat = isBack ? 0.45 : 0, lift = h * (isBack ? 0.015 : -0.015)
        let left = -w * 0.2, step = max(3, w / 80), floor = -h * 1.4
        let moment = rings.at(time, width: w, most: min(h * 0.075, 17 * unit)), live = !moment.waves.isEmpty
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: floor))
        for i in 0...Int((w * 2.4 / step).rounded(.up)) {
            let x = left + CGFloat(i) * step
            var y = lift + high * sin((x / w + shift) * 2 * .pi)
            let seen = x - slid
            if live, seen > -w * 0.2, seen < w * 1.2 { y += moment.height(seen) * (isBack ? 0.7 : 1) }
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: w * 2.3, y: floor))
        path.closeSubpath()
        return path
    }

    /// Waves for everything that has fallen in and is about to.
    private func ripple() {
        let now = CACurrentMediaTime()
        rings.hits.removeAll { $0.time + Rings.lasts < now }
        guard let last = rings.hits.map(\.time).max() else { return }
        let start = max(now, (rings.hits.map(\.time).min() ?? now) - 0.05)
        for (l, isBack) in [(back, true), (front, false)] {
            play(l, "path", "rings", from: start, to: last + Rings.lasts, rate: 24) { self.wave(isBack: isBack, at: $0) }
        }
    }

    /// Where the surface is at a moment, on its way from one level to the next.
    private func shown(_ time: Double) -> CGFloat {
        guard rise.to > rise.from, time < rise.to else { return surface }
        let t = CGFloat(max(0, (time - rise.from) / (rise.to - rise.from)))
        return rise.low + (surface - rise.low) * t * t * (3 - 2 * t)
    }

    /// Call it after the level has changed, with where the surface was.
    private func move(since low: CGFloat, after: Double, over seconds: Double) {
        let now = CACurrentMediaTime()
        rise = (low, now + after, now + after + seconds)
        let a = CAKeyframeAnimation(keyPath: "position.y")
        a.values = (0...30).map { shown(rise.from + seconds * Double($0) / 30) }
        a.beginTime = rise.from
        a.duration = seconds
        a.fillMode = .backwards
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        quietly { tank.position.y = surface }
        tank.add(a, forKey: "rise")
    }

    // MARK: What falls in

    /// As fast as it looks right: the whole height in about 0.55 seconds.
    private var pull: CGFloat { size.height * 6.6 }
    private func fall(_ way: CGFloat, start: CGFloat = 0) -> Double { Double((sqrt(start * start + 2 * pull * max(0, way)) - start) / pull) }

    private func wait(_ seconds: Double) {
        next?.invalidate()
        guard leaks, !still, window != nil else { return }
        let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.drip() } }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        next = t
    }

    /// One drop: it swells, hangs, lets go, and the edge springs back.
    private func drip() {
        wait(.random(in: 3.6...5.6))
        guard size.width > 1 else { return }
        let now = CACurrentMediaTime(), swell = 1.15, go = now + swell
        let x = size.width * .random(in: 0.6...0.74), top = size.height, r = 5.2 * unit
        let land = shown(go), hang = min(15 * unit, (top - land) * 0.6)
        play(bead, "path", "bead", from: now, to: go + 0.45, rate: 30) { t in
            let s = (t - now) / swell
            // Slowly at first, then the weight wins.
            let long = s < 1 ? hang * CGFloat(0.55 * s + 0.45 * pow(s, 4)) : hang * 0.5 * CGFloat(exp(-(t - go) / 0.1) * cos((t - go) * 22))
            return Self.bead(x: x, top: top, long: long, wide: 15 * self.unit, tip: s < 1 ? CGFloat(s) : 0)
        }
        let from = top - hang + r * 0.6, time = fall(from - land)
        let y = CAKeyframeAnimation(keyPath: "position.y"), long = CABasicAnimation(keyPath: "transform.scale.y"), seen = CABasicAnimation(keyPath: "opacity")
        y.values = (0...12).map { i in let t = time * Double(i) / 12 * 1.12; return from - pull / 2 * CGFloat(t * t) }
        long.fromValue = 0.9
        long.toValue = 1.35
        seen.fromValue = 1
        seen.toValue = 1
        let g = CAAnimationGroup()
        g.animations = [y, long, seen]
        g.beginTime = go
        g.duration = time * 1.12
        g.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
        quietly { drop.position = CGPoint(x: x, y: from) }
        drop.add(g, forKey: "fall")
        splash(at: go + time, x: x, y: land, size: 1, using: 0..<4)
        rings.hits.append(.init(time: go + time, x: x, size: 13 * unit))
        ripple()
    }

    /// A glass: a stream from the top, and the water rises with it.
    private func pour(from was: CGFloat) {
        let now = CACurrentMediaTime(), x = size.width * 0.68, top = size.height
        let start = size.height * 0.7, way = top - was, lands = fall(way, start: start)
        // A click while it still runs keeps it running.
        let runs = now < pouring.to
        if !runs { pouring.from = now }
        pouring.to = now + 0.85
        let (from, to) = (pouring.from, pouring.to)
        func down(_ t: Double) -> CGFloat { t <= 0 ? 0 : start * CGFloat(t) + pull / 2 * CGFloat(t * t) }
        let deep = way + size.height * 0.06
        play(stream, "path", "pour", from: now, to: to + lands + 0.12, rate: 40) { t in
            self.column(x: x, top: top, from: min(deep, down(t - to)), to: min(deep, down(t - from)), time: t - from, start: start)
        }
        let hit = runs ? now : now + lands
        move(since: was, after: hit - now, over: to - now + 0.35)
        // It falls in unevenly, so the waves are uneven too.
        rings.hits.removeAll { $0.time > now }
        for (i, t) in stride(from: hit, to: to + lands, by: 0.12).enumerated() {
            rings.hits.append(.init(time: t, x: x + CGFloat([-3, 4, 0, -5, 2][i % 5]) * unit, size: [6.5, 3, 5, 2.5, 4.5][i % 5] * unit))
        }
        ripple()
        for i in 0..<3 { let t = hit + 0.05 + Double(i) * 0.3; splash(at: t, x: x, y: shown(t), size: 1.25, using: i * 3..<i * 3 + 3) }
        drop.removeAllAnimations()
        bead.removeAllAnimations()
        wait(3.4)
    }

    /// Small drops thrown up, that fall back in.
    private func splash(at time: Double, x: CGFloat, y: CGFloat, size k: CGFloat, using which: Range<Int>) {
        for i in which {
            let side: CGFloat = i % 2 == 0 ? 1 : -1
            let out = side * .random(in: 30...85) * unit * k, up = min(.random(in: 150...260) * unit * k, sqrt(2 * 1150 * unit * max(6, size.height - y)))
            let g = 1150 * unit, lasts = Double(2 * up / g) * 1.15
            let p = CAKeyframeAnimation(keyPath: "position"), seen = CABasicAnimation(keyPath: "opacity")
            p.values = (0...14).map { n in let t = CGFloat(lasts) * CGFloat(n) / 14; return CGPoint(x: x + side * 4 * unit + out * t, y: y + up * t - g / 2 * t * t) }
            seen.fromValue = 0.95
            seen.toValue = 0.8
            let a = CAAnimationGroup()
            a.animations = [p, seen]
            a.beginTime = time
            a.duration = lasts
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
            spray[i].add(a, forKey: "jump")
        }
    }

    // MARK: Shapes

    /// Plays a value that changes with time, worked out beforehand.
    private func play(_ l: CALayer, _ what: String, _ name: String, from: Double, to: Double, rate: Double, _ value: (Double) -> CGPath) {
        let n = max(2, Int(((to - from) * rate).rounded(.up)))
        let a = CAKeyframeAnimation(keyPath: what)
        a.values = (0...n).map { value(from + (to - from) * Double($0) / Double(n)) }
        a.beginTime = from
        a.duration = to - from
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        l.add(a, forKey: name)
    }

    /// Water hanging from the top edge, rounder at its tip the heavier it gets.
    private static func bead(x: CGFloat, top: CGFloat, long: CGFloat, wide: CGFloat, tip: CGFloat) -> CGPath {
        let p = CGMutablePath(), n = 28
        p.move(to: CGPoint(x: x - wide, y: top + 2))
        for i in 0...n {
            let s = CGFloat(i) / CGFloat(n) * 2 - 1
            // Pulls in towards the middle as it gets longer.
            let narrow = s * wide * (1 - 0.45 * tip * (1 - s * s))
            p.addLine(to: CGPoint(x: x + narrow, y: top - long * pow(cos(s * .pi / 2), 1.6)))
        }
        p.addLine(to: CGPoint(x: x + wide, y: top + 2))
        p.closeSubpath()
        return p
    }

    private static func tear(_ r: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: r * 2.1))
        p.addCurve(to: CGPoint(x: r, y: 0), control1: CGPoint(x: r * 0.25, y: r * 1.3), control2: CGPoint(x: r, y: r * 0.75))
        p.addArc(center: .zero, radius: r, startAngle: 0, endAngle: .pi, clockwise: true)
        p.addCurve(to: CGPoint(x: 0, y: r * 2.1), control1: CGPoint(x: -r, y: r * 0.75), control2: CGPoint(x: -r * 0.25, y: r * 1.3))
        p.closeSubpath()
        return p
    }

    /// The stream between two depths. Thinner the faster it falls, and never quite straight.
    private func column(x: CGFloat, top: CGFloat, from: CGFloat, to: CGFloat, time: Double, start: CGFloat) -> CGPath {
        let n = 30, long = max(0.01, to - from), round = min(long / 2, 9 * unit)
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in 0...n {
            let y = from + long * CGFloat(i) / CGFloat(n)
            let speed = sqrt(start * start + 2 * pull * y)
            var half = 5.6 * unit * pow(start / speed, 0.38)
            half *= 1 + 0.13 * sin(y / (15 * unit) - CGFloat(time) * 24)
            // Round in front, and pointed where it ends. At the edge it comes out wide.
            half *= sqrt(max(0, 1 - pow(max(0, 1 - (to - y) / round), 2)))
            if from > 0 { half *= min(1, (y - from) / (round * 2.5)) } else { half += 5 * unit * exp(-y / (5 * unit)) }
            let sway = 1.1 * unit * sin(y / (34 * unit) - CGFloat(time) * 9)
            left.append(CGPoint(x: x - half + sway, y: top - y))
            right.append(CGPoint(x: x + half + sway, y: top - y))
        }
        let p = CGMutablePath()
        p.addLines(between: left + right.reversed())
        p.closeSubpath()
        return p
    }
}
