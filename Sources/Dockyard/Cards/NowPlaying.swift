import AppKit
import CoreImage
import QuartzCore
import SwiftUI

// MARK: - Now playing (Spotify, via AppleScript)

/// Third-party apps can't read the system "Now Playing" info since macOS 15.4,
/// so ask Spotify directly. The first query triggers macOS's Automation prompt.
@MainActor
final class NowPlaying: ObservableObject {
    static let bundleID = "com.spotify.client"

    /// Spotify is open (it may still be paused or stopped).
    @Published var running = false
    @Published var playing = false
    @Published var title = ""
    @Published var artist = ""
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var artwork: NSImage?
    /// The album art's average colour, for the card's glow.
    @Published var tint: Color?
    @Published var error: String?
    private var trackKey = ""
    private var busy = false
    private var pollAgain = false
    private var lastPoll = Date.distantPast
    private var observer: NSObjectProtocol?

    var progress: Double { duration > 0 ? min(1, position / duration) : 0 }

    init() {
        // Spotify announces every play, pause, skip and new track to the whole system,
        // whoever caused it (this card, its own window, media keys, a phone via Connect).
        // Reacting to that is instant; the AppleScript poll is only a fallback.
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] note in
            let info = SpotifyState(note.userInfo ?? [:])
            MainActor.assumeIsolated { if !Demo.isOn { self?.handle(info) } }
        }
    }

    /// The fields Spotify puts in its notification.
    struct SpotifyState: Sendable {
        let state: String, name: String, artist: String, trackID: String
        let duration: Double, position: Double?
        init(_ u: [AnyHashable: Any]) {
            state = u["Player State"] as? String ?? ""
            name = u["Name"] as? String ?? ""
            artist = u["Artist"] as? String ?? ""
            trackID = u["Track ID"] as? String ?? ""
            duration = (u["Duration"] as? NSNumber)?.doubleValue ?? 0
            position = (u["Playback Position"] as? NSNumber)?.doubleValue
        }
    }

    private func handle(_ s: SpotifyState) {
        error = nil
        running = true
        lastPoll = Date()   // the regular poll can wait
        guard s.state != "Stopped" else {
            playing = false; title = ""; artist = ""; artwork = nil; trackKey = ""
            return
        }
        playing = s.state == "Playing"
        if !s.name.isEmpty { title = s.name }
        artist = s.artist
        if s.duration > 0 { duration = s.duration / 1000 }   // milliseconds
        if let p = s.position { position = p }
        // A new track: the cover's address only comes from AppleScript, so ask now.
        if !s.trackID.isEmpty, s.trackID != trackKey { poll() }
    }

    /// Called every second: advances the progress bar, and asks Spotify now and then as a
    /// fallback. Spotify announces every change itself, and each ask starts `osascript` and
    /// wakes Spotify, so it's every 30 s while playing (to correct the position) and every
    /// 2 minutes otherwise.
    func tick() {
        if playing { position = min(position + 1, duration > 0 ? duration : .infinity) }
        if Date().timeIntervalSince(lastPoll) >= (playing ? 30 : 120) { poll() }
    }

    func poll() {
        guard !Demo.isOn else { return }
        guard !busy else { pollAgain = true; return }
        lastPoll = Date()
        // Never launch Spotify just to ask what's playing.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty else {
            running = false; playing = false; title = ""; artist = ""; artwork = nil; tint = nil; trackKey = ""; error = nil
            return
        }
        busy = true
        Task {
            let out = await Self.osascript(Self.query)
            busy = false
            defer { if pollAgain { pollAgain = false; poll() } }
            switch out {
            case .failure(let message):
                error = message.contains("-1743") ? "Allow Automation for Spotify" : nil
            case .success(let text):
                error = nil
                apply(text.components(separatedBy: "\n"))
            }
        }
    }

    private func apply(_ f: [String]) {
        running = true
        guard f.count >= 6, f[0] != "stopped" else { playing = false; title = ""; artist = ""; artwork = nil; trackKey = ""; return }
        let num = { (s: String) in Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        playing = f[0] == "playing"
        title = f[1]; artist = f[2]
        position = num(f[3])
        duration = num(f[4]) / 1000   // Spotify reports milliseconds
        if f[5] != trackKey {
            trackKey = f[5]
            artwork = nil
            loadArtwork(f.count > 6 ? f[6] : "")
        }
    }

    private func loadArtwork(_ ref: String) {
        let key = trackKey
        guard let url = URL(string: ref), url.scheme == "https" else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            guard key == trackKey, let image = NSImage(data: data) else { return }
            artwork = image
            tint = Self.averageColor(image)
        }
    }

    /// Average colour of an image, brightened a little so dark covers still glow.
    private static func averageColor(_ image: NSImage) -> Color? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let input = CIImage(cgImage: cg)
        guard let avg = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: input.extent)])?.outputImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        CIContext().render(avg, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let ns = NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &a)
        return Color(hue: hue, saturation: min(1, sat * 1.25), brightness: max(0.55, bri))
    }

    /// Play/pause, or open Spotify and start playing if it isn't running.
    func playPause() {
        if running {
            playing.toggle()   // show it now; Spotify's notification confirms it
            send("playpause")
        } else {
            send("play")
        }
    }

    func send(_ command: String) {
        if command == "next track" || command == "previous track" { position = 0 }
        Task {
            _ = await Self.osascript("tell application \"Spotify\" to \(command)")
            poll()
        }
    }

    /// Fields, one per line: state, title, artist, position, duration, track id, artwork URL.
    private static let query = """
    tell application "Spotify"
      if player state is stopped then return "stopped"
      set t to current track
      return (player state as text) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (player position as text) & linefeed & (duration of t as text) & linefeed & (id of t) & linefeed & (artwork url of t)
    end tell
    """

    enum Result { case success(String), failure(String) }

    /// Runs off the main thread, so a permission prompt can't freeze the Dock overlay.
    nonisolated static func osascript(_ source: String) async -> Result {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = ["-e", source]
                let out = Pipe(), err = Pipe()
                proc.standardOutput = out
                proc.standardError = err
                do { try proc.run() } catch { cont.resume(returning: .failure("\(error)")); return }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                let errData = err.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                // Strip only osascript's final newline: empty trailing fields (no artwork) must survive.
                var text = String(decoding: data, as: UTF8.self)
                if text.hasSuffix("\n") { text.removeLast() }
                cont.resume(returning: proc.terminationStatus == 0 ? .success(text) : .failure(String(decoding: errData, as: UTF8.self)))
            }
        }
    }
}


