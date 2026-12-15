// The animated sky behind the weather widget.
//
// Built from Core Animation layers rather than drawn frame by frame: once the layers
// and their animations are set up, the system's render server moves them at the
// display's frame rate, so the sky stays smooth while Widgets Window itself does no work.
// Clouds are soft shaded images generated once per sky, rain and snow are small layers
// that fall forever with random phases, and the moon shows today's real phase.
import AppKit
import CoreImage
import QuartzCore
import SwiftUI

struct SkyScene: NSViewRepresentable {
    let sky: Sky
    let isDay: Bool
    /// Where the sun or moon sits, as a fraction of the width.
    var sunX: CGFloat = 0.17
    var corner: CGFloat = 0
    /// Fades the right side out, so the sky melts into what's behind.
    var fade = false
    var opacity: CGFloat = 1

    func makeNSView(context: Context) -> SkyView { SkyView() }

    func updateNSView(_ view: SkyView, context: Context) {
        view.configure(.init(sky: sky, isDay: isDay, sunX: sunX, corner: corner, fade: fade, opacity: opacity))
        view.paused = context.environment.accessibilityReduceMotion
        let hover = context.environment.hover
        view.feel(hover.moves ? hover.spot : nil)
    }
}

final class SkyView: NSView {
    struct Config: Equatable {
        var sky: Sky
        var isDay: Bool
        var sunX: CGFloat
        var corner: CGFloat
        var fade: Bool
        var opacity: CGFloat
    }

    let scene = CALayer()
    private var config: Config?
    private var builtSize = CGSize.zero
    private var builtScale: CGFloat = 0

    /// Freezes the sky when Reduce Motion is on.
    var paused = false {
        didSet { if paused != oldValue { applyPause() } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(scene)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Hover, clicks and drags belong to the widget on top.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(_ c: Config) {
        guard c != config else { return }
        config = c
        rebuild()
    }

    override func layout() {
        super.layout()
        if bounds.size != builtSize { rebuild() }
    }

    /// The window closed: let go of the cloud pictures.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { CloudImages.clear() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if (window?.backingScaleFactor ?? 2) != builtScale { rebuild() }
    }

    func rebuild() {
        guard let c = config, bounds.width > 1, bounds.height > 1 else { return }
        if scene.superlayer == nil { layer?.addSublayer(scene) }
        let scale = window?.backingScaleFactor ?? 2
        builtSize = bounds.size
        builtScale = scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scene.frame = bounds
        scene.sublayers = nil
        scene.opacity = Float(c.opacity)
        scene.masksToBounds = true
        scene.cornerRadius = c.corner
        scene.cornerCurve = .continuous
        if c.fade {
            let m = CAGradientLayer()
            m.frame = bounds
            m.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
            m.locations = [0, 0.55, 1]
            m.startPoint = CGPoint(x: 0, y: 0.5)
            m.endPoint = CGPoint(x: 1, y: 0.5)
            scene.mask = m
        } else {
            scene.mask = nil
        }
        SkyPainter(scene: scene, size: bounds.size, scale: scale, config: c).build()
        CATransaction.commit()
    }

    private var felt: CGPoint?

    /// The pointer, -1...1 from the centre with y down, or nil when it has left: clouds make
    /// way for it, rain and snow blow with it, and the sun, moon and stars shift in depth.
    func feel(_ spot: CGPoint?) {
        guard spot != felt, let layers = scene.sublayers else { return }
        felt = spot
        let w = bounds.width, h = bounds.height
        let p = spot ?? .zero
        let pointer = CGPoint(x: (p.x + 1) / 2 * w, y: (1 - p.y) / 2 * h)
        CATransaction.begin()
        CATransaction.setAnimationDuration(spot == nil ? 1.4 : 0.7)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        for layer in layers {
            switch layer.name {
            case "cloud":
                guard spot != nil else { layer.transform = CATransform3DIdentity; continue }
                let at = (layer.presentation() ?? layer).position
                let dx = at.x - pointer.x, dy = at.y - pointer.y
                let far = max(1, hypot(dx, dy))
                let push = max(0, 1 - far / (h * 1.1)) * h * 0.3
                layer.transform = CATransform3DMakeTranslation(dx / far * push, dy / far * push * 0.6, 0)
            case "wind":
                var lean = CATransform3DIdentity
                lean.m21 = -p.x * 0.3   // sideways by height: the fall slants towards the pointer
                layer.transform = lean
            case "body":
                layer.transform = CATransform3DMakeTranslation(p.x * w * 0.02, -p.y * h * 0.02, 0)
            case "stars":
                layer.transform = CATransform3DMakeTranslation(-p.x * w * 0.012, p.y * h * 0.012, 0)
            default: break
            }
        }
        CATransaction.commit()
    }

    private func applyPause() {
        if paused, scene.speed != 0 {
            let now = scene.convertTime(CACurrentMediaTime(), from: nil)
            scene.speed = 0
            scene.timeOffset = now
        } else if !paused, scene.speed == 0 {
            let stoppedAt = scene.timeOffset
            scene.speed = 1
            scene.timeOffset = 0
            scene.beginTime = 0
            scene.beginTime = scene.convertTime(CACurrentMediaTime(), from: nil) - stoppedAt
        }
    }
}

// MARK: - Building a sky

@MainActor
private struct SkyPainter {
    let scene: CALayer
    let size: CGSize
    let scale: CGFloat
    let config: SkyView.Config

