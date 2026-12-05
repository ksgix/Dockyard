import SwiftUI
import AppKit

@MainActor
final class SpotifyStore: ObservableObject {
    static let shared = SpotifyStore()
    static let bundleID = "com.spotify.client"

    @Published var isRunning = false
    @Published var isPlaying = false
    @Published var permissionDenied = false
    @Published var title = ""
    @Published var artist = ""
    @Published var album = ""
    @Published var artwork: NSImage?
    @Published var position: Double = 0
    @Published var duration: Double = 0

    private var artworkURL = ""
    private var timer: Timer?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        poll()
    }

    private var polling = false

    func poll() {
        isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
        // Never "tell" Spotify unless it's already running, or AppleScript would launch it.
        guard isRunning else {
            isPlaying = false
            title = ""
            return
        }
        let script = """
        tell application "Spotify"
            set s to player state as string
            if s is "stopped" then return "stopped"
            set t to current track
            return s & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & (artwork url of t) & linefeed & (player position as string) & linefeed & ((duration of t) as string)
        end tell
        """
        guard !polling else { return }
        polling = true
        Task {
            let result = await AppleScript.runInBackground(script)
            polling = false
            apply(result)
        }
    }

    private func apply(_ result: Result<String, AppleScript.Failure>) {
        switch result {
        case .failure(let f):
            permissionDenied = f.code == -1743
        case .success(let out):
            permissionDenied = false
            let parts = out.components(separatedBy: "\n")
            guard parts.count >= 7 else {
                isPlaying = false
                title = ""
                return
            }
            isPlaying = parts[0] == "playing"
            title = parts[1]
            artist = parts[2]
            album = parts[3]
            position = Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0
            duration = (Double(parts[6].replacingOccurrences(of: ",", with: ".")) ?? 0) / 1000
            if parts[4] != artworkURL {
                artworkURL = parts[4]
                loadArtwork(parts[4])
            }
        }
    }

    private func loadArtwork(_ s: String) {
        guard let url = URL(string: s) else { artwork = nil; return }
        Task {
            if let (data, _) = try? await URLSession.shared.data(from: url), let img = NSImage(data: data) {
                self.artwork = img
            }
        }
    }

    private func command(_ cmd: String) {
        guard isRunning else { return }
        Task {
            _ = await AppleScript.runInBackground("tell application \"Spotify\" to \(cmd)")
            try? await Task.sleep(for: .milliseconds(150))
            poll()
        }
    }

    func playPause() { command("playpause") }
    func next() { command("next track") }
    func previous() { command("previous track") }
    func seek(_ seconds: Double) { command("set player position to \(Int(seconds))") }
    func launch() { Links.openApp(Self.bundleID) }
}

struct SpotifyWidget: View {
    @ObservedObject private var s = SpotifyStore.shared

    var body: some View {
        WidgetTile(title: "Spotify") {
            HStack(spacing: 8) {
                Artwork(image: s.artwork, size: 34, show: s.isRunning && !s.title.isEmpty)
                if s.isRunning && !s.title.isEmpty {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                        Text(s.artist).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(width: 96, alignment: .leading)
                    Button { s.playPause() } label: {
                        Image(systemName: s.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 13))
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                }
            }
        } detail: {
            SpotifyDetail()
        }
        .onAppear { s.start() }
    }
}

private struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    var show = true

    var body: some View {
        Group {
            if show, let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [.green.opacity(0.7), .green.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "music.note").font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.18, style: .continuous))
    }
}

private struct SpotifyDetail: View {
    @ObservedObject private var s = SpotifyStore.shared

    var body: some View {
        if !s.isRunning {
            Text("Spotify isn't running.").foregroundStyle(.secondary)
            Button("Open Spotify") { s.launch() }
        } else if s.permissionDenied {
            Text("Allow Dockyard to control Spotify in System Settings → Privacy & Security → Automation.")
                .font(.callout).foregroundStyle(.secondary)
            Button("Open Automation Settings") {
                Links.open("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
            }
        } else if s.title.isEmpty {
            Text("Nothing playing.").foregroundStyle(.secondary)
            Button("Play") { s.playPause() }
        } else {
            VStack(spacing: 10) {
                Artwork(image: s.artwork, size: 292)
                VStack(spacing: 2) {
                    Text(s.title).font(.headline).lineLimit(2).multilineTextAlignment(.center)
                    Text(s.artist).foregroundStyle(.secondary).lineLimit(1)
                    Text(s.album).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                }
                VStack(spacing: 2) {
                    ProgressView(value: min(s.position, max(s.duration, 1)), total: max(s.duration, 1))
                    HStack {
                        Text(Fmt.clock(s.position))
                        Spacer()
                        Text(Fmt.clock(s.duration))
                    }
                    .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                }
                HStack(spacing: 34) {
                    Button { s.previous() } label: { Image(systemName: "backward.fill") }
                    Button { s.playPause() } label: {
                        Image(systemName: s.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 36))
                    }
                    Button { s.next() } label: { Image(systemName: "forward.fill") }
                }
                .font(.title2)
                .buttonStyle(.plain)
                Button("Open Spotify") { s.launch() }.buttonStyle(.link)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
