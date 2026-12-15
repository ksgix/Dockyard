import Combine
import Foundation

struct BoardEntry: Codable, Equatable, Identifiable {
    var kind: BoardKind
    var enabled: Bool
    var id: String { kind.rawValue }
}

struct Config: Codable, Equatable {
    /// The widgets in packing order.
    var board = BoardKind.allCases.map { BoardEntry(kind: $0, enabled: true) }
    var shortcut = Shortcut.standard

    var weatherCity = ""
    var weatherLat: Double?
    var weatherLon: Double?
    var useFahrenheit = false

    /// Public contribution graph to show when no GitHub token is saved.
    var githubUser = ""
    var tickTickClientID = ""
    var polarClientID = ""
    /// Covers in the Music widget move while music plays.
    var movingCovers = true
    /// Daily screen time goal in hours.
    var screenTimeGoalHours = 4.0

    /// Decodes saved JSON on top of the defaults, so new settings added in later
    /// versions don't wipe the user's existing config. Keys it doesn't know are ignored.
    static func load(from data: Data) -> Config {
        let defaults = Config()
        guard
            let defaultData = try? JSONEncoder().encode(defaults),
            var base = try? JSONSerialization.jsonObject(with: defaultData) as? [String: Any],
            let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return defaults }

        for (k, v) in saved where k != "board" { base[k] = v }
        if let board = saved["board"] as? [[String: Any]] {
            base["board"] = board.filter { BoardKind(rawValue: $0["kind"] as? String ?? "") != nil }
        }
        guard
            let merged = try? JSONSerialization.data(withJSONObject: base),
            var cfg = try? JSONDecoder().decode(Config.self, from: merged)
        else { return defaults }

        // Widgets added in a later version start switched on, in their usual place: after
        // the widget that comes before them in the standard order.
        for (i, kind) in BoardKind.allCases.enumerated() where !cfg.board.contains(where: { $0.kind == kind }) {
            let before = i > 0 ? cfg.board.firstIndex { $0.kind == BoardKind.allCases[i - 1] } : nil
            cfg.board.insert(BoardEntry(kind: kind, enabled: true), at: before.map { $0 + 1 } ?? 0)
        }
        return cfg
    }
}

@MainActor
final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()

    @Published var config: Config {
        didSet { if config != oldValue { scheduleSave() } }
    }

    private let fileURL = Sandbox.dataDirectory.appendingPathComponent("widgets.json")
    private var saveWork: DispatchWorkItem?

    private init() {
        if Demo.isOn {
            config = Config()
            config.weatherCity = "Lisbon"
        } else if let data = try? Data(contentsOf: fileURL) {
            config = Config.load(from: data)
        } else {
            // The bar's settings have the same names for the city, GitHub user and so on.
            // Only read: going back to the bar version finds them as they were.
            let old = Sandbox.dataDirectory.appendingPathComponent("config.json")
            config = (try? Data(contentsOf: old)).map(Config.load) ?? Config()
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
        guard !Demo.isOn else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(config) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    var enabled: [BoardKind] { config.board.filter(\.enabled).map(\.kind) }
}
