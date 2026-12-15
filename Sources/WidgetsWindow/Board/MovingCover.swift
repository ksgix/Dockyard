// The Music widget's cover, filling the widget. When the bass hits, it comes a little towards
// you and light in its own colours swells behind it, past the widget's edges.
// Each hit is one short Core Animation, so macOS does the moving: it stays smooth while
// Widgets Window is busy, and costs next to nothing between hits.
import AppKit
import QuartzCore
import SwiftUI

struct MovingCover: NSViewRepresentable {
    let art: NSImage?
    let playing: Bool

    func makeNSView(context: Context) -> CoverView { CoverView() }
    func updateNSView(_ v: CoverView, context: Context) {
        let hover = context.environment.hover
        v.update(art: art, playing: playing, pointer: hover.moves ? hover.spot : nil)
    }
    static func dismantleNSView(_ v: CoverView, coordinator: ()) { v.stop() }
}

/// One hit of the bass, as the cover shows it: it comes a little towards you and settles back,
/// while the light behind it swells and fades. One soft wave, without shaking or bouncing.
enum CoverHit {
    static let length = 1.1
    /// How much the cover grows on the hardest hit, and how bright the light gets.
    static let grow = 0.032, glow = 0.7
    private static let steps = 66

    /// 0 to 1 to 0. It starts and ends without a jolt, and the light fades slower than the cover
    /// settles.
    static func wave(_ t: Double, fall: Double) -> Double {
        func raw(_ t: Double) -> Double { pow(1 - exp(-t / 0.032), 2) * exp(-t / fall) }
        // The top is where the rise and the fall cancel out.
        return raw(t) / raw(0.032 * log(1 + 2 * fall / 0.032))
    }

    static func frames(fall: Double) -> [Double] {
        (0...steps).map { i in
            let t = length * Double(i) / Double(steps)
            // The last bit is taken down to exactly nothing.
            return wave(t, fall: fall) * min(1, (length - t) / 0.25)
        }
    }
    static let push = frames(fall: 0.17), light = frames(fall: 0.26)
}

/// The light behind a cover: its own colours, brightened and very soft, reaching past its edges.
enum CoverLight {
    /// How far it reaches, as a share of the widget's width.
    static let reach = 0.24
    private static let wide = 100, high = 74, margin = 24

    static func picture(_ cover: CGImage) -> CGImage? {
        let w = wide + margin * 2, h = high + margin * 2, count = w * h * 4
        var px = [UInt8](repeating: 0, count: count)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue
        let drawn = px.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info) else { return false }
            c.interpolationQuality = .high
            // The part of the cover that shows, and a little wider so the edge itself is bright.
            c.clip(to: CGRect(x: margin - 5, y: margin - 5, width: wide + 10, height: high + 10))
            c.draw(cover, in: CGRect(x: margin - 5, y: margin - 5 - (wide - high) / 2, width: wide + 10, height: wide + 10))
            return true
        }
        guard drawn else { return nil }
        // Bright spots count for more, and dark areas borrow the whole cover's colour: black
        // gives no light.
        var now = px.map { Float($0) / 255 }, all = SIMD4<Float>.zero
        for i in stride(from: 0, to: count, by: 4) where px[i + 3] > 0 {
            let c = SIMD3(now[i], now[i + 1], now[i + 2]), m = c.max()
            all += SIMD4(c, 1) * (m * m + 0.0001)
        }
        let whole = SIMD3(all.x, all.y, all.z) / max(all.w, 0.0001)
        for i in stride(from: 0, to: count, by: 4) where px[i + 3] > 0 {
            let c = SIMD3(now[i], now[i + 1], now[i + 2]), k = min(1, c.max() / 0.35)
            let lit = whole + (c - whole) * k * k
            (now[i], now[i + 1], now[i + 2]) = (lit.x, lit.y, lit.z)
        }
        // Three box blurs in a row look like one good blur.
        var next = now
        let r = 6
        for _ in 0..<3 {
            for (step, length, line, lines) in [(4, w, w * 4, h), (w * 4, h, 4, w)] {
                for l in 0..<lines {
                    for c in 0..<4 {
                        func at(_ i: Int) -> Float { i < 0 || i >= length ? 0 : now[l * line + i * step + c] }
                        var sum = (-r...r).reduce(Float(0)) { $0 + at($1) }
                        for i in 0..<length {
                            next[l * line + i * step + c] = sum / Float(r * 2 + 1)
                            sum += at(i + r + 1) - at(i - r)
                        }
                    }
                }
                swap(&now, &next)
            }
        }
        for i in stride(from: 0, to: count, by: 4) {
            let a = min(1, now[i + 3])
            guard a > 0.002 else { px[i] = 0; px[i + 1] = 0; px[i + 2] = 0; px[i + 3] = 0; continue }
            var c = (0..<3).map { now[i + $0] / a }
            let grey = c[0] * 0.3 + c[1] * 0.6 + c[2] * 0.1
            c = c.map { max(0, grey + ($0 - grey) * 1.3) }
            // As bright as light, whatever the cover. One that's black all over gives grey.
            if (c.max() ?? 0) < 0.06 { c = [0.5, 0.5, 0.5] }
            let top = max(0.5, c.max() ?? 1)
            for k in 0..<3 { px[i + k] = UInt8(min(1, c[k] / top) * a * 255) }
            px[i + 3] = UInt8(a * 255)
        }
        return px.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info)?.makeImage()
        }
    }
}