struct NowPlayingDetail: View {
    @ObservedObject var np: NowPlaying
    var body: some View {
        DetailCard(title: "Now Playing · Spotify", action: ("Open Spotify", { Apps.open(NowPlaying.bundleID) })) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(SpotifyArt.gradient)
                    if let image = np.artwork {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "music.note").font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .frame(width: 92, height: 92)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(radius: 6, y: 3)

                VStack(alignment: .leading, spacing: 3) {
                    Marquee(text: np.title.isEmpty ? (np.error ?? (np.running ? "Nothing playing" : "Spotify isn't open")) : np.title,
                            font: .system(size: 15, weight: .semibold), color: .primary).id(np.title)
                    if !np.artist.isEmpty {
                        Marquee(text: np.artist, font: .system(size: 13), color: .secondary).id(np.artist)
                    }
                    Spacer(minLength: 6)
                    if np.duration > 0 {
                        ProgressView(value: np.progress).tint(.white)
                        HStack {
                            Text(Self.time(np.position)); Spacer(); Text("-" + Self.time(np.duration - np.position))
                        }
                        .font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 34) {
                Spacer()
                button("backward.fill", 18) { np.send("previous track") }
                button(np.playing ? "pause.fill" : "play.fill", 26) { np.playPause() }
                button("forward.fill", 18) { np.send("next track") }
                Spacer()
            }
        }
    }

    private func button(_ symbol: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(width: 36, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    static func time(_ t: Double) -> String {
        let t = max(0, Int(t))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Spotify-green placeholder for when there's no album art.
enum SpotifyArt {
    static let gradient = LinearGradient(colors: [Color(red: 0.12, green: 0.84, blue: 0.38), Color(red: 0.05, green: 0.45, blue: 0.22)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Three little bars that bounce while music plays. Core Animation runs them, so they cost
/// Dockyard nothing per frame, but macOS still redraws them at the display's rate; so on the
/// bar they only bounce while the pointer is near it, and rest as short bars otherwise.
struct EqualizerBars: NSViewRepresentable {
    let playing: Bool
    var color: NSColor = .white

    func makeNSView(context: Context) -> EqualizerView { EqualizerView() }
    func updateNSView(_ v: EqualizerView, context: Context) {
        let env = context.environment
        v.update(playing: playing && !env.cardAnimationsPaused && env.cardsLively, color: color)
    }
}

final class EqualizerView: NSView {
    private var bars: [CALayer] = []
    private var playing: Bool?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        build()
    }

    func update(playing: Bool, color: NSColor) {
        bars.forEach { $0.backgroundColor = color.cgColor }
        guard playing != self.playing else { return }
        self.playing = playing
        animate()
    }

    private func build() {
        guard let root = layer, bounds.width > 0 else { return }
        bars.forEach { $0.removeFromSuperlayer() }
        let n = 3, gap = bounds.width * 0.2
        let w = (bounds.width - gap * CGFloat(n - 1)) / CGFloat(n)
        bars = (0..<n).map { i in
            let bar = CALayer()
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            bar.bounds = CGRect(x: 0, y: 0, width: w, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(i) * (w + gap) + w / 2, y: 0)
            bar.cornerRadius = w / 2
            bar.backgroundColor = NSColor.white.cgColor
            root.addSublayer(bar)
            return bar
        }
        let was = playing
        playing = nil
        update(playing: was ?? false, color: NSColor(cgColor: bars.first?.backgroundColor ?? NSColor.white.cgColor) ?? .white)
    }

    private func animate() {
        for (i, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            if playing == true {
                let a = CABasicAnimation(keyPath: "transform.scale.y")
                a.fromValue = 0.25
                a.toValue = 1
                a.duration = [0.42, 0.31, 0.53][i % 3]
                a.autoreverses = true
                a.repeatCount = .infinity
                a.timeOffset = Double(i) * 0.17
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                bar.add(a, forKey: "eq")
            } else {
                bar.transform = CATransform3DMakeScale(1, 0.25, 1)
            }
        }
        if playing == true { bars.forEach { $0.transform = CATransform3DIdentity } }
    }
}
