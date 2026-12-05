// DockOverlay: wide widgets that sit *inside* Apple's real Dock.
//
// The real Dock only has square icons, so we reserve room with spacer tiles
// (`lab/dock-tweaks.sh slot <index> [count]`) and float a borderless panel exactly
// over each run of 2+ consecutive spacers. Spacer positions come from the Dock's
// accessibility tree, so this process (or the Terminal that starts it) needs
// Accessibility permission.
//
// Widgets per slot, left to right:  defaults write app.dockyard.tile.overlay widgets -array clock system
// Debug outlines of the Dock items: DockOverlay --debug
import AppKit
import ApplicationServices
import SwiftUI

// MARK: - Finding the slots in the Dock

struct DockItem {
    let subrole: String
    let frame: CGRect   // accessibility coordinates: origin at the top-left of the main screen
}

enum DockScanner {
    static func items() -> [DockItem] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [] }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        guard let list = children(app).first(where: { string($0, kAXRoleAttribute) == kAXListRole }) else { return [] }
        return children(list).compactMap { e in
            guard let p = value(e, kAXPositionAttribute, CGPoint.zero, .cgPoint),
                  let s = value(e, kAXSizeAttribute, CGSize.zero, .cgSize) else { return nil }
            return DockItem(subrole: string(e, kAXSubroleAttribute) ?? "", frame: CGRect(origin: p, size: s))
        }
    }

    /// Runs of 2+ adjacent full-width spacers, each as one rectangle (accessibility coordinates).
    /// Also returns a normal app item, used to size the widget like the icons around it.
    static func slots(in items: [DockItem]) -> (slots: [CGRect], reference: CGRect?) {
        let reference = items.first { $0.subrole == "AXApplicationDockItem" }?.frame
        let fullWidth = reference?.width ?? 0
        var slots: [CGRect] = []
        var run: [CGRect] = []
        func flush() {
            if run.count >= 2 { slots.append(run.dropFirst().reduce(run[0]) { $0.union($1) }) }
            run = []
        }
        for item in items {
            // Small spacers are half width; only full spacers count toward a slot.
            if item.subrole == "AXSpacerDockItem", item.frame.width >= fullWidth * 0.8 { run.append(item.frame) } else { flush() }
        }
        flush()
        return (slots, reference)
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v) == .success else { return [] }
        return v as? [AXUIElement] ?? []
    }
    private static func string(_ e: AXUIElement, _ name: String) -> String? {
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { return nil }
        return v as? String
    }
    private static func value<T: BitwiseCopyable>(_ e: AXUIElement, _ name: String, _ initial: T, _ type: AXValueType) -> T? {
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success, let v,
              CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var out = initial
        return withUnsafeMutableBytes(of: &out) { AXValueGetValue(v as! AXValue, type, $0.baseAddress!) } ? out : nil
    }
}

// MARK: - Data

@MainActor
final class Stats: ObservableObject {
    @Published var now = Date()
    @Published var cpu: Double = 0
    @Published var memory: Double = 0
    @Published var history: [Double] = Array(repeating: 0, count: 40)
    private var prev: (UInt32, UInt32, UInt32, UInt32)?

    func tick() {
        now = Date()
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let t = load.cpu_ticks
            if let p = prev {
                let busy = Double(t.0 &- p.0) + Double(t.1 &- p.1) + Double(t.3 &- p.3)
                let total = busy + Double(t.2 &- p.2)
                if total > 0 { cpu = busy / total; history.append(cpu); history.removeFirst() }
            }
            prev = t
        }
        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let vr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount)
            }
        }
        if vr == KERN_SUCCESS {
            let page = Double(vm_kernel_page_size)
            let used = Double(vm.active_count + vm.wire_count + vm.compressor_page_count) * page
            memory = min(1, used / Double(ProcessInfo.processInfo.physicalMemory))
        }
    }
}

// MARK: - Widgets (drawn at the height of the Dock's icons; s = height / 48)

enum WidgetKind: String {
    case clock, system, nowplaying, weather
    var title: String {
        switch self { case .clock: "Calendar"; case .system: "Activity Monitor"; case .nowplaying: "Player"; case .weather: "Weather" }
    }
}

struct WidgetCard<Content: View>: View {
    let s: CGFloat
    var padding: CGFloat?
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(.horizontal, padding ?? 10 * s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.20), Color(white: 0.07)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                        .strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.35), radius: 2 * s, y: 1 * s)
            )
    }
}