final class CoverView: NSView {
    /// `light` is behind everything. `sleeve` is the widget's shape and takes the hits; `depth`
    /// inside it leans against the pointer.
    private let light = CALayer(), sleeve = CALayer(), depth = CALayer(), art = CALayer(), shade = CAGradientLayer()
    private var wanted: NSImage?
    private var listens = false
    private var pointer: CGPoint?
    /// The last cover stays ready, so it's there at once when the window opens again.
    private static var kept: (source: NSImage, picture: CGImage, light: CGImage?)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        light.opacity = 0
        sleeve.masksToBounds = true
        sleeve.cornerCurve = .continuous
        // Dark enough at the bottom to read the title on.
        shade.colors = [NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.82).cgColor]
        (shade.startPoint, shade.endPoint) = (CGPoint(x: 0.5, y: 0.75), CGPoint(x: 0.5, y: 0))
        shade.opacity = 0   // until there's a cover under it
        art.contentsGravity = .resizeAspectFill
        art.masksToBounds = true
        art.minificationFilter = .trilinear
        depth.addSublayer(art)
        for l in [depth, shade] { sleeve.addSublayer(l) }
        for l in [light, sleeve] { layer?.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(art image: NSImage?, playing: Bool, pointer: CGPoint?) {
        // No cover yet for the next track: the old one stays until it's here.
        if let image, image !== wanted { wanted = image; load(image) }
        if pointer != self.pointer { self.pointer = pointer; lean() }
        listens = playing
        listen()
    }

    func stop() { SpotifyEar.shared.stop() }

    // MARK: The picture

    private func load(_ image: NSImage) {
        if let kept = Self.kept, kept.source === image { show(kept.picture, kept.light); return }
        Task.detached(priority: .userInitiated) {
            guard let picture = Self.ready(image) else { return }
            let light = CoverLight.picture(picture)
            await MainActor.run { [weak self] in
                guard let self, image === self.wanted else { return }   // skipped past it already
                Self.kept = (image, picture, light)
                self.show(picture, light)
            }
        }
    }

    /// Unpacked here rather than while the window is drawn.
    private nonisolated static func ready(_ image: NSImage) -> CGImage? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let c = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return c.makeImage()
    }

    private func show(_ picture: CGImage, _ glow: CGImage?) {
        if art.contents != nil {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.4
            for l in [art, light] { l.add(fade, forKey: "fade") }
        }
        still { art.contents = picture; light.contents = glow; shade.opacity = 1 }
    }

    override func layout() {
        super.layout()
        let side = max(bounds.width, bounds.height)
        still {
            for l in [sleeve, depth, shade] {
                l.bounds = CGRect(origin: .zero, size: bounds.size)
                l.position = CGPoint(x: bounds.midX, y: bounds.midY)
            }
            sleeve.cornerRadius = bounds.width * 14 / 406
            light.frame = bounds.insetBy(dx: -bounds.width * CoverLight.reach, dy: -bounds.width * CoverLight.reach)
            // Covers are square and the widget isn't, so there's more above and below.
            art.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            art.position = CGPoint(x: bounds.width / 2, y: bounds.height / 2)
        }
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    // MARK: Moving

    /// The cover sits deeper than the controls, so it shifts against the pointer.
    private func lean() {
        let from = depth.presentation()?.transform ?? depth.transform, u = bounds.width / 406
        var to = CATransform3DIdentity
        if let p = pointer { to = CATransform3DScale(CATransform3DMakeTranslation(-14 * u * p.x, 10 * u * p.y, 0), 1.1, 1.1, 1) }
        still { depth.transform = to }
        let a = CASpringAnimation(perceptualDuration: pointer == nil ? 0.5 : 0.3, bounce: 0.1)
        a.keyPath = "transform"
        a.fromValue = from
        a.toValue = to
        a.duration = a.settlingDuration
        depth.add(a, forKey: "lean")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() } else { needsLayout = true; listen() }
    }

    private func listen() {
        guard listens, window != nil else { stop(); return }
        SpotifyEar.shared.listen { [weak self] strength, time in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.hit(strength, at: time) } }
        }
    }

    /// `time` is when it comes out of the speaker.
    func hit(_ strength: Double, at time: Double) {
        guard listens, window != nil, art.contents != nil else { return }
        let start = sleeve.convertTime(max(time, CACurrentMediaTime()), from: nil)
        func add(_ layer: CALayer, _ path: String, _ values: [Any]) {
            let a = CAKeyframeAnimation(keyPath: path)
            a.values = values
            a.duration = CoverHit.length
            // A hit adds to the one before it, so a fast beat flows instead of jumping.
            a.isAdditive = true
            a.beginTime = start
            layer.add(a, forKey: nil)
        }
        add(sleeve, "transform", CoverHit.push.map { NSValue(caTransform3D: CATransform3DMakeScale(1 + CoverHit.grow * strength * $0, 1 + CoverHit.grow * strength * $0, 1)) })
        add(light, "transform", CoverHit.push.map { NSValue(caTransform3D: CATransform3DMakeScale(1 + CoverHit.grow * 2 * strength * $0, 1 + CoverHit.grow * 2 * strength * $0, 1)) })
        add(light, "opacity", CoverHit.light.map { $0 * CoverHit.glow * strength })
    }
}
