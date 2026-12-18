// What the newer widgets share: showing a feed, headings, charts that draw themselves in,
// pictures from the web, places, and the dotted world map.
import AppKit
import CoreImage
import SwiftUI

/// A feed's content, or why there's none yet.
struct Fed<F: Feed, Content: View>: View {
    @ObservedObject var feed: F
    @ViewBuilder let content: (F) -> Content
    @Environment(\.unit) private var u

    var body: some View {
        if feed.loaded, feed.problem?.account == nil {
            content(feed)
        } else if let p = feed.problem {
            TileNote(text: p.text, button: p.button ?? (p.account.map { "Connect \($0.title)" })) {
                if let a = p.app { Apps.open(a) } else if let l = p.link { Apps.open(url: l) } else { SettingsWindowController.shared.show(tab: .accounts, service: p.account) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            Waiting().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Three dots that breathe while something is on its way.
struct Waiting: View {
    @Environment(\.unit) private var u
    var body: some View {
        HStack(spacing: 7 * u) {
            ForEach(0..<3, id: \.self) { i in
                Looping(loop: "blink", speed: 0.8 + Double(i) * 0.25) { Circle().fill(.white.opacity(0.5)) }.frame(width: 7 * u, height: 7 * u)
            }
        }
        .accessibilityLabel("Loading")
    }
}

/// A widget's heading: its name, with something small on the right.
struct Heading: View {
    let text: String
    var side = ""
    var help = ""
    var open: (() -> Void)?
    @Environment(\.unit) private var u
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8 * u) {
            TileTitle(text: text, help: help, open: open).lineLimit(1)
            Spacer(minLength: 4 * u)
            if !side.isEmpty { Text(side).font(.system(size: 13 * u)).monospacedDigit().foregroundStyle(.quiet).lineLimit(1) }
        }
    }
}

extension View {
    /// The usual card: white on smoked glass.
    func card(_ padding: CGFloat = 20) -> some View { modifier(Card(padding: padding)) }
}

private struct Card: ViewModifier {
    let padding: CGFloat
    @Environment(\.unit) private var u
    func body(content: Content) -> some View { content.padding(padding * u).foregroundStyle(.white).glass() }
}

/// Runs from 0 to 1 when it appears, for charts that draw themselves.
struct DrawnIn<Content: View>: View {
    var delay = 0.15
    var time = 0.9
    @ViewBuilder let content: (CGFloat) -> Content
    @State private var t: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        content(calm ? 1 : t).onAppear { withAnimation(.smooth(duration: time).delay(delay)) { t = 1 } }
    }
}

/// A line with a soft fill under it, drawn from left to right.
struct Spark: View {
    let values: [Double]
    let color: Color
    var low: Double?, high: Double?
    var width: CGFloat = 2.5
    var fill = true
    /// Marks the last value with a dot that breathes.
    var dot = false
    @Environment(\.unit) private var u

    var body: some View {
        let lo = low ?? values.min() ?? 0, top = high ?? values.max() ?? 1, hi = top > lo ? top : lo + 1
        DrawnIn { t in
            ZStack {
                if fill {
                    Line(values: values, low: lo, high: hi, closed: true)
                        .fill(LinearGradient(colors: [color.opacity(0.45), color.opacity(0)], startPoint: .top, endPoint: .bottom)).opacity(t)
                }
                Line(values: values, low: lo, high: hi).trim(from: 0, to: t).stroke(color, style: StrokeStyle(lineWidth: width * u, lineCap: .round, lineJoin: .round))
                if dot, let last = values.last {
                    GeometryReader { g in
                        PulseRing(color: NSColor(color)).frame(width: 26 * u, height: 26 * u)
                            .overlay(Circle().fill(color).frame(width: 7 * u, height: 7 * u))
                            .position(x: g.size.width, y: g.size.height * (1 - min(1, max(0, (last - lo) / (hi - lo)))))
                            .opacity(t > 0.95 ? 1 : 0)
                    }
                }
            }
        }
    }
}

/// A ring that fills up when it appears.
struct Ring<Inside: View>: View {
    let part: Double
    let color: Color
    var width: CGFloat = 9
    @ViewBuilder let inside: Inside
    @Environment(\.unit) private var u
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let p = min(1, max(0, part.isFinite ? part : 0)), s = StrokeStyle(lineWidth: width * u, lineCap: .round)
        ZStack {
            Circle().stroke(color.opacity(0.2), style: s)
            DrawnIn { t in
                Circle().trim(from: 0, to: max(0.0001, p * t))
                    .stroke(AngularGradient(colors: [color.mix(0.25), color], center: .center, startAngle: .zero, endAngle: .degrees(360 * max(0.05, p))), style: s)
                    .rotationEffect(.degrees(-90)).opacity(p > 0.002 ? 1 : 0)
            }
            .animation(calm ? nil : .easeOut(duration: 0.5), value: p)
            inside
        }
        .padding(width * u / 2)
    }
}

/// A bar that fills up when it appears.
struct Meter: View {
    let part: Double
    let color: Color
    var height: CGFloat = 6
    @Environment(\.unit) private var u
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        let p = min(1, max(0, part.isFinite ? part : 0))
        GeometryReader { g in
            Capsule().fill(.white.opacity(0.14))
            DrawnIn { t in Capsule().fill(color).frame(width: max(g.size.height, g.size.width * p * t)) }.opacity(p > 0 ? 1 : 0)
        }
        .animation(calm ? nil : .easeOut(duration: 0.4), value: p)
        .frame(height: height * u)
    }
}