struct ClockWidget: View {
    @ObservedObject var stats: Stats
    let s: CGFloat
    var body: some View {
        WidgetCard(s: s) {
            HStack(alignment: .center, spacing: 8 * s) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(stats.now, format: .dateTime.weekday(.abbreviated))
                        .font(.system(size: 10 * s, weight: .heavy)).textCase(.uppercase).foregroundStyle(.red)
                    Text(stats.now, format: .dateTime.day())
                        .font(.system(size: 20 * s, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                }
                Spacer(minLength: 0)
                Text(stats.now, format: .dateTime.hour().minute())
                    .font(.system(size: 22 * s, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            }
        }
    }
}

struct SystemWidget: View {
    @ObservedObject var stats: Stats
    let s: CGFloat
    var body: some View {
        WidgetCard(s: s) {
            HStack(spacing: 8 * s) {
                gauge("CPU", stats.cpu, .green)
                HStack(alignment: .bottom, spacing: 1 * s) {
                    ForEach(Array(stats.history.suffix(20).enumerated()), id: \.offset) { _, v in
                        Capsule().fill(color(v)).frame(width: 2 * s, height: max(2 * s, 26 * s * v))
                    }
                }
                .frame(height: 26 * s, alignment: .bottom)
                gauge("MEM", stats.memory, .blue)
            }
        }
    }
    private func gauge(_ label: String, _ v: Double, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1 * s) {
            Text(label).font(.system(size: 8 * s, weight: .heavy)).foregroundStyle(.white.opacity(0.5))
            Text("\(Int(v * 100))%").font(.system(size: 15 * s, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white).lineLimit(1).fixedSize()
        }
    }
    private func color(_ v: Double) -> Color { v > 0.8 ? .red : v > 0.5 ? .orange : .green }
}

// MARK: - Weather (Open-Meteo: free, no API key)

/// City: `defaults write app.dockyard.tile.overlay city "Berlin"`. Without one, the city
/// of the Mac's time zone is used. Units: `... fahrenheit -bool true`.
@MainActor
final class Weather: ObservableObject {
    @Published var city = ""
    @Published var temp: Double?
    @Published var high: Double?
    @Published var low: Double?
    @Published var code = 0
    @Published var isDay = true
    @Published var error: String?
    private var place: (name: String, lat: Double, lon: Double)?
    private var lastFetch = Date.distantPast

    func tick() {
        if Date().timeIntervalSince(lastFetch) >= 15 * 60 { refresh() }
    }

    func refresh() {
        lastFetch = Date()
        let defaults = UserDefaults.standard
        let wanted = defaults.string(forKey: "city")
            ?? TimeZone.current.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") }
            ?? ""
        let fahrenheit = defaults.bool(forKey: "fahrenheit")
        Task {
            do {
                if place?.name != wanted { place = try await Self.geocode(wanted) }
                guard let place else { error = "Set a city"; return }
                city = place.name
                try await load(place.lat, place.lon, fahrenheit)
                error = nil
            } catch {
                self.error = "Weather offline"
                lastFetch = Date().addingTimeInterval(-14 * 60)   // retry in a minute
            }
        }
    }

    private func load(_ lat: Double, _ lon: Double, _ fahrenheit: Bool) async throws {
        struct R: Decodable {
            struct C: Decodable { let temperature_2m: Double; let weather_code: Int; let is_day: Int }
            struct D: Decodable { let temperature_2m_max: [Double]; let temperature_2m_min: [Double] }
            let current: C
            let daily: D
        }
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            .init(name: "latitude", value: String(lat)), .init(name: "longitude", value: String(lon)),
            .init(name: "current", value: "temperature_2m,weather_code,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            .init(name: "forecast_days", value: "1"), .init(name: "timezone", value: "auto"),
            .init(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
        ]
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        let r = try JSONDecoder().decode(R.self, from: data)
        temp = r.current.temperature_2m
        code = r.current.weather_code
        isDay = r.current.is_day == 1
        high = r.daily.temperature_2m_max.first
        low = r.daily.temperature_2m_min.first
    }

    private static func geocode(_ name: String) async throws -> (name: String, lat: Double, lon: Double)? {
        struct R: Decodable { struct P: Decodable { let name: String; let latitude: Double; let longitude: Double }; let results: [P]? }
        guard !name.isEmpty else { return nil }
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comps.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "1")]
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        guard let p = try JSONDecoder().decode(R.self, from: data).results?.first else { return nil }
        return (name, p.latitude, p.longitude)
    }

    static func symbol(_ code: Int, isDay: Bool) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 80...82: "cloud.heavyrain.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }
}

struct WeatherWidget: View {
    @ObservedObject var w: Weather
    let s: CGFloat
    var body: some View {
        WidgetCard(s: s) {
            HStack(spacing: 6 * s) {
                Image(systemName: Weather.symbol(w.code, isDay: w.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 20 * s))
                Text(w.temp.map { "\(Int($0.rounded()))°" } ?? "--")
                    .font(.system(size: 20 * s, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white).fixedSize()
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 1 * s) {
                    Text(w.error ?? w.city).font(.system(size: 9.5 * s, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    if let h = w.high, let l = w.low {
                        Text("H\(Int(h.rounded()))° L\(Int(l.rounded()))°")
                            .font(.system(size: 9 * s, weight: .medium)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .lineLimit(1)
            }
        }
    }
}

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
struct Marquee: View {
    let text: String
    let font: Font
    let color: Color
    @State private var textWidth: CGFloat = 0

    var body: some View {
        Text(text).font(font).lineLimit(1).opacity(0)       // sets the height; width comes from the parent
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    let overflow = max(0, textWidth - g.size.width)
                    if overflow > 0 {
                        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                            label.offset(x: -Self.offset(overflow, ctx.date.timeIntervalSinceReferenceDate))
                        }
                        .frame(width: g.size.width, height: g.size.height, alignment: .leading)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                                     .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                             startPoint: .leading, endPoint: .trailing))
                    } else {
                        label
                    }
                }
            }
            .clipped()
    }

