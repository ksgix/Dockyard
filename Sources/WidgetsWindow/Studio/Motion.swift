// Movement that goes on and on. Core Animation does it, so the app itself sleeps meanwhile.
import AppKit
import SwiftUI

/// Wraps a view and spins it, lets it float, and so on.
struct Looping<Content: View>: NSViewRepresentable {
    let loop: String
    let speed: Double
    @ViewBuilder let content: Content

    func makeNSView(context: Context) -> LoopView { LoopView(NSHostingView(rootView: AnyView(content))) }
    func updateNSView(_ v: LoopView, context: Context) {
        (v.inside as? NSHostingView<AnyView>)?.rootView = AnyView(content.environment(\.self, context.environment))
        v.set(context.environment.accessibilityReduceMotion ? "none" : loop, speed)
    }
}

final class LoopView: NSView {
    let inside: NSView
    private var now = ("", 0.0, CGSize.zero)
    private var wanted = ("none", 1.0)

    init(_ inside: NSView) {
        self.inside = inside
        super.init(frame: .zero)
        wantsLayer = true
        inside.wantsLayer = true
        (inside as? NSHostingView<AnyView>)?.sizingOptions = []
        addSubview(inside)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); inside.frame = bounds; apply() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); now.0 = ""; apply() }

    func set(_ loop: String, _ speed: Double) { wanted = (loop, speed); apply() }

    private func apply() {
        guard let l = inside.layer, bounds.width > 0, now != (wanted.0, wanted.1, bounds.size) else { return }
        now = (wanted.0, wanted.1, bounds.size)
        l.removeAnimation(forKey: "loop")
        guard window != nil else { return }
        // AppKit keeps a view's anchor in the corner, so turn around the middle by hand.
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        func about(_ t: CATransform3D) -> NSValue { NSValue(caTransform3D: CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-c.x, -c.y, 0), t), CATransform3DMakeTranslation(c.x, c.y, 0))) }
        func turn(_ degrees: Double) -> NSValue { about(CATransform3DMakeRotation(degrees * .pi / 180, 0, 0, 1)) }
        func size(_ s: Double) -> NSValue { about(CATransform3DMakeScale(s, s, 1)) }
        let a: CAKeyframeAnimation, time: Double
        switch wanted.0 {
        case "spin": a = CAKeyframeAnimation(keyPath: "transform"); a.values = (0...8).map { turn(Double($0) * 45) }; time = 6
        case "pulse": a = CAKeyframeAnimation(keyPath: "transform"); a.values = [size(1), size(1.12), size(1)]; time = 1.4
        case "breathe": a = CAKeyframeAnimation(keyPath: "transform"); a.values = [size(1), size(1.05), size(1)]; time = 5
        case "float": a = CAKeyframeAnimation(keyPath: "transform"); a.values = [0, -0.09, 0].map { NSValue(caTransform3D: CATransform3DMakeTranslation(0, bounds.height * $0, 0)) }; time = 3.6
        case "swing": a = CAKeyframeAnimation(keyPath: "transform"); a.values = [turn(-9), turn(9), turn(-9)]; time = 2.4
        // Larger than its frame all the time, so a moving picture never shows an edge.
        case "drift":
            a = CAKeyframeAnimation(keyPath: "transform"); time = 40
            func at(_ s: Double, _ x: Double, _ y: Double) -> NSValue { about(CATransform3DConcat(CATransform3DMakeScale(s, s, 1), CATransform3DMakeTranslation(bounds.width * x, bounds.height * y, 0))) }
            a.values = [at(1.06, 0.02, 0.02), at(1.18, -0.06, -0.04), at(1.06, 0.02, 0.02)]
        case "blink": a = CAKeyframeAnimation(keyPath: "opacity"); a.values = [1, 0.15, 1]; time = 1.6
        default: return
        }
        if wanted.0 != "spin" { a.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut)] }
        a.duration = time / max(0.05, wanted.1)
        a.repeatCount = .infinity
        a.calculationMode = .linear
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
        l.add(a, forKey: "loop")
    }
}

/// Soft colours that wander through each other.
struct Glow: NSViewRepresentable {
    let colors: [NSColor]
    var speed = 1.0
    func makeNSView(context: Context) -> GlowView { GlowView() }
    func updateNSView(_ v: GlowView, context: Context) { v.set(colors, speed, still: context.environment.accessibilityReduceMotion) }
}