/// Circles that grow and fade, forever, around a point.
struct PulseRing: NSViewRepresentable {
    let color: NSColor
    var time = 2.4
    func makeNSView(context: Context) -> PulseRingView { PulseRingView() }
    func updateNSView(_ v: PulseRingView, context: Context) { v.set(color, time, still: context.environment.accessibilityReduceMotion) }
}

final class PulseRingView: NSView {
    private let ring = CALayer()
    private var now = "", wanted = (color: NSColor.white, time: 2.4, still: false)
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.addSublayer(ring) }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); build() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); now = ""; build() }
    func set(_ c: NSColor, _ t: Double, still: Bool) { wanted = (c, t, still); build() }

    private func build() {
        let key = "\(wanted)\(bounds.size)"
        guard bounds.width > 0, key != now else { return }
        now = key
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        ring.bounds = bounds
        ring.position = CGPoint(x: bounds.midX, y: bounds.midY)
        ring.cornerRadius = bounds.width / 2
        ring.backgroundColor = wanted.color.withAlphaComponent(0.5).cgColor
        ring.removeAllAnimations()
        ring.opacity = wanted.still ? 0.3 : 0
        guard !wanted.still, window != nil else { return }
        let s = CABasicAnimation(keyPath: "transform.scale"), o = CABasicAnimation(keyPath: "opacity"), g = CAAnimationGroup()
        s.fromValue = 0.2; s.toValue = 1
        o.fromValue = 0.9; o.toValue = 0
        g.animations = [s, o]
        g.duration = wanted.time
        g.repeatCount = .infinity
        g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        g.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)
        ring.add(g, forKey: "ripple")
    }
}

// MARK: - Pictures

@MainActor
enum Pictures {
    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 120; c.totalCostLimit = 48_000_000; return c }()
    /// Your own servers at home, which seldom have a certificate.
    static var home: Set<String> = []
    static func have(_ url: String) -> NSImage? { cache.object(forKey: url as NSString) }
    static func get(_ url: String, most: Int = 1600) async -> NSImage? {
        if let i = have(url) { return i }
        guard url.hasPrefix("https://") || home.contains(where: { url.hasPrefix($0) }), let i = await Web.image(url, most: most) else { return nil }
        cache.setObject(i, forKey: url as NSString, cost: Int(i.size.width * i.size.height) * 4)
        return i
    }
}

