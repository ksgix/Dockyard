import Combine
import Foundation

/// How versions up to 1.0 kept the board. Still written, so going back to one finds its widgets.
struct BoardEntry: Codable, Equatable {
    var kind: String
    var enabled: Bool
    static let kinds = BoardGrid.listed.map(\.kind)
}

struct Config: Codable, Equatable {
    var board = BoardEntry.kinds.map { BoardEntry(kind: $0, enabled: true) }
    var pages = [BoardPage(id: "first", items: BoardGrid.fromList(BoardEntry.kinds))]
    /// The page that was open last.
    var page = 0
    /// What's filled in for the accounts, except secrets: those are in the Keychain.
    var accounts: [String: String] = [:]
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
    /// How dark it gets behind the widgets, 0...1.
    var dim = 0.22
    /// How large the widgets may get, compared to filling the screen.
    var zoom = 1.0
    /// Widgets lean under the pointer.
    var tilt = true
    /// How they appear: focus, rise, pop or fade.
    var opening = "focus"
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

        for (k, v) in saved where k != "board" && k != "pages" { base[k] = v }
        // Read by themselves: one that can't be read mustn't take every other setting with it.
        func part<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            guard let v = saved[key], let d = try? JSONSerialization.data(withJSONObject: v, options: .fragmentsAllowed) else { return nil }
            return try? JSONDecoder().decode(T.self, from: d)
        }
        guard
            let merged = try? JSONSerialization.data(withJSONObject: base),
            var cfg = try? JSONDecoder().decode(Config.self, from: merged)
        else { return defaults }

        if let list = part([BoardEntry].self, "board") { cfg.board = list }
        if let pages = part([BoardPage].self, "pages"), !pages.isEmpty {
            cfg.pages = pages
        } else {
            // From 1.0 or the bar: the widgets that were on, where they were. One that the old list
            // doesn't know was new in a later 1.0 and goes after the one before it in the usual order.
            var list = cfg.board.filter { BoardEntry.kinds.contains($0.kind) }
            for (i, kind) in BoardEntry.kinds.enumerated() where !list.contains(where: { $0.kind == kind }) {
                let before = i > 0 ? list.firstIndex { $0.kind == BoardEntry.kinds[i - 1] } : nil
                list.insert(BoardEntry(kind: kind, enabled: true), at: before.map { $0 + 1 } ?? 0)
            }
            cfg.pages = [BoardPage(id: "first", items: BoardGrid.fromList(list.filter(\.enabled).map(\.kind)))]
        }
        cfg.page = min(max(0, cfg.page), cfg.pages.count - 1)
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
        var config = config
        let used = Set(config.pages.flatMap(\.items).map { $0.kind == "health" ? "polar" : $0.kind })
        config.board = BoardEntry.kinds.map { BoardEntry(kind: $0, enabled: used.contains($0)) }
        guard let data = try? encoder.encode(config) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    /// The items on the page that's open, or would be.
    var items: [BoardItem] { config.pages.indices.contains(config.page) ? config.pages[config.page].items : [] }

    func change(_ id: String, _ option: String, to value: String) {
        for p in config.pages.indices {
            guard let i = config.pages[p].items.firstIndex(where: { $0.id == id }) else { continue }
            config.pages[p].items[i].options[option] = value
        }
    }
}