final class GlowView: NSView {
    private var blobs: [CAGradientLayer] = []
    private var colors: [NSColor] = [], speed = 1.0, still = false, built = CGSize.zero

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.masksToBounds = true }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); build() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); built = .zero; build() }

    func set(_ c: [NSColor], _ s: Double, still: Bool) {
        guard c != colors || s != speed || still != self.still else { return }
        colors = c; speed = s; self.still = still; built = .zero
        build()
    }

    private func build() {
        guard let layer, bounds.width > 1, built != bounds.size, !colors.isEmpty else { return }
        built = bounds.size
        blobs.forEach { $0.removeFromSuperlayer() }
        layer.backgroundColor = colors[0].blended(withFraction: 0.35, of: .black)?.cgColor
        let r = max(bounds.width, bounds.height) * 1.1
        blobs = (0..<4).map { i in
            let g = CAGradientLayer(), c = colors[(i + 1) % colors.count]
            g.type = .radial
            g.colors = [c.withAlphaComponent(0.85).cgColor, c.withAlphaComponent(0).cgColor]
            g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1)
            g.bounds = CGRect(x: 0, y: 0, width: r, height: r)
            let spots = (0..<5).map { k in
                CGPoint(x: bounds.width * (0.5 + 0.45 * cos(Double(k) * 1.2566 + Double(i) * 1.9)), y: bounds.height * (0.5 + 0.45 * sin(Double(k) * 1.2566 * (i % 2 == 0 ? 1 : -1) + Double(i) * 2.3)))
            }
            g.position = spots[0]
            layer.addSublayer(g)
            if !still {
                let a = CAKeyframeAnimation(keyPath: "position")
                a.values = (spots + [spots[0]]).map { NSValue(point: $0) }
                a.calculationMode = .cubicPaced
                a.duration = (16 + Double(i) * 5) / max(0.05, speed)
                a.repeatCount = .infinity
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                g.add(a, forKey: "wander")
            }
            return g
        }
    }
}

/// snow, sparks, bubbles or stars.
struct Particles: NSViewRepresentable {
    let style: String
    let color: NSColor
    var speed = 1.0, size = 1.0
    func makeNSView(context: Context) -> ParticlesView { ParticlesView() }
    func updateNSView(_ v: ParticlesView, context: Context) { v.set(style, color, speed, size, still: context.environment.accessibilityReduceMotion) }
}

final class ParticlesView: NSView {
    private let emitter = CAEmitterLayer()
    private var now = "", wanted = (style: "snow", color: NSColor.white, speed: 1.0, size: 1.0, still: false)

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.masksToBounds = true; layer?.addSublayer(emitter) }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); build() }
    func set(_ style: String, _ color: NSColor, _ speed: Double, _ size: Double, still: Bool) { wanted = (style, color, speed, size, still); build() }

    private static let dot: CGImage? = {
        let g = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let g, let f = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0.8), CGColor(gray: 1, alpha: 0)] as CFArray, locations: [0, 0.35, 1]) else { return nil }
        g.drawRadialGradient(f, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
        return g.makeImage()
    }()

    private func build() {
        let key = "\(wanted)\(bounds.size)"
        guard bounds.width > 1, key != now else { return }
        now = key
        let w = bounds.width, h = bounds.height, up = wanted.style == "bubbles" || wanted.style == "sparks", all = wanted.style == "stars" || wanted.style == "fireflies"
        emitter.frame = bounds
        emitter.emitterShape = all ? .rectangle : .line
        emitter.emitterMode = .surface
        emitter.emitterPosition = CGPoint(x: w / 2, y: all ? h / 2 : up ? -6 : h + 6)
        emitter.emitterSize = CGSize(width: w, height: all ? h : 1)
        emitter.renderMode = wanted.style == "sparks" || wanted.style == "fireflies" ? .additive : .unordered
        let c = CAEmitterCell()
        c.contents = Self.dot
        c.color = wanted.color.cgColor
        c.alphaRange = 0.5
        let area = Float(min(1.5, w / 300))
        let k = CGFloat(wanted.size)
        switch wanted.style {
        case "stars":
            c.birthRate = 7 * area; c.lifetime = 4; c.velocity = 0; c.scale = 0.1 * k; c.scaleRange = 0.07 * k; c.alphaSpeed = -0.25
        case "bubbles":
            c.birthRate = 5 * area; c.lifetime = Float(h / 26) + 2; c.velocity = 30; c.velocityRange = 14; c.emissionLongitude = .pi / 2; c.emissionRange = 0.3; c.scale = 0.3 * k; c.scaleRange = 0.22 * k
        case "fireflies":
            c.birthRate = 5 * area; c.lifetime = 6; c.lifetimeRange = 2; c.velocity = 12; c.velocityRange = 10; c.emissionRange = .pi * 2; c.scale = 0.04 * k; c.scaleRange = 0.04 * k; c.scaleSpeed = 0.05 * k; c.alphaSpeed = -0.16
        case "sparks":
            c.birthRate = 12 * area; c.lifetime = 3; c.velocity = h / 3; c.velocityRange = h / 5; c.emissionLongitude = .pi / 2; c.emissionRange = 0.7; c.scale = 0.12 * k; c.scaleRange = 0.07 * k; c.alphaSpeed = -0.33
        default:
            c.birthRate = 14 * area; c.lifetime = Float(h / 28) + 2; c.velocity = 34; c.velocityRange = 14; c.emissionLongitude = -.pi / 2; c.emissionRange = 0.35; c.scale = 0.2 * k; c.scaleRange = 0.12 * k; c.xAcceleration = 2
        }
        emitter.speed = Float(wanted.speed)
        // As if it had been going on for a while.
        emitter.beginTime = CACurrentMediaTime() - 8
        emitter.emitterCells = wanted.still ? [] : [c]
    }
}

