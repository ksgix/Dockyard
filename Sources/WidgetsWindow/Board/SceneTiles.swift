// The widgets that are pictures: sky, clock, cover, battery.
import SwiftUI

// MARK: - Weather

/// The sky outside, with the forecast along the horizon.
struct WeatherTile: View {
    @ObservedObject var w: Weather
    @Environment(\.unit) private var u
    @Environment(\.edge) private var edge

    var body: some View {
        ZStack(alignment: .topLeading) {
            SkyScene(sky: w.sky, isDay: w.isDay, sunX: 0.78)
            LinearGradient(stops: [.init(color: .black.opacity(0.16), location: 0), .init(color: .clear, location: 0.3),
                                   .init(color: .black.opacity(0.5), location: 1)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 0) {
                TileTitle(text: w.city.isEmpty ? "Weather" : w.city, help: "Open Weather") { Apps.open("com.apple.weather") }
                Spacer()
                if let temp = w.temp {
                    Text("\(Int(temp.rounded()))°").font(.numeral(150 * u))
                        .contentTransition(.numericText())
                        .frame(height: 118 * u, alignment: .bottom)
                    Text(summary).font(.system(size: 15 * u, weight: .medium)).padding(.top, 8 * u)
                } else {
                    Text(w.error ?? "Getting the weather").font(.system(size: 15 * u, weight: .medium))
                }
                HStack(spacing: 0) {
                    ForEach(w.days.dropFirst().prefix(5)) { day in
                        HStack(spacing: 7 * u) {
                            VStack(alignment: .leading, spacing: 2 * u) {
                                Text(day.date.formatted(.dateTime.weekday(.abbreviated))).font(.system(size: 12 * u, weight: .medium)).opacity(0.8)
                                Text("\(Int(day.high.rounded()))° ").font(.system(size: 15 * u, weight: .semibold))
                                    + Text("\(Int(day.low.rounded()))°").font(.system(size: 15 * u)).foregroundColor(.white.opacity(0.7))
                            }
                            .monospacedDigit()
                            Image(systemName: day.sky.symbol(isDay: true)).symbolRenderingMode(.multicolor).font(.system(size: 16 * u))
                                .help(day.sky.label)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 18 * u)
            }
            .padding(24 * u)
            .shadow(color: .black.opacity(0.3), radius: 3 * u, y: 1)
        }
        .foregroundStyle(.white)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 34 * edge, style: .continuous))
    }

    private var summary: String {
        guard let feels = w.feelsLike else { return w.sky.label }
        return "\(w.sky.label), feels like \(Int(feels.rounded()))°. Wind \(Int(w.wind.rounded())) km/h."
    }
}

// MARK: - Clock

/// Sixty marks around the time; they light up as the minute passes.
struct ClockTile: View {
    @Environment(\.unit) private var u

    var body: some View {
        // From a whole second, so it changes when the second does.
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down)), by: 1)) { ctx in
            let second = Calendar.current.component(.second, from: ctx.date)
            ZStack {
                Circle().fill(Color.black.opacity(0.42))
                ClockMarks(second: second)
                VStack(spacing: 0) {
                    Text(ctx.date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))
                        .font(.numeral(100 * u)).foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: ctx.date.formatted(.dateTime.hour().minute()))
                    Text(ctx.date.formatted(.dateTime.weekday(.wide))).font(.system(size: 15 * u, weight: .medium)).foregroundStyle(.quiet)
                }
                .offset(y: -2 * u)
            }
        }
    }
}

private struct ClockMarks: View {
    let second: Int
    @Environment(\.hover) private var hover
    @Environment(\.unit) private var u
    var body: some View { Dial(second: second, spot: hover.spot, reach: hover.moves ? 1 : 0, u: u) }

    /// The marks nearest the pointer stretch towards it.
    private struct Dial: View, Animatable {
        let second: Int
        var spot: CGPoint
        var reach: CGFloat
        let u: CGFloat
        var animatableData: AnimatablePair<CGPoint.AnimatableData, CGFloat> {
            get { .init(spot.animatableData, reach) }
            set { spot.animatableData = newValue.first; reach = newValue.second }
        }

        var body: some View {
            Canvas { g, size in
                let r = size.width / 2
                g.translateBy(x: r, y: r)
                let towards = atan2(spot.x, -spot.y) / .pi * 30            // in minutes
                let pull = max(0, reach) * min(1, hypot(spot.x, spot.y) * 1.4)   // none in the middle
                for i in 0..<60 {
                    let now = i == second, major = i % 5 == 0
                    var away = abs(CGFloat(i) - towards).truncatingRemainder(dividingBy: 60)
                    away = min(away, 60 - away)
                    let near = pull * exp(-away * away / 18)
                    let length = ((now ? 24 : major ? 17 : 11) + 20 * near) * u
                    let width = (now ? 4 : 2.5 + near) * u
                    let mark = Path(roundedRect: CGRect(x: -width / 2, y: -r + 13 * u, width: width, height: length), cornerRadius: width / 2)
                    var m = g
                    m.rotate(by: .degrees(Double(i) * 6))
                    m.fill(mark, with: .color(now ? Color(red: 1, green: 0.42, blue: 0.2) : .white.opacity(i < second ? 0.9 : 0.2 + 0.4 * near)))
                }
            }
        }
    }
}

