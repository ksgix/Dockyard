// Every widget's data. It stays in memory while the window is closed, so the last known
// state shows at once when you open it; fetching and listening happen only while it's open.
import AppKit
import SwiftUI

/// Lets the older stores be switched on and off like feeds.
@MainActor
final class Hook: Source {
    private let onOpen: () -> Void, onSecond: () -> Void, onReload: () -> Void, onClose: () -> Void
    init(open: @escaping () -> Void = {}, second: @escaping () -> Void = {}, reload: @escaping () -> Void = {}, close: @escaping () -> Void = {}) {
        onOpen = open; onSecond = second; onReload = reload; onClose = close
    }
    func opened() { onOpen() }
    func second() { onSecond() }
    func reload() { onReload() }
    func closed() { onClose() }
}

@MainActor
final class Stores {
    static let shared = Stores(sample: Demo.isOn)
    /// Made-up data for the gallery. It never fetches or listens.
    static let sample: Stores = { let s = Stores(sample: true); Demo.fill(s); return s }()

    let nowPlaying = NowPlaying()
    let weather = Weather()
    let github = GitHub()
    let habits = Habits()
    let tasks = TickTickTasks()
    let polar = Polar()
    let reminders = RemindersStore()
    let screenTime = ScreenTime()
    let claude = ClaudeUsage()
    let feeds: Feeds
    let mac: MacStats
    let agenda: Agenda

    private var players: [Player: NowPlaying] = [:]
    private var ears: [Player: Hook] = [:]
    func player(_ p: Player) -> NowPlaying {
        if p == .spotify { return nowPlaying }
        if let n = players[p] { return n }
        let n = NowPlaying(p)
        if feeds.sample { Demo.fill(n) }
        players[p] = n
        return n
    }
    func source(_ p: Player) -> Hook {
        if let h = ears[p] { return h }
        let n = player(p), h = Hook(open: { n.start() }, second: { n.tick() }, reload: { n.poll() }, close: { n.stop() })
        ears[p] = h
        return h
    }
    var musicSource: Hook { source(.spotify) }
    /// A widget's choice of player. "auto" follows both apps on this Mac.
    static func players(_ choice: String) -> [Player] { Player(rawValue: choice).map { [$0] } ?? [.spotify, .apple] }
    private var cities: [String: Weather] = [:]
    /// The weather in a widget's own city, or in the one from Settings.
    func weather(in city: String) -> Weather {
        guard let own = City(city) else { return weather }
        if let w = cities[city] { return w }
        let w = Weather(own: own)
        if feeds.sample { Demo.fill(w); w.city = own.name }
        cities[city] = w
        return w
    }

    private(set) lazy var githubSource = Hook(second: { [github] in github.tick() }, reload: { [github] in github.refresh() })
    private(set) lazy var habitsSource = Hook(open: { [habits] in habits.tick(maxAge: 30) }, second: { [habits] in habits.tick() }, reload: { [habits] in habits.refresh() })
    private(set) lazy var tasksSource = Hook(open: { [tasks] in tasks.tick(maxAge: 30) }, second: { [tasks] in tasks.tick() }, reload: { [tasks] in tasks.refresh() })
    private(set) lazy var polarSource = Hook(open: { [polar] in polar.tick(maxAge: 2 * 60) }, second: { [polar] in polar.tick() }, reload: { [polar] in polar.refresh() })
    private(set) lazy var remindersSource = Hook(open: { [reminders] in reminders.refresh() }, second: { [reminders] in reminders.tick() }, reload: { [reminders] in reminders.refresh() })
    private(set) lazy var claudeSource = Hook(second: { [claude] in claude.tick() }, reload: { [claude] in claude.refresh() })
    private(set) lazy var batterySource = Hook(open: { Battery.shared.start() }, second: { Battery.shared.tick() }, reload: { Battery.shared.read() }, close: { Battery.shared.stop() })

    private(set) var active = false
    private var awake: [Source] = []
    private var timer: Timer?
    private var filled = false

    init(sample: Bool) {
        feeds = Feeds(sample: sample)
        mac = sample ? MacStats(sample: true) : .shared
        agenda = Agenda(sample: sample)
    }

    /// Wakes what these widgets need, and lets go of what they don't.
    func activate(_ items: [BoardItem]) {
        active = true
        if Demo.isOn, !filled { filled = true; Demo.fill(self) }
        var needed: [Source] = []
        for item in items {
            guard let spec = item.spec else { continue }
            for s in spec.sources(WidgetContext(id: item.id, options: Options(item.options, spec.options), at: item.at, stores: self))
            where !needed.contains(where: { $0 === s }) { needed.append(s) }
        }
        // The battery isn't made up, not even for a demo.
        if Demo.isOn { needed = needed.filter { $0 === batterySource } }
        let before = awake
        awake = needed
        for s in before where !needed.contains(where: { $0 === s }) { s.closed() }
        for s in needed where !before.contains(where: { $0 === s }) { s.opened(); s.second() }
        guard timer == nil, !Demo.isOn else { return }
        let t = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { Stores.shared.awake.forEach { $0.second() } }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func deactivate() {
        active = false
        timer?.invalidate()
        timer = nil
        let before = awake
        awake = []
        before.forEach { $0.closed() }
    }

    /// Reads everything again now, whatever its age.
    func refresh() {
        guard active else { return }
        awake.forEach { $0.reload() }
        screenTime.tick()
    }
}

enum Apps {
    /// Opens an app and puts the widgets away.
    @MainActor static func open(_ bundleID: String) {
        Board.shared.close()
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    /// Addresses come from feeds too, so only web pages and System Settings open, unless it's one you wrote.
    @MainActor static func open(url: String, yours: Bool = false) {
        guard yours || ["http", "https", "x-apple.systempreferences"].contains(URL(string: url)?.scheme?.lowercased()) else { return }
        Board.shared.close()
        Links.open(url)
    }

    @MainActor private static var icons: [String: NSImage] = [:]

    @MainActor static func icon(_ bundleID: String) -> NSImage? {
        if let cached = icons[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = image
        return image
    }

    static func name(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

extension Int {
    /// 7_384 s → "2h 3m"
    var durationText: String {
        if self < 60 { return "<1m" }
        let h = self / 3600, m = (self % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}