/// Clock hands that sweep.
struct Hands: NSViewRepresentable {
    var zone = TimeZone.current
    var color = NSColor.white, accent = NSColor.systemOrange
    var seconds = true, width = 1.0
    func makeNSView(context: Context) -> HandsView { HandsView() }
    func updateNSView(_ v: HandsView, context: Context) { v.set(self) }
}

final class HandsView: NSView {
    private let hour = CALayer(), minute = CALayer(), second = CALayer(), pin = CALayer()
    private var now = "", wanted = Hands()

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; for l in [hour, minute, second, pin] { layer?.addSublayer(l) } }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); build() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); now = ""; build() }
    func set(_ h: Hands) { wanted = h; build() }

    private func build() {
        let key = "\(wanted)\(bounds.size)"
        guard bounds.width > 1, key != now else { return }
        now = key
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let r = min(bounds.width, bounds.height) / 2, c = CGPoint(x: bounds.midX, y: bounds.midY)
        let day = Date().timeIntervalSince1970 + Double(wanted.zone.secondsFromGMT())
        func hand(_ l: CALayer, _ long: CGFloat, _ wide: CGFloat, _ back: CGFloat, _ color: NSColor, _ turn: Double) {
            let h = r * (long + back)
            l.bounds = CGRect(x: 0, y: 0, width: max(1, r * wide * wanted.width), height: h)
            l.anchorPoint = CGPoint(x: 0.5, y: back / (long + back))
            l.position = c
            l.cornerRadius = l.bounds.width / 2
            l.backgroundColor = color.cgColor
            let from = -2 * .pi * day.truncatingRemainder(dividingBy: turn) / turn
            l.transform = CATransform3DMakeRotation(from, 0, 0, 1)
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = from
            a.toValue = from - 2 * .pi
            a.duration = turn
            a.repeatCount = .infinity
            let rate: Float = turn == 60 ? 30 : 1
            a.preferredFrameRateRange = CAFrameRateRange(minimum: min(rate, 8), maximum: max(rate, 8), preferred: max(rate, 8))
            l.add(a, forKey: "turn")
        }
        hand(hour, 0.5, 0.075, 0, wanted.color, 43200)
        hand(minute, 0.78, 0.055, 0, wanted.color, 3600)
        hand(second, 0.86, 0.018, 0.16, wanted.accent, 60)
        second.isHidden = !wanted.seconds
        let p = r * 0.1 * wanted.width
        pin.frame = CGRect(x: c.x - p / 2, y: c.y - p / 2, width: p, height: p)
        pin.cornerRadius = p / 2
        pin.backgroundColor = (wanted.seconds ? wanted.accent : wanted.color).cgColor
    }
}