// MARK: - Music

/// The cover fills the widget; the controls sit in its shade.
/// The cover sits deeper than the controls, so it shifts against the pointer.
private struct CoverDepth: ViewModifier {
    @Environment(\.hover) private var hover
    @Environment(\.unit) private var u
    func body(content: Content) -> some View {
        let on: CGFloat = hover.moves ? 1 : 0
        content
            .scaleEffect(1 + 0.1 * on)
            .offset(x: -14 * u * hover.spot.x * on, y: -10 * u * hover.spot.y * on)
    }
}

/// Shows the player you're using: the one that's playing, or that played last.
struct PlayerPick<Content: View>: View {
    let players: [NowPlaying]
    @ViewBuilder let content: (NowPlaying) -> Content
    var body: some View { Pick(a: players[0], b: players.last ?? players[0], content: content) }

    private struct Pick: View {
        @ObservedObject var a: NowPlaying
        @ObservedObject var b: NowPlaying
        let content: (NowPlaying) -> Content
        var body: some View {
            let n = a.playing != b.playing ? (a.playing ? a : b) : a.started != b.started ? (a.started > b.started ? a : b) : !a.running && b.running ? b : a
            if let p = n.problem {
                TileNote(text: p.text, button: p.account.map { "Connect \($0.title)" }) { SettingsWindowController.shared.show(tab: .accounts, service: p.account) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card()
            } else { content(n) }
        }
    }
}

struct MusicTile: View {
    @ObservedObject var np: NowPlaying
    @ObservedObject private var store = ConfigStore.shared
    /// No cover came for this track, so don't keep the last one.
    @State private var bare = true
    @Environment(\.unit) private var u
    @Environment(\.edge) private var edge
    @Environment(\.accessibilityReduceMotion) private var calm

    /// A picture of the window can't wait for the moving one to load.
    @Environment(\.sample) private var sample
    private var moving: Bool { store.config.movingCovers && !calm && !BoardSnapshot.isOn && !sample }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // The cover sizes itself to the widget, not the other way round.
            Color.clear.overlay {
                if let art = np.artwork {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
                } else {
                    SpotifyArt.gradient.overlay {
                        Image(systemName: "music.note").font(.system(size: 80 * u, weight: .bold)).foregroundStyle(.white.opacity(0.25))
                            .offset(y: -50 * u)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.4), value: np.artwork)
            .modifier(CoverDepth())
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.25), .init(color: .black.opacity(0.82), location: 1)], startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14 * edge, style: .continuous))   // tighter: a record sleeve
            // Covers all of that with the same picture and shade. It isn't clipped, as its light
            // reaches past the widget.
            if moving, np.artwork != nil || !bare { MovingCover(art: np.artwork, playing: np.playing && np.player == .spotify).transition(.opacity) }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom, spacing: 12 * u) {
                    VStack(alignment: .leading, spacing: 3 * u) {
                        Button { np.open() } label: {
                            Text(title).font(.system(size: 24 * u, weight: .bold)).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.plain).help("Open \(np.player.name)")
                        if !np.artist.isEmpty {
                            HStack(spacing: 7 * u) {
                                Text(np.artist).font(.system(size: 15 * u)).opacity(0.8).lineLimit(1)
                                EqualizerBars(playing: np.playing).frame(width: 13 * u, height: 12 * u)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    if np.controls { HStack(spacing: 4 * u) {
                        if np.running { control("backward.fill", 15, "Previous") { np.send("previous track") } }
                        control(np.playing ? "pause.fill" : "play.fill", 27, np.playing ? "Pause" : "Play") { np.playPause() }
                        if np.running { control("forward.fill", 15, "Next") { np.send("next track") } }
                    } }
                }
                if np.duration > 0, np.running {
                    GeometryReader { g in
                        Capsule().fill(.white.opacity(0.25)).overlay(alignment: .leading) {
                            Capsule().fill(.white).frame(width: g.size.width * np.progress)
                        }
                    }
                    .frame(height: 4 * u)
                    .padding(.top, 14 * u)
                    HStack {
                        Text(Self.time(np.position))
                        Spacer()
                        Text(Self.time(np.duration))
                    }
                    .font(.system(size: 12 * u, weight: .medium)).monospacedDigit().opacity(0.75)
                    .padding(.top, 6 * u)
                }
            }
            .padding(20 * u)
        }
        .foregroundStyle(.white)
        .task(id: np.artwork == nil) {
            // The next cover is usually here within a second.
            if np.artwork == nil { try? await Task.sleep(for: .seconds(np.title.isEmpty ? 0 : 3)) }
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.4)) { bare = np.artwork == nil } }
        }
    }

    private var title: String {
        if !np.title.isEmpty { return np.title }
        return np.error ?? (np.running ? "Nothing playing" : np.controls ? "Play something on \(np.player.name)" : "Nothing heard yet")
    }

    private func control(_ symbol: String, _ size: CGFloat, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * u)).frame(width: (size + 18) * u, height: 40 * u).contentShape(Rectangle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressScale())
        .help(name)
        .accessibilityLabel(name)
    }

    private static func time(_ t: Double) -> String {
        let t = max(0, Int(t))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

// MARK: - Battery

/// A tank that's as full as the battery.
struct BatteryTile: View {
    @ObservedObject var battery: Battery
    @Environment(\.unit) private var u
    @Environment(\.edge) private var edge

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.36)
            if battery.present {
                Liquid(level: battery.level, color: NSColor(color))
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        Text(battery.percentText).font(.numeral(84 * u))
                            .contentTransition(.numericText(value: battery.level))
                            .frame(height: 66 * u)
                        Spacer()
                        if battery.pluggedIn { Image(systemName: "bolt.fill").font(.system(size: 22 * u)) }
                    }
                    Spacer()
                    Text(battery.statusText).font(.system(size: 15 * u, weight: .semibold))
                    if battery.low {
                        Text(battery.lowPowerMode ? "Plug in soon" : "Plug in, or turn on Low Power Mode").font(.system(size: 12 * u)).opacity(0.85)
                    }
                }
                .padding(20 * u)
            } else {
                TileNote(text: "This Mac runs on a power adapter.").padding(20 * u)
            }
        }
        .foregroundStyle(.white)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 26 * edge, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26 * edge, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
    }

    /// Deep enough for white text on top.
    private var color: Color {
        if battery.critical { return Color(red: 0.8, green: 0.16, blue: 0.14) }
        if battery.low { return Color(red: 0.78, green: 0.4, blue: 0.02) }
        if battery.lowPowerMode, !battery.pluggedIn { return Color(red: 0.62, green: 0.48, blue: 0.02) }
        return Color(red: 0.08, green: 0.52, blue: 0.36)
    }
}

