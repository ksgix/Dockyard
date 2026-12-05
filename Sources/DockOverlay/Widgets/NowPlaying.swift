import AppKit
import SwiftUI

// MARK: - Now playing (Spotify or Apple Music, via AppleScript)

/// Third-party apps can't read the system "Now Playing" info since macOS 15.4,
/// so ask the players directly. The first query triggers macOS's Automation prompt.
@MainActor
final class NowPlaying: ObservableObject {
    enum Player: String {
        case spotify = "Spotify", music = "Music"
        var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
        var icon: String { self == .spotify ? "dot.radiowaves.left.and.right" : "music.note" }
    }

    @Published var player: Player?
    @Published var playing = false
    @Published var title = ""
    @Published var artist = ""
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var artwork: NSImage?
    @Published var error: String?
    private var trackKey = ""
    private var busy = false
    private var lastPoll = Date.distantPast

    var progress: Double { duration > 0 ? min(1, position / duration) : 0 }

    /// Called every second: polls every 3 s and advances the progress bar in between.
    func tick() {
        if playing { position += 1 }
        if Date().timeIntervalSince(lastPoll) >= 3 { poll() }
    }

    func poll() {
        guard !busy else { return }
        lastPoll = Date()
        let running = { (p: Player) in !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleID).isEmpty }
        // Prefer whichever player is running; Spotify wins if both are.
        guard let p: Player = running(.spotify) ? .spotify : running(.music) ? .music : nil else {
            player = nil; playing = false; title = ""; return
        }
        busy = true
        Task {
            let out = await Self.osascript(Self.query(p))
            busy = false
            switch out {
            case .failure(let message):
                error = message.contains("-1743") ? "Allow Automation for \(p.rawValue)" : nil
            case .success(let text):
                error = nil
                apply(p, text.components(separatedBy: "\n"))
            }
        }
    }

    private func apply(_ p: Player, _ f: [String]) {
        player = p
        guard f.count >= 6, f[0] != "stopped" else { playing = false; title = ""; artist = ""; artwork = nil; return }
        let num = { (s: String) in Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        playing = f[0] == "playing"
        title = f[1]; artist = f[2]
        position = num(f[3])
        duration = p == .spotify ? num(f[4]) / 1000 : num(f[4])   // Spotify reports milliseconds
        let key = f[5]
        if key != trackKey {
            trackKey = key
            artwork = nil
            loadArtwork(p, f.count > 6 ? f[6] : "")
        }
    }

    private func loadArtwork(_ p: Player, _ ref: String) {
        let key = trackKey
        Task {
            var image: NSImage?
            if p == .spotify, let url = URL(string: ref), url.scheme == "https" {
                if let (data, _) = try? await URLSession.shared.data(from: url) { image = NSImage(data: data) }
            } else if p == .music, !ref.isEmpty {
                image = NSImage(contentsOfFile: ref)
            }
            if key == trackKey { artwork = image }
        }
    }

    func send(_ command: String) {
        guard let p = player else { return }
        Task {
            _ = await Self.osascript("tell application \"\(p.rawValue)\" to \(command)")
            try? await Task.sleep(for: .milliseconds(300))
            poll()
        }
    }

    /// Fields, one per line: state, title, artist, position, duration, track key, artwork (URL or file).
    private static func query(_ p: Player) -> String {
        switch p {
        case .spotify:
            return """
            tell application "Spotify"
              if player state is stopped then return "stopped"
              set t to current track
              return (player state as text) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (player position as text) & linefeed & (duration of t as text) & linefeed & (id of t) & linefeed & (artwork url of t)
            end tell
            """
        case .music:
            let art = NSTemporaryDirectory() + "dockoverlay-art"
            return """
            tell application "Music"
              if player state is stopped then return "stopped"
              set t to current track
              set out to (player state as text) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (player position as text) & linefeed & (duration of t as text) & linefeed & (persistent ID of t)
              set raw to missing value
              try
                set raw to raw data of artwork 1 of t
              end try
            end tell
            if raw is missing value then return out & linefeed & ""
            set f to open for access (POSIX file "\(art)") with write permission
            set eof f to 0
            write raw to f
            close access f
            return out & linefeed & "\(art)"
            """
        }
    }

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

/// One line of text that slides back and forth when it doesn't fit; static otherwise.
struct NowPlayingWidget: View {
    @ObservedObject var np: NowPlaying
    let s: CGFloat
    var body: some View {
        WidgetCard(s: s, padding: 4 * s) {
            HStack(spacing: 7 * s) {
                art
                VStack(alignment: .leading, spacing: 1 * s) {
                    let title = np.title.isEmpty ? (np.error ?? "Not playing") : np.title
                    Marquee(text: title, font: .system(size: 12 * s, weight: .semibold), color: .white).id(title)
                    if !np.artist.isEmpty {
                        Marquee(text: np.artist, font: .system(size: 10.5 * s), color: .white.opacity(0.6)).id(np.artist)
                    }
                    if np.duration > 0 {
                        GeometryReader { g in
                            Capsule().fill(.white.opacity(0.18))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(.white.opacity(0.85)).frame(width: g.size.width * np.progress)
                                }
                        }
                        .frame(height: 2.5 * s)
                        .padding(.top, 2 * s)
                        .animation(.linear(duration: 1), value: np.progress)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                if np.player != nil, !np.title.isEmpty {
                    HStack(spacing: 2 * s) {
                        control(np.playing ? "pause.fill" : "play.fill", size: 15) { np.send("playpause") }
                        control("forward.fill", size: 11) { np.send("next track") }
                    }
                }
            }
            .padding(.trailing, 4 * s)
        }
    }

    private var art: some View {
        let side = 26 * s
        return ZStack {
            RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                .fill(LinearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
            if let image = np.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: np.player?.icon ?? "music.note").font(.system(size: 13 * s, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 6 * s, style: .continuous))
    }

    private func control(_ symbol: String, size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * s)).foregroundStyle(.white)
                .frame(width: 18 * s, height: 26 * s).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}


struct NowPlayingDetail: View {
    @ObservedObject var np: NowPlaying
    var body: some View {
        DetailCard(title: np.player.map { "Now Playing · \($0.rawValue)" } ?? "Now Playing",
                   action: ("Open \(np.player?.rawValue ?? "Music")", { Apps.open(np.player?.bundleID ?? "com.apple.Music") })) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LinearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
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
                    Marquee(text: np.title.isEmpty ? (np.error ?? "Nothing playing") : np.title,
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
                button(np.playing ? "pause.fill" : "play.fill", 26) { np.send("playpause") }
                button("forward.fill", 18) { np.send("next track") }
                Spacer()
            }
            .disabled(np.player == nil)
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