    private var w: CGFloat { size.width }
    private var h: CGFloat { size.height }
    private var sky: Sky { config.sky }
    private var day: Bool { config.isDay }
    /// Lengths are tuned for a 68 pt tall sky and grow with the sky.
    private var unit: CGFloat { h / 68 }

    func build() {
        background()
        switch sky {
        case .clear:
            heavens()
        case .partly:
            heavens()
            clouds(.scattered)
        case .cloudy:
            clouds(.overcast)
        case .fog:
            clouds(.thin)
            fog()
        case .drizzle:
            group("wind").rain(density: 0.35, fall: 1.0...1.4, length: 0.06...0.09, alpha: 0.35...0.6)
            clouds(.overcastTop)
        case .rain:
            group("wind").rain(density: 1, fall: 0.45...0.7, length: 0.11...0.18, alpha: 0.35...0.75)
            clouds(.overcastTop)
        case .snow:
            clouds(.overcastTop)
            group("wind").snow()   // in front: it falls all the way down the picture
        case .storm:
            group("wind").rain(density: 1.35, fall: 0.38...0.55, length: 0.13...0.2, alpha: 0.35...0.75)
            clouds(.overcastTop)
            lightning()
        }
    }

    /// The same painter, drawing into a layer of its own that can move as one.
    private func group(_ name: String) -> SkyPainter {
        let layer = CALayer()
        layer.name = name
        layer.frame = CGRect(origin: .zero, size: size)
        scene.addSublayer(layer)
        return SkyPainter(scene: layer, size: size, scale: scale, config: config)
    }

    private func heavens() {
        if day {
            group("body").sun()
        } else {
            group("stars").stars()
            group("body").moon()
        }
    }

    /// Drops and flakes grow with the sky, so a big sky needs far fewer per area.
    private var crowd: CGFloat { pow(max(1, unit), 1.25) }

    // MARK: Sky colour

    private var palette: [NSColor] {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        switch (sky, day) {
        case (.clear, true): return [c(0.11, 0.40, 0.86), c(0.30, 0.60, 0.95), c(0.62, 0.81, 0.98)]
        case (.partly, true): return [c(0.17, 0.45, 0.85), c(0.36, 0.63, 0.93), c(0.64, 0.80, 0.95)]
        case (.clear, false), (.partly, false): return [c(0.01, 0.02, 0.08), c(0.04, 0.07, 0.18), c(0.11, 0.15, 0.31)]
        case (.cloudy, true): return [c(0.43, 0.49, 0.57), c(0.57, 0.63, 0.70), c(0.71, 0.75, 0.80)]
        case (.fog, true): return [c(0.60, 0.64, 0.68), c(0.71, 0.74, 0.77), c(0.81, 0.83, 0.85)]
        case (.snow, true): return [c(0.55, 0.61, 0.70), c(0.69, 0.74, 0.81), c(0.84, 0.87, 0.91)]
        case (.storm, _): return [c(0.07, 0.08, 0.12), c(0.14, 0.15, 0.21), c(0.23, 0.24, 0.30)]
        case (_, true): return [c(0.27, 0.32, 0.40), c(0.38, 0.44, 0.52), c(0.50, 0.55, 0.62)]
        // Snow clouds and snow on the ground throw the city's light back.
        case (.snow, false): return [c(0.20, 0.23, 0.31), c(0.25, 0.29, 0.38), c(0.33, 0.37, 0.47)]
        case (_, false): return [c(0.04, 0.05, 0.09), c(0.09, 0.11, 0.17), c(0.16, 0.18, 0.25)]
        }
    }

    private func background() {
        let g = CAGradientLayer()
        g.frame = CGRect(origin: .zero, size: size)
        g.colors = palette.map(\.cgColor)
        g.locations = [0, 0.55, 1]
        g.startPoint = CGPoint(x: 0.5, y: 1)   // layers are y-up: 1 is the top
        g.endPoint = CGPoint(x: 0.5, y: 0)
        scene.addSublayer(g)
    }

    // MARK: Sun, moon and stars

    private var bodyCenter: CGPoint {
        CGPoint(x: w * config.sunX, y: h * (sky == .partly ? 0.7 : 0.66))
    }

