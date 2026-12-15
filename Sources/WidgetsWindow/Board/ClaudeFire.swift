// What moves in the Claude widget: a spark beside its name, and bars that burn down like
// fuses. All of it is Core Animation, so macOS does the moving and Widgets Window stays idle.
import AppKit
import QuartzCore
import SwiftUI

enum ClaudeColor {
    static let clay = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)
    static let flame = NSColor(srgbRed: 1, green: 0.72, blue: 0.5, alpha: 1)
    static let warning = NSColor(srgbRed: 1, green: 0.36, blue: 0.33, alpha: 1)
    static let hot = NSColor(srgbRed: 1, green: 0.68, blue: 0.55, alpha: 1)
}

private func still(_ change: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    change()
    CATransaction.commit()
}

// MARK: - The spark

/// Rays that breathe, each at its own pace. They spin while Claude Code is being asked.
struct ClaudeSpark: NSViewRepresentable {
    let asking: Bool

    func makeNSView(context: Context) -> SparkView { SparkView() }
    func updateNSView(_ v: SparkView, context: Context) {
        v.update(asking: asking, over: context.environment.hover.over, calm: context.environment.accessibilityReduceMotion)
    }
}

final class SparkView: NSView {
    /// `drift` turns slowly all the time, `spin` inside it only while asking.
    private let drift = CALayer(), spin = CALayer()
    private var rays: [CALayer] = []
    private var asking = false, over = false, calm: Bool?
    private static let lengths: [CGFloat] = [1, 0.8, 0.94, 0.76, 1, 0.84, 0.92, 0.78, 0.98, 0.82, 0.9]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for _ in Self.lengths {
            let ray = CALayer()
            ray.backgroundColor = ClaudeColor.clay.cgColor
            ray.anchorPoint = CGPoint(x: 0.5, y: 0)
            spin.addSublayer(ray)
            rays.append(ray)
        }
        drift.addSublayer(spin)
        layer?.addSublayer(drift)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let size = min(bounds.width, bounds.height)
        still {
            for l in [drift, spin] { l.bounds = CGRect(x: 0, y: 0, width: size, height: size) }
            drift.position = CGPoint(x: bounds.midX, y: bounds.midY)
            spin.position = CGPoint(x: size / 2, y: size / 2)
            for (i, ray) in rays.enumerated() {
                let width = size * 0.1
                ray.bounds = CGRect(x: 0, y: 0, width: width, height: size / 2 * Self.lengths[i])
                ray.cornerRadius = width / 2
                ray.position = CGPoint(x: size / 2, y: size / 2)
                ray.setValue(-2 * Double.pi * Double(i) / Double(rays.count), forKeyPath: "transform.rotation.z")
            }
        }
    }

    func update(asking: Bool, over: Bool, calm: Bool) {
        if calm != self.calm { self.calm = calm; breathe(!calm) }
        guard !calm else { return }
        if asking != self.asking { self.asking = asking; asking ? start() : settle() }
        if over != self.over { self.over = over; open(over) }
    }

    private func breathe(_ on: Bool) {
        drift.removeAllAnimations()
        for ray in rays { ray.removeAllAnimations() }
        guard on else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.byValue = -2 * Double.pi
        turn.duration = 48
        turn.repeatCount = .infinity
        drift.add(turn, forKey: "drift")
        for (i, ray) in rays.enumerated() {
            let a = CABasicAnimation(keyPath: "transform.scale.y")
            (a.fromValue, a.toValue) = (1.0, 0.68)
            a.duration = 1.3 + Double(i * 5 % 7) * 0.16
            a.timeOffset = Double(i * 3 % 11) * 0.3
            a.autoreverses = true
            a.repeatCount = .infinity
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            ray.add(a, forKey: "breathe")
        }
    }

    private static let lap = 1.5

    private func start() {
        // Half a lap to get up to speed, then round and round.
        let now = spin.convertTime(CACurrentMediaTime(), from: nil)
        let up = CABasicAnimation(keyPath: "transform.rotation.z")
        (up.fromValue, up.toValue, up.duration) = (0, -Double.pi, Self.lap)
        up.timingFunction = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.75, 0.5)
        up.beginTime = now
        let round = CABasicAnimation(keyPath: "transform.rotation.z")
        (round.fromValue, round.toValue, round.duration) = (-Double.pi, -3 * Double.pi, Self.lap)
        round.repeatCount = .infinity
        round.beginTime = now + Self.lap
        spin.removeAnimation(forKey: "settle")
        spin.add(up, forKey: "up")
        spin.add(round, forKey: "round")
    }

    /// On to the next full turn, slowing down, so it never jumps or turns back.
    private func settle() {
        let full = 2 * Double.pi
        var at = (spin.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double ?? 0).truncatingRemainder(dividingBy: full)
        if at > 0 { at -= full }
        spin.removeAllAnimations()
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        (a.fromValue, a.toValue) = (at, at < -full * 0.6 ? -2 * full : -full)
        a.duration = 1.1
        a.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.6, 0.3, 1)
        spin.add(a, forKey: "settle")
    }

    /// The rays reach out a little while the pointer is over the widget.
    private func open(_ on: Bool) {
        let to = on ? 1.22 : 1.0
        let a = CASpringAnimation(perceptualDuration: 0.45, bounce: 0.35)
        a.keyPath = "transform.scale"
        a.fromValue = layer?.sublayers?.first?.presentation()?.value(forKeyPath: "transform.scale.x") ?? 1
        a.toValue = to
        a.duration = a.settlingDuration
        still { drift.setValue(to, forKeyPath: "transform.scale") }
        drift.add(a, forKey: "open")
    }
}

