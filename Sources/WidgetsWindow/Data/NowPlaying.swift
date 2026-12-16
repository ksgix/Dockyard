import AppKit
import CoreImage
import QuartzCore
import SwiftUI

/// Where the music comes from.
enum Player: String, CaseIterable {
    case spotify, apple, lastfm, listenbrainz

    var name: String {
        switch self {
        case .spotify: "Spotify"
        case .apple: "Apple Music"
        case .lastfm: "Last.fm"
        case .listenbrainz: "ListenBrainz"
        }
    }
    /// The app on this Mac. The other two only say what you listen to, and can't be controlled.
    var bundleID: String? {
        switch self {
        case .spotify: "com.spotify.client"
        case .apple: "com.apple.Music"
        default: nil
        }
    }
    /// What AppleScript calls it.
    var script: String { self == .apple ? "Music" : "Spotify" }
    var announces: String { self == .apple ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged" }
    var service: Service? { self == .lastfm ? .lastfm : self == .listenbrainz ? .listenbrainz : nil }
}

// MARK: - Now playing (Spotify and Apple Music, via AppleScript)

/// Third-party apps can't read the system "Now Playing" info since macOS 15.4,
/// so ask the player directly. The first query triggers macOS's Automation prompt.
@MainActor
final class NowPlaying: ObservableObject {
    let player: Player
    init(_ player: Player = .spotify) { self.player = player }
    /// Play, pause and skip work.
    var controls: Bool { player.bundleID != nil }
    /// When it last started playing, to tell which of two players you use.
    private(set) var started = Date.distantPast

    /// Spotify is open (it may still be paused or stopped).
    @Published var running = false
    @Published var playing = false { didSet { if playing, !oldValue { started = Date() } } }
    /// An account that has to be connected first.
    @Published var problem: Problem?
    @Published var title = ""
    @Published var artist = ""
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var artwork: NSImage?
    /// The album art's average colour, for the buttons' glow.
    @Published var tint: Color?
    @Published var error: String?
    private var trackKey = ""
    private var busy = false
    private var pollAgain = false
    private var lastPoll = Date.distantPast
    private var observer: NSObjectProtocol?

    var progress: Double { duration > 0 ? min(1, position / duration) : 0 }

    /// Follow Spotify while the window is open. What played last shows until it answers.
    func start() {
        guard observer == nil, !Demo.isOn else { return }
        lastPoll = .distantPast
        guard controls else { return }
        // Spotify announces every play, pause, skip and new track to the whole system,
        // whoever caused it (this widget, its own window, media keys, a phone via Connect).
        // Reacting to that is instant; the AppleScript poll is only a fallback.
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(player.announces), object: nil, queue: .main
        ) { [weak self] note in
            let info = SpotifyState(note.userInfo ?? [:])
            MainActor.assumeIsolated { self?.handle(info) }
        }
    }

    func stop() {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
        observer = nil
    }

    /// The fields Spotify puts in its notification.
    struct SpotifyState: Sendable {
        let state: String, name: String, artist: String, trackID: String
        let duration: Double, position: Double?
        init(_ u: [AnyHashable: Any]) {
            // Apple Music calls the length "Total Time" and has no position.
            state = u["Player State"] as? String ?? ""
            name = u["Name"] as? String ?? ""
            artist = u["Artist"] as? String ?? ""
            trackID = u["Track ID"] as? String ?? ""
            duration = ((u["Duration"] ?? u["Total Time"]) as? NSNumber)?.doubleValue ?? 0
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
        if player == .apple || (!s.trackID.isEmpty && s.trackID != trackKey) { poll() }
    }

    /// Called every second: advances the progress bar, and asks Spotify now and then as a
    /// fallback. Spotify announces every change itself, and each ask starts `osascript` and
    /// wakes Spotify, so it's every 30 s while playing (to correct the position) and every
    /// 2 minutes otherwise.
    func tick() {
        if playing { position = min(position + 1, duration > 0 ? duration : .infinity) }
        if Date().timeIntervalSince(lastPoll) >= (controls ? playing ? 30 : 120 : 15) { poll() }
    }

    func poll() {
        guard !Demo.isOn else { return }
        guard !busy else { pollAgain = true; return }
        lastPoll = Date()
        guard let bundleID = player.bundleID else { listen(); return }
        // Never launch the player just to ask what's playing.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            running = false; playing = false; title = ""; artist = ""; artwork = nil; tint = nil; trackKey = ""; error = nil
            return
        }
        busy = true
        Task {
            let out = await Self.osascript(player == .apple ? Self.appleQuery : Self.query)
            busy = false
            defer { if pollAgain { pollAgain = false; poll() } }
            switch out {
            case .failure(let message):
                error = message.contains("-1743") ? "Allow Automation for \(player.name)" : nil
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
        duration = num(f[4]) / (player == .apple ? 1 : 1000)   // Spotify reports milliseconds
        if f[5] != trackKey {
            trackKey = f[5]
            artwork = nil
            loadArtwork(f.count > 6 ? f[6] : "")
        }
    }

    private func loadArtwork(_ ref: String) {
        if player == .apple { appleArtwork(); return }
        let key = trackKey
        guard let url = URL(string: ref), url.scheme == "https" else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            guard key == trackKey, let image = NSImage(data: data) else { return }
            artwork = image
            tint = Self.averageColor(image)
        }
    }