    private func sun() {
        let c = bodyCenter, r = h * 0.12
        // A warm haze, a bright bloom, then a crisp warm-white disc.
        let haze = radial(c, r * 4.2, [NSColor(srgbRed: 1, green: 0.9, blue: 0.6, alpha: 0.32), NSColor(srgbRed: 1, green: 0.88, blue: 0.6, alpha: 0.08), .clear], [0, 0.4, 1])
        breathe(haze, by: 1.08, over: 7)
        let bloom = radial(c, r * 2, [NSColor(srgbRed: 1, green: 0.98, blue: 0.86, alpha: 0.9), NSColor(srgbRed: 1, green: 0.92, blue: 0.65, alpha: 0.35), .clear], [0, 0.5, 1])
        breathe(bloom, by: 1.05, over: 4.3)
        _ = radial(c, r, [.white, NSColor(srgbRed: 1, green: 0.97, blue: 0.82, alpha: 1), NSColor(srgbRed: 1, green: 0.88, blue: 0.5, alpha: 1), NSColor(srgbRed: 1, green: 0.88, blue: 0.5, alpha: 0)], [0, 0.5, 0.86, 1])
    }

    private func stars() {
        var rng = SeededRandom(7)
        let count = min(90, Int(w * h / 110))
        for _ in 0..<count {
            let d = rng.range(0.6...1.5) * pow(max(1, unit), 0.3)
            let star = CALayer()
            star.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            star.cornerRadius = d / 2
            star.backgroundColor = NSColor(srgbRed: 0.95, green: 0.96, blue: 1, alpha: 1).cgColor
            star.position = CGPoint(x: rng.range(0...1) * w, y: h * rng.range(0.12...0.98))
            // None in front of the moon.
            if hypot(star.position.x - bodyCenter.x, star.position.y - bodyCenter.y) < h * 0.15 { continue }
            let base = Float(rng.range(0.35...0.95))
            star.opacity = base
            scene.addSublayer(star)
            let twinkle = CABasicAnimation(keyPath: "opacity")
            twinkle.fromValue = base
            twinkle.toValue = base * Float(rng.range(0.15...0.5))
            twinkle.duration = Double(rng.range(1.4...4.2))
            twinkle.autoreverses = true
            twinkle.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            loop(twinkle, on: star, phase: rng.range(0...1), fps: 30)
        }
    }

    /// The moon as it looks tonight (northern hemisphere): lit limb plus terminator,
    /// with faint earthshine on the dark part and a few maria.
    private func moon() {
        let c = bodyCenter, r = h * 0.12
        let glow = radial(c, r * 3.6, [NSColor(srgbRed: 0.85, green: 0.9, blue: 1, alpha: 0.22), .clear], [0, 1])
        breathe(glow, by: 1.05, over: 6)

        let disc = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        let earthshine = CAShapeLayer()
        earthshine.path = CGPath(ellipseIn: disc, transform: nil)
        earthshine.fillColor = NSColor(srgbRed: 0.7, green: 0.76, blue: 0.9, alpha: 0.13).cgColor
        scene.addSublayer(earthshine)

        let lit = CALayer()
        lit.frame = disc
        let surface = CAGradientLayer()
        surface.type = .radial
        surface.frame = lit.bounds
        surface.colors = [NSColor(srgbRed: 1, green: 0.99, blue: 0.94, alpha: 1).cgColor, NSColor(srgbRed: 0.93, green: 0.92, blue: 0.86, alpha: 1).cgColor]
        surface.startPoint = CGPoint(x: 0.42, y: 0.6)
        surface.endPoint = CGPoint(x: 1, y: 1)
        lit.addSublayer(surface)
        var rng = SeededRandom(11)
        for _ in 0..<5 {
            let m = CALayer()
            let d = r * rng.range(0.28...0.6)
            m.frame = CGRect(x: rng.range(0.15...0.75) * r * 2 - d / 2, y: rng.range(0.2...0.8) * r * 2 - d / 2, width: d, height: d * 0.8)
            m.cornerRadius = d * 0.4
            m.backgroundColor = NSColor(srgbRed: 0.55, green: 0.56, blue: 0.6, alpha: 0.16).cgColor
            lit.addSublayer(m)
        }
        let shape = CAShapeLayer()
        shape.path = Self.litPath(center: CGPoint(x: r, y: r), radius: r, phase: Self.moonPhase())
        lit.mask = shape
        lit.shadowColor = NSColor(srgbRed: 0.9, green: 0.93, blue: 1, alpha: 1).cgColor
        lit.shadowRadius = r * 0.35
        lit.shadowOpacity = 0.5
        lit.shadowOffset = .zero
        scene.addSublayer(lit)
    }