    private var label: some View {
        Text(text).font(font).foregroundStyle(color).lineLimit(1).fixedSize()
            .background(GeometryReader { t in
                Color.clear.onAppear { textWidth = t.size.width }
                    .onChange(of: t.size.width) { _, w in textWidth = w }
            })
    }

    /// Pause at the start, glide to the end at 25 pt/s, pause, glide back.
    static func offset(_ overflow: CGFloat, _ t: TimeInterval) -> CGFloat {
        let pause = 2.0, glide = Double(overflow) / 25
        let phase = t.truncatingRemainder(dividingBy: 2 * (pause + glide))
        switch phase {
        case ..<pause: return 0
        case ..<(pause + glide): return overflow * CGFloat((phase - pause) / glide)
        case ..<(2 * pause + glide): return overflow
        default: return overflow * CGFloat(1 - (phase - 2 * pause - glide) / glide)
        }
    }
}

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

// MARK: - Panels

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
}

final class ClickHost<V: View>: NSHostingView<V> {
    var menuProvider: (() -> NSMenu)?
    override func rightMouseDown(with event: NSEvent) {
        if let m = menuProvider?() { NSMenu.popUpContextMenu(m, with: event, for: self) }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class Overlay: NSObject, NSApplicationDelegate {
    let stats = Stats()
    let nowPlaying = NowPlaying()
    let weather = Weather()
    let debug = CommandLine.arguments.contains("--debug")
    var panels: [NSPanel] = []
    var debugPanels: [NSPanel] = []
    var lastLayout: [CGRect] = []
    var timers: [Timer] = []

    var kinds: [WidgetKind] {
        let names = UserDefaults.standard.stringArray(forKey: "widgets") ?? ["clock", "nowplaying", "weather", "system"]
        return names.compactMap(WidgetKind.init(rawValue:))
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        let trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        if !trusted { print("DockOverlay needs Accessibility permission to find the Dock's spacers.") }
        stats.tick()
        nowPlaying.poll()
        timers.append(.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.stats.tick(); self?.nowPlaying.tick(); self?.weather.tick() }
        })
        // Follow the Dock: it moves when apps launch/quit, when it hides, and while magnifying.
        timers.append(.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.layout() }
        })
        layout()
    }

    /// Converts accessibility (top-left origin) to AppKit (bottom-left origin) coordinates.
    private func appKit(_ r: CGRect) -> CGRect {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
    }

    /// The part of a slot where icons are drawn: same height and inset as a neighbouring app icon.
    private func widgetRect(slot: CGRect, reference: CGRect) -> CGRect {
        // Measured on macOS 26 at two Dock sizes (items 38×50 and 46×58): the visible icon
        // is 77.5% of the item's width, centred horizontally, and its bottom sits 11 pt above
        // the item's reported bottom (10 pt indicator area + 1 pt the Dock's rounded AX frames add).
        let side = (reference.width * 0.775).rounded()
        let inset = (reference.width - side) / 2
        return CGRect(x: slot.minX + inset, y: slot.maxY - 11 - side,
                      width: slot.width - 2 * inset, height: side)
    }

    private func layout() {
        let items = DockScanner.items()
        let (slots, reference) = DockScanner.slots(in: items)
        let screen = NSScreen.screens.first?.frame ?? .zero
        // A hidden Dock reports its items below the bottom of the screen.
        let rects: [CGRect] = reference.map { ref in
            slots.map { widgetRect(slot: $0, reference: ref) }.filter { $0.maxY <= screen.height + 1 }
        } ?? []
        if debug { drawDebug(items) }
        guard rects != lastLayout else { return }
        lastLayout = rects

        while panels.count > rects.count { panels.removeLast().orderOut(nil) }
        let kinds = self.kinds
        for (i, rect) in rects.enumerated() {
            let kind = kinds.isEmpty ? WidgetKind.clock : kinds[i % kinds.count]
            let frame = appKit(rect)
            if i >= panels.count { panels.append(makePanel()) }
            let panel = panels[i]
            let s = frame.height / 48
            let view: AnyView = switch kind {
            case .clock: AnyView(ClockWidget(stats: stats, s: s))
            case .system: AnyView(SystemWidget(stats: stats, s: s))
            case .nowplaying: AnyView(NowPlayingWidget(np: nowPlaying, s: s))
            case .weather: AnyView(WeatherWidget(w: weather, s: s))
            }
            // Left click opens the related app; buttons inside a widget (play/pause) take precedence.
            let host = ClickHost(rootView: AnyView(view.contentShape(Rectangle()).onTapGesture { [weak self] in self?.openApp(for: kind) }))
            host.menuProvider = { [weak self] in self?.menu(for: kind) ?? NSMenu() }
            panel.contentView = host
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
        }
    }

    private func makePanel() -> NSPanel {
        let p = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        return p
    }

    private func menu(for kind: WidgetKind) -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: stats.now.formatted(date: .complete, time: .shortened), action: nil, keyEquivalent: "")
        m.addItem(.separator())
        if kind == .nowplaying, nowPlaying.player != nil {
            m.addItem(ClosureMenuItem(nowPlaying.playing ? "Pause" : "Play") { [weak self] in self?.nowPlaying.send("playpause") })
            m.addItem(ClosureMenuItem("Next Track") { [weak self] in self?.nowPlaying.send("next track") })
            m.addItem(ClosureMenuItem("Previous Track") { [weak self] in self?.nowPlaying.send("previous track") })
            m.addItem(.separator())
        }
        m.addItem(ClosureMenuItem("Open \(kind == .nowplaying ? nowPlaying.player?.rawValue ?? "Music" : kind.title)") { [weak self] in self?.openApp(for: kind) })
        m.addItem(ClosureMenuItem("Quit Dock Overlay") { NSApp.terminate(nil) })
        return m
    }

    private func drawDebug(_ items: [DockItem]) {
        debugPanels.forEach { $0.orderOut(nil) }
        debugPanels = items.map { item in
            let p = makePanel()
            p.ignoresMouseEvents = true
            p.contentView = NSHostingView(rootView: Rectangle().strokeBorder(item.subrole == "AXSpacerDockItem" ? .yellow : .red, lineWidth: 1))
            p.setFrame(appKit(item.frame), display: true)
            p.orderFrontRegardless()
            return p
        }
    }

    private func openApp(for kind: WidgetKind) {
        switch kind {
        case .clock: Self.open("com.apple.iCal")
        case .system: Self.open("com.apple.ActivityMonitor")
        case .nowplaying: Self.open(nowPlaying.player?.bundleID ?? "com.apple.Music")
        case .weather: Self.open("com.apple.weather")
        }
    }

    static func open(_ id: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}

final class ClosureMenuItem: NSMenuItem {
    private var handler: () -> Void = {}
    convenience init(_ title: String, _ handler: @escaping () -> Void) {
        self.init(title: title, action: #selector(fire), keyEquivalent: "")
        self.handler = handler
        target = self
    }
    @objc private func fire() { handler() }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = Overlay()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