/// Two waves sliding past each other. Core Animation moves them, so Widgets Window itself does
/// nothing per frame.
struct Liquid: NSViewRepresentable {
    let level: Double
    let color: NSColor
    func makeNSView(context: Context) -> LiquidView { LiquidView() }
    func updateNSView(_ v: LiquidView, context: Context) {
        v.set(level: level, color: color, still: context.environment.accessibilityReduceMotion)
        let hover = context.environment.hover
        v.tip(hover.moves ? hover.spot.x : 0)
    }
}

final class LiquidView: NSView {
    private let tank = CALayer(), back = CAShapeLayer(), front = CAShapeLayer()
    private var angle: CGFloat = 0
    private var level = 0.0, color = NSColor.green, still = false
    private var built = CGSize.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(tank)
        tank.addSublayer(back)
        tank.addSublayer(front)
    }

    /// The liquid runs to the side the pointer presses down, and sloshes on its way there.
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tank.setValue(to, forKeyPath: "transform.rotation.z")
        CATransaction.commit()
        tank.add(slosh, forKey: "slosh")
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func set(level: Double, color: NSColor, still: Bool) {
        guard level != self.level || color != self.color || still != self.still else { return }
        (self.level, self.color, self.still) = (level, color, still)
        build()
    }

    override func layout() {
        super.layout()
        if bounds.size != built { build() }
    }

    private func build() {
        guard bounds.width > 1 else { return }
        built = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Full is full; otherwise leave room for the crests.
        let height = bounds.height * min(1, max(0, level))
        // Turns around the middle of its surface, so it stays as full as it was.
        tank.bounds = bounds
        tank.anchorPoint = CGPoint(x: 0.5, y: height / bounds.height)
        tank.position = CGPoint(x: bounds.midX, y: height)
        wave(back, height: height + bounds.height * 0.015, size: bounds.height * 0.035, alpha: 0.45, shift: 0.45, seconds: 9)
        wave(front, height: height - bounds.height * 0.015, size: bounds.height * 0.028, alpha: 1, shift: 0, seconds: 6)
        CATransaction.commit()
    }

    /// Wider and deeper than the view, so no edge shows when it tips; slides by exactly
    /// one wavelength.
    private func wave(_ layer: CAShapeLayer, height: CGFloat, size: CGFloat, alpha: CGFloat, shift: CGFloat, seconds: Double) {
        let w = bounds.width
        let path = CGMutablePath()
        let left = -w * 0.2, right = w * 2.2, floor = -bounds.height * 0.4
        path.move(to: CGPoint(x: left, y: floor))
        for x in stride(from: left, through: right, by: 4) {
            path.addLine(to: CGPoint(x: x, y: height + size * sin((x / w + shift) * 2 * .pi)))
        }
        path.addLine(to: CGPoint(x: right, y: floor))
        path.closeSubpath()
        layer.path = path
        layer.fillColor = color.withAlphaComponent(alpha).cgColor
        layer.removeAllAnimations()
        guard !still else { return }
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = 0
        slide.toValue = -w
        slide.duration = seconds
        slide.repeatCount = .infinity
        slide.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        layer.add(slide, forKey: "slide")
    }
}