    /// 0 new, 0.25 first quarter, 0.5 full, 0.75 last quarter.
    static func moonPhase(_ date: Date = Date()) -> Double {
        let knownNewMoon = Date(timeIntervalSince1970: 947_182_440)   // 6 Jan 2000, 18:14 UTC
        let p = (date.timeIntervalSince(knownNewMoon) / 86_400 / 29.530588853).truncatingRemainder(dividingBy: 1)
        return p < 0 ? p + 1 : p
    }

    static func litPath(center c: CGPoint, radius r: CGFloat, phase p: Double) -> CGPath {
        let k = CGFloat(cos(2 * .pi * p))          // where the terminator crosses: 1 new, -1 full
        let side: CGFloat = p < 0.5 ? 1 : -1      // waxing: lit on the right
        let path = CGMutablePath()
        let n = 48
        for i in 0...n {                          // the lit limb, bottom to top
            let a = -CGFloat.pi / 2 + .pi * CGFloat(i) / CGFloat(n)
            let pt = CGPoint(x: c.x + side * r * cos(a), y: c.y + r * sin(a))
            i == 0 ? path.move(to: pt) : path.addLine(to: pt)
        }
        for i in 0...n {                          // the terminator, top to bottom
            let a = CGFloat.pi / 2 - .pi * CGFloat(i) / CGFloat(n)
            path.addLine(to: CGPoint(x: c.x + side * r * k * cos(a), y: c.y + r * sin(a)))
        }
        path.closeSubpath()
        return path
    }

    // MARK: Clouds

    private enum Cover { case scattered, overcast, overcastTop, thin }

    /// Shade of the clouds' tops and bellies for this weather.
    private var cloudTone: (top: CGFloat, bottom: CGFloat) {
        let t: (CGFloat, CGFloat)
        switch sky {
        case .clear, .partly: t = (1.0, 0.8)
        case .cloudy: t = (0.94, 0.7)
        case .fog: t = (0.92, 0.82)
        case .snow: t = (0.9, 0.72)
        case .drizzle, .rain: t = (0.74, 0.5)
        case .storm: t = (0.42, 0.22)
        }
        if sky == .snow, !day { return (0.46, 0.36) }
        return day ? t : (t.0 * 0.36, t.1 * 0.3)
    }

    private func clouds(_ cover: Cover) {
        switch cover {
        case .scattered:
            cloudBand(seed: 20, count: 2, top: 0.04...0.2, width: 0.75...0.95, alpha: 0.55, speed: 1.2...1.8)
            cloudBand(seed: 30, count: 2, top: 0.3...0.55, width: 1.0...1.3, alpha: 0.97, speed: 2.4...3.4)
        case .overcast:
            cloudBand(seed: 40, count: 4, top: -0.15...0.25, width: 1.3...1.8, alpha: 0.8, speed: 1.4...2.2)
            cloudBand(seed: 50, count: 4, top: 0.2...0.6, width: 1.3...1.9, alpha: 0.97, speed: 2.6...3.8)
        case .overcastTop:
            cloudDeck()
            cloudBand(seed: 60, count: 4, top: -0.3...(-0.1), width: 1.4...2.0, alpha: 0.9, speed: 1.4...2.2)
            cloudBand(seed: 70, count: 4, top: -0.24...0.08, width: 1.2...1.7, alpha: 1, speed: 2.4...3.6)
            // Ragged scraps under the base, so it doesn't end in a straight line.
            cloudBand(seed: 75, count: 3, top: 0.2...0.34, width: 0.6...0.9, alpha: 0.55, speed: 3.6...4.8)
        case .thin:
            cloudBand(seed: 80, count: 3, top: 0.0...0.35, width: 1.3...1.8, alpha: 0.45, speed: 0.8...1.4)
        }
    }

    /// A solid layer of cloud across the top that thins downwards, behind the puffs.
    private func cloudDeck() {
        let tone = cloudTone
        let v = (tone.top + tone.bottom) / 2
        let t = CloudImages.tint(v)
        let color = NSColor(srgbRed: t.r, green: t.g, blue: t.b, alpha: 1)
        let deck = CAGradientLayer()
        deck.frame = CGRect(origin: .zero, size: size)
        deck.colors = [color.cgColor, color.withAlphaComponent(0.85).cgColor, color.withAlphaComponent(0).cgColor]
        deck.locations = [0, 0.3, 0.62]
        deck.startPoint = CGPoint(x: 0.5, y: 1)
        deck.endPoint = CGPoint(x: 0.5, y: 0)
        scene.addSublayer(deck)
    }

