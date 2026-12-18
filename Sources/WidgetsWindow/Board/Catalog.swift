// Every widget the app has, described in one place: its name, sizes, choices, data and view. The
// board, the gallery and the options form all read this, so a new widget is one more entry.
import SwiftUI

enum WidgetGroup: String, CaseIterable, Identifiable {
    case time = "Time", weather = "Weather & sky", music = "Music", health = "Health & sport", tasks = "Tasks & calendar"
    case mac = "Your Mac", code = "Code & work", money = "Money", news = "News & web", social = "Social & video", media = "Books, films & shows", travel = "Travel", games = "Games & sport scores", fun = "Photos & notes", studio = "Made in the studio"
    var id: String { rawValue }
}

/// One thing you can choose about a widget.
struct WidgetOption: Identifiable {
    enum Form {
        case choice([(value: String, title: String)])
        case toggle
        case text(prompt: String)
        case city
        case day
        case color
        case file(folders: Bool)
        /// Several, as bundle IDs.
        case apps
        /// A slider, in steps of ten.
        case percent(ClosedRange<Double>)
    }
    let id: String, title: String
    var form: Form
    var usual = ""
    var note: String?
    /// Only asked when another option has one of these values.
    var when: (id: String, values: [String])?

    static func choice(_ id: String, _ title: String, _ values: [(value: String, title: String)], usual: String? = nil, note: String? = nil) -> WidgetOption {
        WidgetOption(id: id, title: title, form: .choice(values), usual: usual ?? values.first?.value ?? "", note: note)
    }
    static func toggle(_ id: String, _ title: String, on: Bool = false) -> WidgetOption { WidgetOption(id: id, title: title, form: .toggle, usual: on ? "1" : "0") }
    static func text(_ id: String, _ title: String, _ prompt: String = "", usual: String = "", note: String? = nil) -> WidgetOption {
        WidgetOption(id: id, title: title, form: .text(prompt: prompt), usual: usual, note: note)
    }
    func only(_ id: String, _ values: String...) -> WidgetOption { var o = self; o.when = (id, values); return o }

    /// Whether it matters, with what's chosen in the one it depends on, and in the one that depends on.
    func asked(_ chosen: Options, among all: [WidgetOption]) -> Bool {
        guard let w = when else { return true }
        return w.values.contains(chosen[w.id]) && (all.first { $0.id == w.id && $0.id != id }?.asked(chosen, among: all) ?? true)
    }
}

/// A widget's choices, with the usual value for everything that wasn't changed.
struct Options: Equatable {
    var chosen: [String: String]
    private var usual: [String: String]