// MARK: - The fuse

/// The used part of a limit. Its tip glows and throws off embers: more of them the closer it
/// gets to the end, and while the pointer is over it.
struct FuseBar: NSViewRepresentable {
    /// 0 to 1.
    let used: Double
    let tight: Bool
    let hot: Bool
    let asking: Bool

    func makeNSView(context: Context) -> FuseView { FuseView() }
    func updateNSView(_ v: FuseView, context: Context) {
        v.update(used: used, tight: tight, hot: hot, asking: asking, calm: context.environment.accessibilityReduceMotion)
    }
}

final class FuseView: NSView {
    private struct Look: Equatable { var used = 0.0, tight = false, hot = false, asking = false, calm = false }
    private let track = CALayer(), burnt = CALayer(), colour = CAGradientLayer(), sheen = CAGradientLayer()
    private let tip = CAGradientLayer(), embers = CAEmitterLayer()
    private var look: Look?
    /// The width the bar was last drawn for.
    private var drawn: CGFloat = 0
    private var lit = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        track.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
        burnt.masksToBounds = true
        burnt.anchorPoint = CGPoint(x: 0, y: 0.5)
        (colour.startPoint, colour.endPoint) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
        (sheen.startPoint, sheen.endPoint) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
        sheen.colors = [0, 0.6, 0].map { NSColor.white.withAlphaComponent($0).cgColor }
        sheen.opacity = 0
        tip.type = .radial
        (tip.startPoint, tip.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
        tip.opacity = 0
        embers.emitterShape = .point
        embers.renderMode = .additive
        embers.birthRate = 0
        burnt.addSublayer(colour)
        burnt.addSublayer(sheen)
        for l in [track, burnt, tip, embers] { layer?.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(used: Double, tight: Bool, hot: Bool, asking: Bool, calm: Bool) {
        let new = Look(used: used, tight: tight, hot: hot, asking: asking, calm: calm), old = look
        guard new != old else { return }
        look = new
        if drawn > 0 { draw(from: old) }
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.width != drawn else { return }
        let first = drawn == 0
        drawn = bounds.width
        // The first time, it burns from the start to where it is.
        draw(from: first ? nil : look, arriving: first)
    }

    private var unit: CGFloat { bounds.height / 5 }

    private func draw(from old: Look?, arriving: Bool = false) {
        guard let look else { return }
        let u = unit, w = bounds.width, mid = bounds.midY
        let thick = bounds.height * (look.hot && !look.calm ? 1.7 : 1)
        let end = look.used > 0 ? max(bounds.height, w * look.used) : 0
        let wasEnd = arriving ? 0 : burnt.presentation()?.bounds.width ?? burnt.bounds.width
        let wasThick = arriving ? thick : track.presentation()?.bounds.height ?? thick
        still {
            track.bounds = CGRect(x: 0, y: 0, width: w, height: thick)
            track.position = CGPoint(x: w / 2, y: mid)
            track.cornerRadius = thick / 2
            burnt.bounds = CGRect(x: 0, y: 0, width: end, height: thick)
            burnt.position = CGPoint(x: 0, y: mid)
            burnt.cornerRadius = thick / 2
            // As long as the bar is now, so its brightest end is always at the tip.
            colour.frame = CGRect(x: 0, y: 0, width: end, height: thick)
            colour.colors = look.tight ? [ClaudeColor.warning.cgColor, ClaudeColor.warning.cgColor, ClaudeColor.hot.cgColor]
                : [ClaudeColor.clay.cgColor, ClaudeColor.clay.cgColor, ClaudeColor.flame.cgColor]
            colour.locations = [0, NSNumber(value: end > 0 ? Double(max(0, 1 - 46 * u / end)) : 0), 1]
            sheen.bounds = CGRect(x: 0, y: 0, width: 46 * u, height: thick)
            sheen.position = CGPoint(x: -30 * u, y: thick / 2)
            let glow = look.tight ? ClaudeColor.warning : ClaudeColor.flame
            tip.colors = [0.95, 0.35, 0].map { glow.withAlphaComponent($0).cgColor }
            tip.locations = [0, 0.3, 0.7]
            tip.bounds = CGRect(x: 0, y: 0, width: 26 * u, height: 26 * u)
            tip.position = CGPoint(x: max(0, end - 2 * u), y: mid)
            embers.frame = bounds
            embers.emitterPosition = tip.position
            tip.opacity = end > 0 ? 0.75 : 0
            tip.transform = CATransform3DMakeScale(look.hot ? 1.35 : 1, look.hot ? 1.35 : 1, 1)
        }
        let delay = arriving ? 0.45 : 0
        // Its clock starts now, or it would begin with a crowd of old embers. Before anything is
        // timed by that clock.
        if !lit, look.used > 0 { still { embers.beginTime = CACurrentMediaTime() } }
        if !look.calm {
            func move(_ l: CALayer, _ path: String, _ from: CGFloat, _ to: CGFloat, slow: Bool) {
                guard abs(from - to) > 0.1 else { return }
                let a = CASpringAnimation(perceptualDuration: slow ? 0.9 : 0.3, bounce: slow ? 0.12 : 0.3)
                (a.keyPath, a.fromValue, a.toValue) = (path, from, to)
                a.duration = a.settlingDuration
                a.beginTime = l.convertTime(CACurrentMediaTime(), from: nil) + delay
                a.fillMode = .backwards
                l.add(a, forKey: path)
            }
            move(burnt, "bounds.size.width", wasEnd, end, slow: true)
            move(tip, "position.x", max(0, wasEnd - 2 * u), tip.position.x, slow: true)
            move(embers, "emitterPosition.x", max(0, wasEnd - 2 * u), tip.position.x, slow: true)
            for l in [track, burnt] { move(l, "bounds.size.height", wasThick, thick, slow: false) }
        }
        burn(look, changed: arriving || old?.asking != look.asking || old?.calm != look.calm)
    }

    private func burn(_ look: Look, changed: Bool) {
        let on = look.used > 0 && !look.calm
        if on != lit {
            lit = on
            tip.removeAnimation(forKey: "flicker")
            if on {
                embers.emitterCells = [ember(look)]
                let a = CAKeyframeAnimation(keyPath: "opacity")
                a.values = [0.75, 1, 0.6, 0.9, 0.55, 0.95, 0.75]
                a.duration = 3.1
                a.calculationMode = .cubic
                a.repeatCount = .infinity
                tip.add(a, forKey: "flicker")
            }
        } else if on {
            embers.setValue((look.tight ? ClaudeColor.hot : ClaudeColor.flame).cgColor, forKeyPath: "emitterCells.ember.color")
        }
        still { embers.birthRate = on ? Float((1 + 1.6 * look.used) * (look.hot ? 3 : 1)) : 0 }

        guard changed else { return }
        sheen.removeAllAnimations()
        guard on else { return }
        // A light runs along the bar: now and then, and again and again while asking.
        let run = CABasicAnimation(keyPath: "position.x")
        (run.fromValue, run.toValue, run.duration) = (-30 * unit, bounds.width * look.used + 30 * unit, 1.1)
        run.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        let show = CABasicAnimation(keyPath: "opacity")
        (show.fromValue, show.toValue, show.duration) = (1, 1, 1.1)
        let all = CAAnimationGroup()
        all.animations = [run, show]
        all.duration = look.asking ? 1.15 : 6.5
        all.repeatCount = .infinity
        all.beginTime = sheen.convertTime(CACurrentMediaTime(), from: nil) + (look.asking ? 0 : 2)
        sheen.add(all, forKey: "run")
    }

    private func ember(_ look: Look) -> CAEmitterCell {
        let u = unit, c = CAEmitterCell()
        c.name = "ember"
        c.contents = Self.dot
        c.color = (look.tight ? ClaudeColor.hot : ClaudeColor.flame).cgColor
        c.birthRate = 4
        (c.lifetime, c.lifetimeRange) = (1.5, 0.7)
        (c.velocity, c.velocityRange) = (17 * u, 10 * u)
        (c.emissionLongitude, c.emissionRange) = (.pi / 5, .pi / 2.4)
        c.yAcceleration = 9 * u
        (c.scale, c.scaleRange, c.scaleSpeed) = (0.11 * u, 0.05 * u, -0.045 * u)
        (c.alphaRange, c.alphaSpeed) = (0.3, -0.6)
        return c
    }

    private static let dot: CGImage? = {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let g = CGGradient(colorsSpace: space, colors: [1, 0.8, 0].map { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: $0) } as CFArray, locations: [0, 0.35, 1]) else { return nil }
        c.drawRadialGradient(g, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
        return c.makeImage()
    }()
}