    /// Apple Music hands over the picture itself. A streamed song often has none there, so then
    /// Apple's own catalogue is asked for it.
    private func appleArtwork() {
        let key = trackKey, what = title + " " + artist
        Task {
            var image: NSImage?
            if case .success(let text) = await Self.osascript("tell application \"Music\" to if (count of artworks of current track) > 0 then return raw data of artwork 1 of current track") { image = Self.picture(text) }
            if image == nil, key == trackKey, let found = try? await Web.json("https://itunes.apple.com/search", ["term": what, "entity": "song", "limit": "1"]),
               let small = found["results"][0]["artworkUrl100"].string { image = await Web.image(small.replacingOccurrences(of: "100x100", with: "600x600")) }
            guard key == trackKey, let image else { return }
            artwork = image
            tint = Self.averageColor(image)
        }
    }

    /// AppleScript writes a picture as «data tdtaFFD8…».
    nonisolated static func picture(_ text: String) -> NSImage? {
        guard let from = text.range(of: "«data "), let to = text.range(of: "»") else { return nil }
        let hex = text[from.upperBound..<to.lowerBound].dropFirst(4).utf8
        func digit(_ c: UInt8) -> UInt8? { c >= 48 && c <= 57 ? c - 48 : c >= 65 && c <= 70 ? c - 55 : c >= 97 && c <= 102 ? c - 87 : nil }
        var bytes = [UInt8](), high: UInt8?
        bytes.reserveCapacity(hex.count / 2)
        for c in hex {
            guard let d = digit(c) else { return nil }
            if let h = high { bytes.append(h << 4 | d); high = nil } else { high = d }
        }
        return bytes.isEmpty ? nil : NSImage(data: Data(bytes))
    }

    // MARK: Last.fm and ListenBrainz

    /// What you listen to on any device, as the account was told.
    private func listen() {
        guard let service = player.service else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let song = try await Web.signedIn(service) { try await heard() }
                problem = nil; error = nil
                running = song != nil
                playing = song?.now ?? false
                title = song?.title ?? ""; artist = song?.artist ?? ""
                let key = title + "|" + artist
                guard key != trackKey else { return }
                trackKey = key
                artwork = nil; tint = nil
                if let c = song?.cover, let image = await Web.image(c), key == trackKey { artwork = image; tint = Self.averageColor(image) }
            } catch let p as Problem { problem = p
            } catch { if title.isEmpty { self.error = "\(player.name) can't be reached right now" } }
        }
    }

    private func heard() async throws -> (title: String, artist: String, now: Bool, cover: String?)? {
        let user = try Accounts.shared.need(player == .lastfm ? .lastfm : .listenbrainz, "user")
        if player == .lastfm {
            let t = try await Web.json("https://ws.audioscrobbler.com/2.0/", ["method": "user.getrecenttracks", "user": user, "api_key": try Accounts.shared.need(.lastfm), "format": "json", "limit": "1"])["recenttracks"]["track"]
            // One track comes on its own, and two when something is playing.
            let s = t[0].exists ? t[0] : t
            guard let title = s["name"].string else { return nil }
            let cover = s["image"].list.last?["#text"].string.flatMap { $0.isEmpty ? nil : $0.replacingOccurrences(of: "/300x300/", with: "/600x600/") }
            return (title, s["artist"]["#text"].string ?? "", s["@attr"]["nowplaying"].string == "true", cover)
        }
        let name = user.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? user
        let base = "https://api.listenbrainz.org/1/user/\(name)/"
        let playing = try await Web.json(base + "playing-now")["payload"]["listens"][0]["track_metadata"]
        let s = playing.exists ? playing : try await Web.json(base + "listens", ["count": "1"])["payload"]["listens"][0]["track_metadata"]
        guard let title = s["track_name"].string else { return nil }
        let map = s["mbid_mapping"]
        let cover = map["caa_release_mbid"].string.flatMap { id in map["caa_id"].string.map { "https://coverartarchive.org/release/\(id)/\($0)-500.jpg" } }
        return (title, s["artist_name"].string ?? "", playing.exists, cover)
    }

    /// Opens the player, or your page there.
    func open() {
        if let id = player.bundleID { Apps.open(id); return }
        let user = Accounts.shared.value(player == .lastfm ? .lastfm : .listenbrainz, "user").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        Apps.open(url: player == .lastfm ? "https://www.last.fm/user/\(user)" : "https://listenbrainz.org/user/\(user)")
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
        guard controls else { return }
        Task {
            _ = await Self.osascript("tell application \"\(player.script)\" to \(command)")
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

    private static let appleQuery = """
    tell application "Music"
      if player state is stopped then return "stopped"
      set t to current track
      set s to "paused"
      if player state is playing then set s to "playing"
      return s & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (player position as text) & linefeed & (duration of t as text) & linefeed & (persistent ID of t)
    end tell
    """

    enum Result { case success(String), failure(String) }

    /// Runs off the main thread, so a permission prompt can't freeze the window.
    nonisolated static func osascript(_ source: String, _ args: [String] = []) async -> Result {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = ["-e", source] + args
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


/// Spotify-green placeholder for when there's no album art.
enum SpotifyArt {
    static let gradient = LinearGradient(colors: [Color(red: 0.12, green: 0.84, blue: 0.38), Color(red: 0.05, green: 0.45, blue: 0.22)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Three little bars that bounce while music plays. Core Animation runs them, so they cost
/// Widgets Window nothing per frame.
struct EqualizerBars: NSViewRepresentable {
    let playing: Bool
    var color: NSColor = .white

    func makeNSView(context: Context) -> EqualizerView { EqualizerView() }
    func updateNSView(_ v: EqualizerView, context: Context) {
        v.update(playing: playing && !context.environment.accessibilityReduceMotion, color: color)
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
