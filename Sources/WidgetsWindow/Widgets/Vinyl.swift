// A record player: the cover on a record that turns while the music plays, and an arm that
// moves in as the song goes on. Core Animation turns it, so it costs the app nothing.
import AppKit
import QuartzCore
import SwiftUI

extension Catalog {
    static let musicWidgets: [WidgetSpec] = [
        WidgetSpec("vinyl", "Record player", "opticaldisc.fill", .music, "Your music on a turning record. Click it to stop or start", size: (4, 3), least: (3, 2), most: (8, 6),
                   keywords: "spotify apple music vinyl turntable last.fm", options: [player], services: playerAccount, sources: ears) { c in
            PlayerPick(players: Stores.players(c.options["from"]).map(c.stores.player)) { VinylTile(np: $0) }
        },
        WidgetSpec("songline", "Now playing", "waveform", .music, "The song in one line, with its buttons", size: (4, 1), least: (3, 1), most: (8, 2),
                   keywords: "spotify apple music small last.fm", options: [player], services: playerAccount, sources: ears) { c in
            PlayerPick(players: Stores.players(c.options["from"]).map(c.stores.player)) { SongLine(np: $0) }
        },
    ]
}

private struct VinylTile: View {
    @ObservedObject var np: NowPlaying
    @Environment(\.unit) private var u
    @Environment(\.edge) private var edge
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        GeometryReader { g in
            let d = g.size.height * 0.94
            ZStack(alignment: .topLeading) {
                Button { np.playPause() } label: { Record(art: np.artwork, turns: np.playing && !calm).frame(width: d, height: d).contentShape(Circle()) }
                    .buttonStyle(.plain).disabled(!np.controls).help(np.playing ? "Pause" : "Play").accessibilityLabel(np.playing ? "Pause" : "Play")
                    .shadow(color: .black.opacity(0.5), radius: 12 * u, y: 6 * u)
                    .offset(x: 0, y: g.size.height * 0.03)
                Arm().frame(width: d * 0.34, height: d * 0.8)
                    // Off the record while it's quiet, then from the edge inwards.
                    .rotationEffect(.degrees(np.playing ? 9 + 9.5 * np.progress : -4), anchor: UnitPoint(x: 0.72, y: 0.1))
                    .animation(.spring(duration: 0.9, bounce: 0.15), value: np.playing)
                    .offset(x: d * 0.73, y: -d * 0.01).allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 4 * u) {
                    Spacer()
                    Button { np.open() } label: {
                        Text(np.title.isEmpty ? np.error ?? "Nothing playing" : np.title).font(.system(size: 18 * u, weight: .bold)).lineLimit(3).multilineTextAlignment(.leading).minimumScaleFactor(0.75)
                    }
                    .buttonStyle(.plain).help("Open \(np.player.name)")
                    Text(np.artist).font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(2)
                    if np.controls {
                        HStack(spacing: 6 * u) {
                            key("backward.fill", "Previous") { np.send("previous track") }
                            key(np.playing ? "pause.fill" : "play.fill", np.playing ? "Pause" : "Play") { np.playPause() }
                            key("forward.fill", "Next") { np.send("next track") }
                        }
                        .padding(.top, 8 * u)
                    }
                }
                .frame(width: max(0, g.size.width - d * 1.1), alignment: .leading).frame(maxHeight: .infinity)
                .offset(x: d * 1.1)
            }
        }
        .card(18)
        .background { RoundedRectangle(cornerRadius: 26 * edge, style: .continuous).fill((np.tint ?? .clear).opacity(0.28)).animation(.easeInOut(duration: 0.8), value: np.tint) }
    }

    private func key(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13 * u, weight: .semibold)).frame(width: 30 * u, height: 30 * u).background(.white.opacity(0.13), in: Circle()).contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressScale()).help(name).accessibilityLabel(name)
    }
}

/// The arm: a pivot with its weight, a thin tube with a bend, and the head with the needle.
private struct Arm: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, metal = LinearGradient(colors: [Color(white: 0.95), Color(white: 0.6)], startPoint: .leading, endPoint: .trailing)
            let pivot = CGPoint(x: w * 0.72, y: h * 0.1), bend = CGPoint(x: w * 0.72, y: h * 0.74), tip = CGPoint(x: w * 0.5, y: h * 0.93)
            Path { p in p.move(to: CGPoint(x: pivot.x, y: 0)); p.addLine(to: bend); p.addLine(to: tip) }
                .stroke(metal, style: StrokeStyle(lineWidth: w * 0.05, lineCap: .round, lineJoin: .round))
            RoundedRectangle(cornerRadius: w * 0.03).fill(Color(white: 0.2)).frame(width: w * 0.16, height: h * 0.1).rotationEffect(.degrees(49)).position(tip)
            Circle().fill(metal).frame(width: w * 0.3, height: w * 0.3).overlay(Circle().fill(Color(white: 0.25)).padding(w * 0.09)).position(pivot)
        }
        .shadow(color: .black.opacity(0.45), radius: 4, x: 3, y: 4)
    }
}

/// The record, drawn once with the cover in its middle, then turned by Core Animation.
private struct Record: NSViewRepresentable {
    let art: NSImage?
    let turns: Bool
    func makeNSView(context: Context) -> RecordView { RecordView() }
    func updateNSView(_ v: RecordView, context: Context) { v.set(art, turns) }
}