    init(_ chosen: [String: String], _ options: [WidgetOption]) {
        self.chosen = chosen
        usual = Dictionary(options.map { ($0.id, $0.usual) }, uniquingKeysWith: { a, _ in a })
    }
    subscript(_ id: String) -> String { chosen[id] ?? usual[id] ?? "" }
    func on(_ id: String) -> Bool { self[id] == "1" }
    func number(_ id: String) -> Double? { Double(self[id].replacingOccurrences(of: ",", with: ".")) }
    /// "btc, eth" → ["btc", "eth"]
    func list(_ id: String) -> [String] {
        self[id].split(whereSeparator: { ",;\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

/// What a widget's view gets to work with.
@MainActor
struct WidgetContext {
    let id: String
    let options: Options
    let at: GridRect
    let stores: Stores
    var feeds: Feeds { stores.feeds }
    /// Changes one of the widget's own choices, from the widget itself.
    var change: (String, String) -> Void = { _, _ in }
}

enum TileShape { case card, circle, sky, cover, page }

struct WidgetSpec: Identifiable {
    typealias Size = (w: Int, h: Int)
    let id: String, title: String, symbol: String
    let group: WidgetGroup
    let about: String
    var size: Size
    var least: Size
    var most: Size
    var options: [WidgetOption] = []
    /// Grows and shrinks as a whole. Lists keep their text size and show more rows instead.
    var scales = true
    /// The least its text shrinks to in a small box, next to its usual size.
    var readable: CGFloat = 0.8
    var shape = TileShape.card
    /// Other words to find it by: the apps it works with.
    var keywords = ""
    /// The accounts it needs with these choices.
    var services: @MainActor (Options) -> [Service] = { _ in [] }
    /// What it fetches or listens to while it's on the open page.
    var sources: @MainActor (WidgetContext) -> [Source] = { _ in [] }
    var view: @MainActor (WidgetContext) -> AnyView

    init<V: View>(_ id: String, _ title: String, _ symbol: String, _ group: WidgetGroup, _ about: String,
                  size: Size, least: Size? = nil, most: Size? = nil, scales: Bool = true, readable: CGFloat = 0.8, shape: TileShape = .card, keywords: String = "", options: [WidgetOption] = [],
                  services: @escaping @MainActor (Options) -> [Service] = { _ in [] },
                  sources: @escaping @MainActor (WidgetContext) -> [Source] = { _ in [] },
                  @ViewBuilder view: @escaping @MainActor (WidgetContext) -> V) {
        self.id = id; self.title = title; self.symbol = symbol; self.group = group; self.about = about
        self.size = size
        self.least = least ?? size
        self.most = most ?? (min(BoardGrid.columns, size.w * 2), min(BoardGrid.rows, size.h * 2))
        self.scales = scales; self.readable = readable; self.shape = shape; self.options = options; self.sources = sources
        self.keywords = keywords; self.services = services
        self.view = { AnyView(view($0)) }
    }

    func clamped(_ w: Int, _ h: Int) -> Size { (min(most.w, max(least.w, w)), min(most.h, max(least.h, h))) }
}

@MainActor
enum Catalog {
    static let all: [WidgetSpec] = classic + timeWidgets + macWidgets + webWidgets + musicWidgets + healthWidgets + accountWidgets + deskWidgets + mediaWidgets + socialWidgets + tradeWidgets + workWidgets + travelWidgets
    private static let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    static func spec(_ kind: String) -> WidgetSpec? {
        guard kind.hasPrefix("studio:") else { return byID[kind] }
        return Designs.shared.get(String(kind.dropFirst(7))).map(spec)
    }

    /// A design from the studio as a widget like any other.
    static func spec(_ d: Design) -> WidgetSpec {
        let options = d.settings.map { s in
            WidgetOption(id: "my." + s.name, title: s.title, form: s.form == "toggle" ? .toggle : s.form == "day" ? .day : .text(prompt: s.usual), usual: s.usual)
        }
        return WidgetSpec(d.kind, d.name, d.symbol, .studio, "Made in the studio", size: (d.w, d.h), least: (max(1, d.w / 2), max(1, d.h / 2)), options: options,
                          sources: { c in StudioData.sources(d.names, c.stores) + (d.commands.isEmpty ? [] : [CommandRunner.of(d)]) }) { StudioTile(id: d.id, context: $0) }
    }

    static let player = WidgetOption.choice("from", "Player", [("auto", "Spotify or Apple Music, whichever plays")] + Player.allCases.map { ($0.rawValue, $0.name) },
                                            note: "Last.fm and ListenBrainz show what you play in Tidal, Deezer, YouTube Music and others.")
    static let playerAccount: @MainActor (Options) -> [Service] = { Player(rawValue: $0["from"])?.service.map { [$0] } ?? [] }
    static let ears: @MainActor (WidgetContext) -> [Source] = { c in Stores.players(c.options["from"]).map { c.stores.source($0) } }

    static func healthApp(_ apps: [HealthApp] = HealthApp.allCases) -> WidgetOption {
        .choice("from", "From", apps.map { ($0.rawValue, $0.title) }, note: "Garmin, Suunto, COROS and Wahoo come through Intervals.icu, which is free.")
    }
    static let healthAccount: @MainActor (Options) -> [Service] = { Service(rawValue: $0["from"]).map { [$0] } ?? [] }
    static let healthSource: @MainActor (WidgetContext) -> [Source] = { c in HealthApp(c.options) == .polar ? [c.stores.polarSource] : [c.feeds.get(HealthFeed.self, c.options["from"])] }

    /// The widgets from version 1.0.
    static let classic: [WidgetSpec] = [
        WidgetSpec("weather", "Weather", "cloud.sun.fill", .weather, "The sky outside, and the days ahead", size: (5, 4), least: (4, 3), most: (9, 7), shape: .sky,
                   options: [WidgetOption(id: "city", title: "City", form: .city)],
                   sources: { [$0.stores.weather(in: $0.options["city"])] }) { WeatherTile(w: $0.stores.weather(in: $0.options["city"])) },
        WidgetSpec("clock", "Clock", "clock.fill", .time, "Sixty marks that light up as the minute passes", size: (3, 3), least: (2, 2), most: (6, 6), shape: .circle) { _ in ClockTile() },
        WidgetSpec("music", "Music", "music.note", .music, "What's playing, with a cover that moves to the bass", size: (4, 3), least: (3, 2), most: (8, 6), shape: .cover,
                   keywords: "spotify apple music last.fm listenbrainz tidal deezer", options: [player], services: playerAccount, sources: ears) { c in
            PlayerPick(players: Stores.players(c.options["from"]).map(c.stores.player)) { MusicTile(np: $0) }
        },
        WidgetSpec("health", "Health", "heart.fill", .health, "Last night's sleep, heart rate, workouts and steps", size: (2, 8), least: (2, 8), most: (4, 12),
                   keywords: "polar strava garmin oura whoop apple health suunto coros wahoo fitness", options: [healthApp()],
                   services: healthAccount, sources: healthSource) { c in
            if let app = HealthApp(c.options), app != .polar { HealthTile(feed: c.feeds.get(HealthFeed.self, app.rawValue)) } else { PolarTile(polar: c.stores.polar) }
        },
        WidgetSpec("tasks", "Tasks", "checklist", .tasks, "Today's tasks: tick them off or add one", size: (4, 5), least: (3, 3), most: (7, 12), scales: false,
                   keywords: "ticktick todoist linear asana clickup github gitlab jira notion things omnifocus issues reminders to do",
                   options: [.choice("from", "From", TaskApp.allCases.map { ($0.rawValue, $0.name) })],
                   services: { TaskApp($0)?.service.map { [$0] } ?? [] },
                   sources: { TaskApp($0.options) == .ticktick ? [$0.stores.tasksSource] : [$0.feeds.get(TaskFeed.self, $0.options["from"])] }) { c in
            if let app = TaskApp(c.options), app != .ticktick { OtherTasks(feed: c.feeds.get(TaskFeed.self, app.rawValue), from: app) } else { TasksTile(tasks: c.stores.tasks) }
        },
        WidgetSpec("reminders", "Reminders", "list.bullet.rectangle.portrait.fill", .tasks, "Apple Reminders on a paper page you can turn", size: (3, 3), least: (2, 2), most: (6, 6), shape: .page,
                   sources: { [$0.stores.remindersSource] }) { RemindersTile(r: $0.stores.reminders) },
        WidgetSpec("habits", "Habits", "square.grid.3x3.fill", .tasks, "Your TickTick habits over the last seven days", size: (5, 2), least: (4, 2), most: (10, 4),
                   services: { _ in [.ticktick] }, sources: { [$0.stores.habitsSource] }) { HabitsTile(h: $0.stores.habits) },
        WidgetSpec("github", "GitHub", "chevron.left.forwardslash.chevron.right", .code, "Your contribution graph", size: (3, 2), least: (3, 2), most: (9, 4),
                   services: { _ in [.github] }, sources: { [$0.stores.githubSource] }) { GitHubTile(gh: $0.stores.github) },
        WidgetSpec("screentime", "Screen time", "hourglass", .mac, "Today's time at the Mac, and in which apps", size: (2, 2), most: (5, 5)) { ScreenTimeTile(st: $0.stores.screenTime) },
        WidgetSpec("battery", "Battery", "battery.75percent", .mac, "The charge as a liquid that sways", size: (3, 2), least: (2, 1), most: (6, 4), readable: 0.6,
                   sources: { [$0.stores.batterySource] }) { BatteryTile(battery: Demo.isOn || $0.feeds.sample ? .sample : .shared) },
        WidgetSpec("claude", "Claude", "sparkle", .code, "How much of your Claude limits is used", size: (4, 1), most: (8, 2),
                   sources: { [$0.stores.claudeSource] }) { ClaudeTile(usage: $0.stores.claude) },
    ]
}

extension BoardItem {
    @MainActor var spec: WidgetSpec? { Catalog.spec(kind) }
}