    /// `top` is where a cloud's top edge sits (fraction of the height, from the top);
    /// widths are in heights; speeds in points per second for a 68 pt tall sky.
    private func cloudBand(seed: Int, count: Int, top: ClosedRange<CGFloat>, width: ClosedRange<CGFloat>,
                           alpha: Float, speed: ClosedRange<CGFloat>) {
        var rng = SeededRandom(seed)
        let tone = cloudTone
        for i in 0..<count {
            let cw = h * rng.range(width), ch = cw * 0.56
            let y = h - (h * rng.range(top) + ch / 2)
            let cloud = CALayer()
            cloud.name = "cloud"
            cloud.bounds = CGRect(x: 0, y: 0, width: cw, height: ch)
            cloud.opacity = alpha
            CloudImages.fill(cloud, seed: seed * 10 + i, size: CGSize(width: cw, height: ch), top: tone.top, bottom: tone.bottom)
            scene.addSublayer(cloud)

            let from = -cw / 2, to = w + cw / 2
            let drift = CABasicAnimation(keyPath: "position")
            drift.fromValue = CGPoint(x: from, y: y)
            drift.toValue = CGPoint(x: to, y: y)
            drift.duration = Double((to - from) / (rng.range(speed) * unit))
            let phase = (CGFloat(i) + rng.range(0.1...0.9)) / CGFloat(count)
            cloud.position = CGPoint(x: from + (to - from) * phase, y: y)
            loop(drift, on: cloud, phase: phase, fps: 30)
        }
    }

    // MARK: Rain, snow, fog, lightning

    private func rain(density: CGFloat, fall: ClosedRange<CGFloat>, length: ClosedRange<CGFloat>, alpha: ClosedRange<CGFloat>) {
        var rng = SeededRandom(90)
        let count = Int(density * w * h / 62 / crowd * 1.3)
        let slant: CGFloat = 0.2                         // sideways drift per point of fall
        let angle = atan(slant)
        for _ in 0..<count {
            let depth = rng.range(0...1)                 // 0 far, 1 near
            let len = h * (length.lowerBound + (length.upperBound - length.lowerBound) * depth) / pow(max(1, unit), 0.3)
            let drop = CALayer()
            drop.bounds = CGRect(x: 0, y: 0, width: max(0.7, pow(unit, 0.35) * (0.7 + 0.6 * depth)), height: len)   // a big sky shows more rain, not fatter drops
            drop.contents = CloudImages.streak
            drop.opacity = Float(alpha.lowerBound + (alpha.upperBound - alpha.lowerBound) * depth)
            drop.transform = CATransform3DMakeRotation(-angle, 0, 0, 1)
            scene.addSublayer(drop)

            let travel = h + len * 2
            let x0 = rng.range(-0.15...1.15) * (w + travel * slant)   // wider than the sky, for when it slants
            let start = CGPoint(x: x0, y: h + len), end = CGPoint(x: x0 - travel * slant, y: -len)
            let fallAnim = CABasicAnimation(keyPath: "position")
            fallAnim.fromValue = start
            fallAnim.toValue = end
            // Near drops fall a little faster.
            fallAnim.duration = Double(fall.upperBound - (fall.upperBound - fall.lowerBound) * depth) * Double(rng.range(0.9...1.1))
            let phase = rng.range(0...1)
            drop.position = CGPoint(x: start.x + (end.x - start.x) * phase, y: start.y + (end.y - start.y) * phase)
            loop(fallAnim, on: drop, phase: phase, fps: 60)
        }
    }

    /// Small soft flakes: many far ones, dim and slow, and a few near ones. Their size barely
    /// grows with the sky; a big sky shows more snow, not snowballs.
    private func snow() {
        var rng = SeededRandom(100)
        let grain = pow(max(1, unit), 0.4)
        let count = min(340, Int(w * h / 75 / crowd * 1.5))
        for _ in 0..<count {
            let depth = pow(rng.range(0...1), 2)         // 0 far, 1 near; mostly far
            let d = grain * (1.2 + 2.6 * depth)
            let flake = CALayer()
            flake.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            flake.contents = CloudImages.flake
            flake.opacity = Float(0.45 + 0.5 * depth)
            scene.addSublayer(flake)

            let x = rng.range(-0.18...1.18) * w
            let start = CGPoint(x: x, y: h + d), end = CGPoint(x: x - h * 0.08, y: -d)
            let fallAnim = CABasicAnimation(keyPath: "position")
            fallAnim.fromValue = start
            fallAnim.toValue = end
            fallAnim.duration = Double((19 - 9 * depth) * rng.range(0.85...1.15))
            let phase = rng.range(0...1)
            flake.position = CGPoint(x: start.x + (end.x - start.x) * phase, y: start.y + (end.y - start.y) * phase)
            loop(fallAnim, on: flake, phase: phase, fps: 30)

            let sway = CABasicAnimation(keyPath: "position.x")
            sway.isAdditive = true
            let a = h * rng.range(0.008...0.028)
            sway.fromValue = -a
            sway.toValue = a
            sway.duration = Double(rng.range(2.2...4.5))
            sway.autoreverses = true
            sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            loop(sway, on: flake, phase: rng.range(0...1), fps: 30, key: "sway")
        }
    }