final class RecordView: NSView {
    private let disc = CALayer(), label = CALayer(), shine = CAGradientLayer(), hole = CALayer()
    private var art: NSImage?
    private var turns = false
    private var drawn: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for l in [disc, shine, hole] { layer?.addSublayer(l) }
        disc.addSublayer(label)
        label.masksToBounds = true
        label.contentsGravity = .resizeAspectFill
        // The light stays where it is while the record turns under it.
        shine.type = .conic
        let on = NSColor.white.withAlphaComponent(0.2).cgColor, off = NSColor.clear.cgColor
        shine.colors = [off, on, off, off, on, off, off]
        shine.locations = [0, 0.1, 0.2, 0.5, 0.6, 0.7, 1]
        shine.startPoint = CGPoint(x: 0.5, y: 0.5); shine.endPoint = CGPoint(x: 1, y: 0.7)
        hole.backgroundColor = NSColor(white: 0.85, alpha: 1).cgColor
        disc.speed = 0
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func set(_ image: NSImage?, _ turns: Bool) {
        if image !== art { art = image; paint() }
        guard turns != self.turns else { return }
        self.turns = turns
        spin()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let d = min(bounds.width, bounds.height), c = CGPoint(x: bounds.midX, y: bounds.midY)
        for (l, s) in [(disc, d), (shine, d), (hole, d * 0.03)] { l.bounds = CGRect(x: 0, y: 0, width: s, height: s); l.position = c; l.cornerRadius = s / 2 }
        let m = CAShapeLayer()
        m.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: d, height: d), transform: nil)
        shine.mask = m
        label.bounds = CGRect(x: 0, y: 0, width: d * 0.44, height: d * 0.44)
        label.position = CGPoint(x: d / 2, y: d / 2)
        label.cornerRadius = d * 0.22
        CATransaction.commit()
        if abs(d - drawn) > 1 { drawn = d; paint() }
        if disc.animation(forKey: "turn") == nil { spin() }
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { spin() } }

    private func paint() {
        guard drawn > 0 else { return }
        let scale = window?.backingScaleFactor ?? 2
        disc.contentsScale = scale
        disc.contents = Self.grooves.layerContents(forContentsScale: scale)
        label.contentsScale = scale
        label.backgroundColor = NSColor(srgbRed: 0.75, green: 0.3, blue: 0.25, alpha: 1).cgColor
        let fade = CATransition()
        fade.duration = 0.4
        label.add(fade, forKey: "fade")
        label.contents = art?.layerContents(forContentsScale: scale)
    }

    /// Stops where it is and goes on from there.
    private func spin() {
        if disc.animation(forKey: "turn") == nil {
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0; a.toValue = -2 * Double.pi
            a.duration = 1.8 * 2   // half of 33 turns a minute is calmer to look at
            a.repeatCount = .infinity
            a.isRemovedOnCompletion = false
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            disc.add(a, forKey: "turn")
        }
        let now = CACurrentMediaTime()
        if turns, disc.speed == 0 {
            let at = disc.timeOffset
            disc.speed = 1; disc.timeOffset = 0; disc.beginTime = 0
            disc.beginTime = disc.convertTime(now, from: nil) - at
        } else if !turns, disc.speed != 0 {
            let at = disc.convertTime(now, from: nil)
            disc.speed = 0; disc.timeOffset = at
        }
    }

    private static let grooves = NSImage(size: NSSize(width: 480, height: 480), flipped: false) { r in
        NSColor(white: 0.055, alpha: 1).setFill()
        NSBezierPath(ovalIn: r).fill()
        for i in 0..<58 {
            // A few wider gaps between the songs.
            let edge = 6 + CGFloat(i) * 2.2, gap = i % 14 == 13
            let p = NSBezierPath(ovalIn: r.insetBy(dx: edge, dy: edge))
            p.lineWidth = gap ? 1.8 : 0.8
            NSColor(white: gap ? 0.02 : 0.17, alpha: i % 2 == 0 ? 1 : 0.6).setStroke()
            p.stroke()
        }
        return true
    }
}

private struct SongLine: View {
    @ObservedObject var np: NowPlaying
    @Environment(\.unit) private var u

    var body: some View {
        HStack(spacing: 13 * u) {
            ZStack {
                if let a = np.artwork { Image(nsImage: a).resizable().aspectRatio(contentMode: .fill).transition(.opacity) } else { RoundedRectangle(cornerRadius: 10 * u).fill(.white.opacity(0.1)).overlay(Image(systemName: "music.note").foregroundStyle(.quiet)) }
            }
            .frame(width: 52 * u, height: 52 * u).clipShape(RoundedRectangle(cornerRadius: 10 * u, style: .continuous))
            .onTapGesture { np.open() }.help("Open \(np.player.name)")
            VStack(alignment: .leading, spacing: 3 * u) {
                Text(np.title.isEmpty ? np.error ?? "Nothing playing" : np.title).font(.system(size: 15 * u, weight: .semibold)).lineLimit(1)
                HStack(spacing: 6 * u) {
                    if np.playing { EqualizerBars(playing: true, color: np.tint.map { NSColor($0) } ?? .white).frame(width: 12 * u, height: 10 * u) }
                    Text(np.artist).font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(1)
                }
                if np.duration > 0 {
                    GeometryReader { g in Capsule().fill(.white.opacity(0.18)).overlay(alignment: .leading) { Capsule().fill(np.tint ?? .white).frame(width: g.size.width * np.progress) } }.frame(height: 3 * u).padding(.top, 2 * u)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if np.controls {
                button(np.playing ? "pause.fill" : "play.fill", 20, np.playing ? "Pause" : "Play") { np.playPause() }
                button("forward.fill", 14, "Next") { np.send("next track") }
            }
        }
        .padding(.horizontal, 16 * u).frame(maxHeight: .infinity).foregroundStyle(.white).glass()
    }

    private func button(_ symbol: String, _ size: CGFloat, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: size * u)).frame(width: 30 * u, height: 40 * u).contentShape(Rectangle()).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(PressScale()).help(name).accessibilityLabel(name)
    }
}