/// A picture from the web that fades in.
struct WebPicture<Empty: View>: View {
    let url: String?
    var fill = true
    /// For drawings in black on white: white ink without the paper.
    var ink = false
    /// As many pixels as it needs.
    var most = 1600
    @ViewBuilder let empty: Empty
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let i = image ?? (ink ? nil : url.flatMap { Pictures.have($0) }) { Image(nsImage: i).resizable().aspectRatio(contentMode: fill ? .fill : .fit).transition(.opacity) } else { empty }
        }
        .task(id: url) {
            guard let url, !url.isEmpty else { image = nil; return }
            var i = await Pictures.get(url, most: most)
            if ink { i = i.flatMap(Self.whiteInk) }
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.4)) { image = i } }
        }
    }
}

private extension WebPicture {
    static func whiteInk(_ image: NSImage) -> NSImage? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        // Dark becomes opaque white, and white paper becomes nothing.
        let out = CIImage(cgImage: cg).applyingFilter("CIColorInvert").applyingFilter("CIMaskToAlpha")
        guard let made = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return NSImage(cgImage: made, size: image.size)
    }
}

// MARK: - Places

/// The city a widget is about: its own, the one in Settings, or your time zone's.
@MainActor
enum Here {
    private static var guess: (zone: String, city: City)?

    static func find(_ option: String) async throws -> City {
        if let c = City(option) { return c }
        let c = ConfigStore.shared.config
        if !c.weatherCity.isEmpty, let lat = c.weatherLat, let lon = c.weatherLon { return City(label: c.weatherCity, lat: lat, lon: lon) }
        let name = c.weatherCity.isEmpty ? TimeZone.current.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "" : c.weatherCity
        if let guess, guess.zone == name { return guess.city }
        let r = try await Web.json("https://geocoding-api.open-meteo.com/v1/search", ["name": name, "count": "1"])["results"][0]
        guard let lat = r["latitude"].number, let lon = r["longitude"].number else { throw Problem(text: "Choose a city in this widget's options.") }
        let city = City(label: r["name"].string ?? name, lat: lat, lon: lon)
        guess = (name, city)
        return city
    }
}

/// Only finds the place, for widgets that work out the rest themselves.
final class PlaceFeed: Feed {
    @Published var city = City(label: "Lisbon", lat: 38.72, lon: -9.14)
    override var every: Double { 3600 }
    /// The time zone there, for a sunrise in the city's own time.
    @Published var zone = TimeZone.current
    override func load() async throws {
        let c = try await Here.find(key)
        let z = key.isEmpty ? nil : try await Web.json("https://api.open-meteo.com/v1/forecast", ["latitude": "\(c.lat)", "longitude": "\(c.lon)", "timezone": "auto", "forecast_days": "1", "daily": "sunrise"])["timezone"].string
        zone = z.flatMap(TimeZone.init(identifier:)) ?? .current
        city = c
    }
    override func fill() { zone = TimeZone(identifier: "Europe/Lisbon") ?? .current }
}

/// The world as dots, from Natural Earth's public-domain map. 80° north to 58° south.
struct WorldMap: View {
    var color = Color.white.opacity(0.22)