    private func fog() {
        var rng = SeededRandom(110)
        // An even haze, then broad soft banks drifting through it.
        let haze = CAGradientLayer()
        haze.frame = CGRect(origin: .zero, size: size)
        let mist = NSColor(white: day ? 0.92 : 0.5, alpha: 1)
        haze.colors = [mist.withAlphaComponent(0.1).cgColor, mist.withAlphaComponent(0.35).cgColor]
        haze.startPoint = CGPoint(x: 0.5, y: 1)
        haze.endPoint = CGPoint(x: 0.5, y: 0)
        scene.addSublayer(haze)
        for (i, y) in [0.35, 0.62, 0.88].enumerated() {
            let bank = radial(CGPoint(x: w * rng.range(0.3...0.7), y: h * (1 - y)), 1,
                              [mist.withAlphaComponent(0.42), mist.withAlphaComponent(0.16), mist.withAlphaComponent(0)], [0, 0.55, 1])
            bank.bounds = CGRect(x: 0, y: 0, width: w * 1.9, height: h * 0.55)
            let drift = CABasicAnimation(keyPath: "position.x")
            drift.isAdditive = true
            drift.fromValue = -w * 0.18
            drift.toValue = w * 0.18
            drift.duration = Double(rng.range(11...19)) + Double(i)
            drift.autoreverses = true
            drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            loop(drift, on: bank, phase: rng.range(0...1), fps: 30)
        }
    }

    private func lightning() {
        let flash = CALayer()
        flash.frame = CGRect(origin: .zero, size: size)
        flash.backgroundColor = NSColor(srgbRed: 0.82, green: 0.86, blue: 1, alpha: 1).cgColor
        flash.opacity = 0
        scene.addSublayer(flash)

        for (n, (x, period, offset)) in [(0.66, 6.3, 0.0), (0.3, 9.1, 0.45)].enumerated() {
            var rng = SeededRandom(120 + n)
            let bolt = CAShapeLayer()
            let path = CGMutablePath()
            var p = CGPoint(x: w * x, y: h * 0.86)
            path.move(to: p)
            var branchFrom: CGPoint?
            while p.y > h * 0.08 {
                p = CGPoint(x: p.x + h * rng.range(-0.09...0.09), y: p.y - h * rng.range(0.07...0.14))
                path.addLine(to: p)
                if branchFrom == nil, p.y < h * 0.6 { branchFrom = p }
            }
            if var b = branchFrom {
                path.move(to: b)
                for _ in 0..<3 {
                    b = CGPoint(x: b.x + h * rng.range(0.03...0.1), y: b.y - h * rng.range(0.06...0.1))
                    path.addLine(to: b)
                }
            }
            bolt.path = path
            bolt.fillColor = nil
            bolt.strokeColor = NSColor(srgbRed: 0.97, green: 0.97, blue: 1, alpha: 1).cgColor
            bolt.lineWidth = max(1, h * 0.02)
            bolt.lineJoin = .miter
            bolt.shadowColor = NSColor(srgbRed: 0.65, green: 0.75, blue: 1, alpha: 1).cgColor
            bolt.shadowRadius = h * 0.07
            bolt.shadowOpacity = 1
            bolt.shadowOffset = .zero
            bolt.opacity = 0
            scene.addSublayer(bolt)

            // A strike is a quick double flicker, then darkness until the next one.
            let times: [NSNumber] = [0, 0.8, 0.805, 0.82, 0.83, 0.87, 1]
            let strike = CAKeyframeAnimation(keyPath: "opacity")
            strike.values = [0, 0, 1, 0.15, 0.9, 0, 0]
            strike.keyTimes = times
            strike.duration = period
            loop(strike, on: bolt, phase: offset, fps: 60)
            let glow = CAKeyframeAnimation(keyPath: "opacity")
            glow.values = [0, 0, 0.42, 0.06, 0.32, 0, 0]
            glow.keyTimes = times
            glow.duration = period
            loop(glow, on: flash, phase: offset, fps: 60, key: "flash\(n)")
        }
    }

    // MARK: Helpers

    @discardableResult
    private func radial(_ c: CGPoint, _ r: CGFloat, _ colors: [NSColor], _ locations: [NSNumber]) -> CAGradientLayer {
        let g = CAGradientLayer()
        g.type = .radial
        g.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
        g.position = c
        g.colors = colors.enumerated().map { i, c in
            // "Clear" is see-through black; fading to it leaves a dark ring.
            c.alphaComponent == 0 && i > 0 ? colors[i - 1].withAlphaComponent(0).cgColor : c.cgColor
        }
        g.locations = locations
        g.startPoint = CGPoint(x: 0.5, y: 0.5)
        g.endPoint = CGPoint(x: 1, y: 1)
        scene.addSublayer(g)
        return g
    }

