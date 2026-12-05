import Foundation
import Combine

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case spotify, weather, claude, github, ticktick, reminders, servers, system
    case clock, pomodoro, notes, clipboard, downloads, trash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .spotify: "Spotify"
        case .weather: "Weather"
        case .claude: "Claude Usage"
        case .github: "GitHub"
        case .ticktick: "TickTick"
        case .reminders: "Reminders"
        case .servers: "Servers"
        case .system: "System Monitor"
        case .clock: "Clock & Calendar"
        case .pomodoro: "Focus Timer"
        case .notes: "Quick Note"
        case .clipboard: "Clipboard History"
        case .downloads: "Downloads"
        case .trash: "Trash"
        }
    }

    var symbol: String {
        switch self {
        case .spotify: "music.note"
        case .weather: "cloud.sun.fill"
        case .claude: "sparkle"
        case .github: "arrow.triangle.pull"
        case .ticktick: "checkmark.circle.fill"
        case .reminders: "checklist"
        case .servers: "server.rack"
        case .system: "cpu"
        case .clock: "calendar"
        case .pomodoro: "timer"
        case .notes: "note.text"
        case .clipboard: "doc.on.clipboard"
        case .downloads: "arrow.down.circle"
        case .trash: "trash"
        }
    }

    var defaultEnabled: Bool {
        switch self {
        case .pomodoro, .notes, .clipboard: false
        default: true
        }
    }
}

struct WidgetEntry: Codable, Equatable, Identifiable {
    var kind: WidgetKind
    var enabled: Bool
    var id: String { kind.rawValue }
}

struct ServerTarget: Codable, Equatable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// http(s)://… for an HTTP check, or tcp://host:port for a TCP port check.
    var url: String
}

struct DockConfig: Codable, Equatable {
    var pinnedApps: [String] = DockConfig.defaultPinned
    var widgets: [WidgetEntry] = WidgetKind.allCases.map { WidgetEntry(kind: $0, enabled: $0.defaultEnabled) }
    var iconSize: Double = 48
    var autohide = false
    var showRunningApps = true
    var hideSystemDock = false

    var weatherCity = ""
    var weatherLat: Double?
    var weatherLon: Double?
    var useFahrenheit = false

    var servers: [ServerTarget] = []
    var claudeBlockTokenLimit = 0
    var tickTickClientID = ""
    var pomodoroMinutes = 25
    var breakMinutes = 5

    static let defaultPinned = [
        "com.apple.finder",
        "com.apple.Safari",
        "com.google.Chrome",
        "com.anthropic.claudefordesktop",
        "com.spotify.client",
        "com.TickTick.task.mac",
        "com.microsoft.VSCode",
        "com.apple.Terminal",
        "com.apple.systempreferences",
    ]

    /// Decodes saved JSON on top of the defaults, so new settings added in later
    /// versions don't wipe the user's existing config.
    static func load(from data: Data) -> DockConfig {
        let defaults = DockConfig()
        guard
            let defaultData = try? JSONEncoder().encode(defaults),
            var base = try? JSONSerialization.jsonObject(with: defaultData) as? [String: Any],
            let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return defaults }

        for (k, v) in saved { base[k] = v }
        if var widgets = base["widgets"] as? [[String: Any]] {
            widgets.removeAll { WidgetKind(rawValue: $0["kind"] as? String ?? "") == nil }
            base["widgets"] = widgets
        }

        guard
            let merged = try? JSONSerialization.data(withJSONObject: base),
            var cfg = try? JSONDecoder().decode(DockConfig.self, from: merged)
        else { return defaults }

        for kind in WidgetKind.allCases where !cfg.widgets.contains(where: { $0.kind == kind }) {
            cfg.widgets.append(WidgetEntry(kind: kind, enabled: false))
        }
        return cfg
    }
}

@MainActor
final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()

    @Published var config: DockConfig {
        didSet { if config != oldValue { scheduleSave() } }
    }
    let isFirstLaunch: Bool

    static let directory: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dockyard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private let fileURL = ConfigStore.directory.appendingPathComponent("config.json")
    private var saveWork: DispatchWorkItem?

    private init() {
        if let data = try? Data(contentsOf: fileURL) {
            config = DockConfig.load(from: data)
            isFirstLaunch = false
        } else {
            config = DockConfig()
            isFirstLaunch = true
            saveNow()
        }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.saveNow() }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func saveNow() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(config) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func isEnabled(_ kind: WidgetKind) -> Bool {
        config.widgets.first { $0.kind == kind }?.enabled ?? false
    }
}