    private static let across = 120, down = 46
    private static let land: [Bool] = {
        let d = Data(base64Encoded: "AAACde//+ADAAAAGAAAAAAAGr4D/+AAAAYA/wDAAAAA3u4A/+AAABhH//jAAA/333bw/8AA+ALf////24////x4/AAD+3///////A////QwcAAH/////////B///+DgEAAPf//////84AYH/+D4AACHf/////+DAAAD///+AAFBf/////8DAAAB//7/AABf///////CAAAAf//zAAD////////AAAAAf//8AAA998////8AAAAAf//AAAHi4M////xAAAAAf/+AAAHBX8///8gAAAAAf/+AAAA8Q////8mAAAAAH/8AAAH8A////8YAAAAAH/4AAAH/f////8AAAAAAD8IAAAP/+8///8AAAAAAA4AAAAf//+j//+AAAAAAAcAAAA///fx+fgAAAAAAAdhgAAf//vg8egAAAAAAABwAAA///uAYHCAAAAAAAAQAAA///wAYDBAAAAAAAAN8AAf//+AQAEAAAAAAAAD+AAP//8AAEBAAAAAAAAD/gAAH/8AAIIAAAAAAAAH/gAAH/wAAE6AAAAAAAAH/8AAH/wAACaOAAAAAAAH//AAD/gAAAAD4AAAAAAD//AAD/gAAAEBAAAAAAAD//AAB/gAAAABAAAAAAAB/+AAD/yAAAA5AAAAAAAA/+AAD/kAAAB/gBAAAAAAf+AAD/EAAAH/wAAAAAAAf4AAB/EAAAP/wAAAAAAA/wAAB+AAAAP/4AAAAAAA/gAAA8AAAAP/4AAAAAAA/gAAA8AAAAHH4AAAAAAA+AAAAAAAAAADwAAAAAAA8AAAAAAAAAAAgCAAAAABwAAAAAAAAAAAgGAAAAABwAAAAAAAAAAAAIAAAAABwAAAAAAAAAAAAAAAAAABgAAAAAAAAAAAAAAAAAABgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA") ?? Data()
        return d.flatMap { b in (0..<8).map { b & (0x80 >> $0) != 0 } }
    }()

    static func point(lat: Double, lon: Double, in s: CGSize) -> CGPoint {
        CGPoint(x: (lon + 180) / 360 * s.width, y: (80 - lat) / 138 * s.height)
    }

    var body: some View {
        Canvas { g, size in
            let w = size.width / CGFloat(Self.across), h = size.height / CGFloat(Self.down), d = min(w, h) * 0.62
            var p = Path()
            for i in 0..<min(Self.land.count, Self.across * Self.down) where Self.land[i] {
                p.addEllipse(in: CGRect(x: (CGFloat(i % Self.across) + 0.5) * w - d / 2, y: (CGFloat(i / Self.across) + 0.5) * h - d / 2, width: d, height: d))
            }
            g.fill(p, with: .color(color))
        }
        .accessibilityHidden(true)
    }
}

extension Double {
    /// 1234567 → "1.2M"
    var short: String {
        let a = abs(self)
        return a >= 1e9 ? String(format: "%.1fB", self / 1e9) : a >= 1e6 ? String(format: "%.1fM", self / 1e6) : a >= 1e4 ? String(format: "%.1fK", self / 1e3) : formatted(.number.precision(.fractionLength(0)))
    }
    var signedPercent: String { abs(self) < 0.05 ? "0.0%" : String(format: "%+.1f%%", self) }
}

enum Palette {
    static let red = Color(red: 1, green: 0.42, blue: 0.37), orange = Color(red: 1, green: 0.62, blue: 0.27), yellow = Color(red: 1, green: 0.82, blue: 0.29)
    static let green = Color(red: 0.37, green: 0.83, blue: 0.54), teal = Color(red: 0.31, green: 0.76, blue: 0.85), blue = Color(red: 0.42, green: 0.62, blue: 1)
    static let violet = Color(red: 0.66, green: 0.55, blue: 1), pink = Color(red: 0.95, green: 0.55, blue: 0.77)
    static let all = [blue, orange, green, pink, yellow, violet, teal, red]
}

/// A made-up curve, for samples.
func wave(_ n: Int, _ middle: Double, _ swing: Double, _ pace: Double, rise: Double = 0) -> [Double] {
    (0..<n).map { (i: Int) -> Double in
        let x = Double(i), slow = sin(x / pace), quick = sin(x / pace * 2.7 + 1)
        return middle + rise * x / Double(max(1, n)) + swing * (slow + 0.35 * quick)
    }
}