    private func breathe(_ layer: CALayer, by factor: CGFloat, over seconds: Double) {
        let a = CABasicAnimation(keyPath: "transform.scale")
        a.fromValue = 1
        a.toValue = factor
        a.duration = seconds
        a.autoreverses = true
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        loop(a, on: layer, phase: 0, fps: 30)
    }

    /// Repeats forever, starting `phase` of the way through, so items don't move in step.
    private func loop(_ a: CAAnimation, on layer: CALayer, phase: CGFloat, fps: Float, key: String = "loop") {
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        a.timeOffset = Double(phase) * a.duration * (a.autoreverses ? 2 : 1)
        a.preferredFrameRateRange = CAFrameRateRange(minimum: fps / 2, maximum: fps, preferred: fps)
        layer.add(a, forKey: key)
    }
}

// MARK: - Generated images

private enum CloudImages {
    @MainActor private static var cache: [String: CGImage] = [:]
    private static let queue = DispatchQueue(label: "dockyard.clouds", qos: .userInitiated)
    private static let ci = CIContext()
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func context(_ pw: Int, _ ph: Int) -> CGContext? {
        CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// A raindrop streak: clear at the tail, bright at the leading end.
    static let streak: CGImage? = {
        guard let ctx = context(4, 48) else { return nil }
        let g = CGGradient(colorsSpace: space, colors: [CGColor(srgbRed: 0.8, green: 0.88, blue: 1, alpha: 0.95),
                                                         CGColor(srgbRed: 0.8, green: 0.88, blue: 1, alpha: 0)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 2, y: 0), end: CGPoint(x: 2, y: 48), options: [])
        return ctx.makeImage()
    }()

    /// A soft snowflake.
    static let flake: CGImage? = {
        guard let ctx = context(24, 24) else { return nil }
        let g = CGGradient(colorsSpace: space, colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0.85), CGColor(gray: 1, alpha: 0)] as CFArray,
                           locations: [0, 0.45, 1])!
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: 12, y: 12), startRadius: 0, endCenter: CGPoint(x: 12, y: 12), endRadius: 12, options: [])
        return ctx.makeImage()
    }()

    /// Puts a cloud in `layer`. A new one is drawn in the background (a big one takes tens of
    /// milliseconds) and fades in when it's ready.
    @MainActor
    static func fill(_ layer: CALayer, seed: Int, size: CGSize, top: CGFloat, bottom: CGFloat) {
        let key = "\(seed)-\(Int(size.width))x\(Int(size.height))-\(top)-\(bottom)"
        if let hit = cache[key] { layer.contents = hit; return }
        if SkySnapshots.running {
            layer.contents = image(seed: seed, size: size, top: top, bottom: bottom)
            return
        }
        queue.async {
            let drawn = image(seed: seed, size: size, top: top, bottom: bottom)
            DispatchQueue.main.async {
                cache[key] = drawn
                layer.contents = drawn
                let appear = CABasicAnimation(keyPath: "opacity")
                appear.fromValue = 0
                appear.duration = 0.6
                layer.add(appear, forKey: "appear")
            }
        }
    }

    @MainActor static func clear() { cache = [:] }

    /// A cloud's grey: nearly neutral when bright, bluer the darker it gets, like the
    /// night around it.
    static func tint(_ v: CGFloat) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let dark = max(0, min(1, (0.6 - v) / 0.3))
        return (min(1, v * (0.98 - 0.12 * dark)), min(1, v * (0.99 - 0.05 * dark)), min(1, v * (1.03 + 0.16 * dark) + 0.01))
    }

    /// A cumulus-like cloud: a flat base, a domed top of overlapping puffs, lit from
    /// above (bright crowns, greyer belly), then blurred a little so the edges are soft.
    /// One pixel per point: it's too soft for Retina detail to show.
    private static func image(seed: Int, size: CGSize, top: CGFloat, bottom: CGFloat) -> CGImage? {
        let scale: CGFloat = 1
        let pw = max(1, Int(size.width * scale)), ph = max(1, Int(size.height * scale))
        guard let ctx = context(pw, ph) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        let W = size.width, H = size.height, pad = H * 0.14
        var rng = SeededRandom(seed)

        var puffs: [CGRect] = []
        let n = 5 + Int(rng.range(0...2.99))
        for i in 0..<n {
            let t = (CGFloat(i) + rng.range(0.3...0.7)) / CGFloat(n)
            let dome = sin(t * .pi)
            let r = H * (0.14 + 0.2 * dome) * rng.range(0.85...1.15)
            let cx = pad + r * 0.6 + (W - 2 * pad - r * 1.2) * t
            let cy = pad + r * 0.85 + H * rng.range(0...0.05)
            puffs.append(CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        }
        for _ in 0..<2 {
            let r = H * rng.range(0.14...0.2)
            let cx = pad + (W - 2 * pad) * rng.range(0.3...0.7)
            puffs.append(CGRect(x: cx - r, y: H * rng.range(0.38...0.5) - r * 0.2, width: r * 2, height: r * 2))
        }
        let shape = CGMutablePath()
        puffs.forEach { shape.addEllipse(in: $0) }
        shape.addRoundedRect(in: CGRect(x: pad + H * 0.12, y: pad, width: W - 2 * pad - H * 0.24, height: H * 0.22),
                             cornerWidth: H * 0.1, cornerHeight: H * 0.1)

        func grey(_ v: CGFloat, _ a: CGFloat = 1) -> CGColor {
            let t = tint(v)
            return CGColor(srgbRed: t.r, green: t.g, blue: t.b, alpha: a)
        }
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        // Body: belly to crown.
        let body = CGGradient(colorsSpace: space, colors: [grey(bottom), grey((top + bottom) / 2), grey(top)] as CFArray, locations: [0, 0.4, 1])!
        ctx.drawLinearGradient(body, start: CGPoint(x: 0, y: pad), end: CGPoint(x: 0, y: H - pad), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        // Sunlit crowns on each puff.
        let crown = CGGradient(colorsSpace: space, colors: [grey(min(1, top * 1.08), 0.55), grey(top, 0)] as CFArray, locations: [0, 1])!
        for p in puffs {
            let c = CGPoint(x: p.midX - p.width * 0.12, y: p.midY + p.height * 0.18)
            ctx.drawRadialGradient(crown, startCenter: c, startRadius: 0, endCenter: c, endRadius: p.width * 0.42, options: [])
        }
        // Shade where puffs overlap the base.
        let belly = CGGradient(colorsSpace: space, colors: [grey(bottom * 0.85, 0.5), grey(bottom, 0)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(belly, start: CGPoint(x: 0, y: pad), end: CGPoint(x: 0, y: pad + H * 0.25), options: [])
        ctx.restoreGState()

        guard let sharp = ctx.makeImage() else { return nil }
        let input = CIImage(cgImage: sharp)
        let soft = input.clampedToExtent().applyingGaussianBlur(sigma: Double(H * 0.035 * scale)).cropped(to: input.extent)
        return ci.createCGImage(soft, from: input.extent) ?? sharp
    }
}

/// Small deterministic generator, so a sky looks the same each time it's rebuilt.
private struct SeededRandom {
    private var state: UInt64

    init(_ seed: Int) {
        state = UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 &+ 0x2545_F491_4F6C_DD1D
        _ = next()
    }

    mutating func next() -> CGFloat {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat((state >> 40) & 0xFF_FFFF) / CGFloat(0x100_0000)
    }

    mutating func range(_ r: ClosedRange<CGFloat>) -> CGFloat {
        r.lowerBound + (r.upperBound - r.lowerBound) * next()
    }
}

// MARK: - Debug snapshots

/// `WidgetsWindow --sky-snapshot out.png` renders every sky, day and night, at card and
/// mini-window sizes into one sheet. Layers are drawn at their resting positions.
@MainActor
enum SkySnapshots {
    /// Draw clouds at once instead of in the background.
    fileprivate(set) static var running = false

    /// At the widget's real size on a 14-inch screen: a smaller picture hides blobs.
    static func write(to path: String) {
        running = true
        let skies: [Sky] = [.clear, .partly, .cloudy, .fog, .drizzle, .rain, .snow, .storm]
        let size = CGSize(width: 563, height: 447), gap: CGFloat = 8
        let sheet = CGSize(width: (size.width + gap) * 4 + gap, height: (size.height + gap) * 4 + gap)
        guard let ctx = CGContext(data: nil, width: Int(sheet.width), height: Int(sheet.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(gray: 0.12, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: sheet))
        // Two skies a row, each by day and by night.
        for (i, sky) in skies.enumerated() {
            for (j, isDay) in [true, false].enumerated() {
                let view = SkyView(frame: CGRect(origin: .zero, size: size))
                view.configure(.init(sky: sky, isDay: isDay, sunX: 0.78, corner: 0, fade: false, opacity: 1))
                ctx.saveGState()
                ctx.translateBy(x: gap + CGFloat(i % 2 * 2 + j) * (size.width + gap), y: sheet.height - CGFloat(i / 2 + 1) * (size.height + gap))
                ctx.clip(to: view.bounds)
                view.scene.render(in: ctx)
                ctx.restoreGState()
            }
        }
        guard let image = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
