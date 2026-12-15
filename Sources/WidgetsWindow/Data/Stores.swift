// Every widget's data. It stays in memory while the window is closed, so the last known
// state shows at once when you open it; fetching and listening happen only while it's open.
import AppKit
import SwiftUI

@MainActor
final class Stores {
    static let shared = Stores()

    let nowPlaying = NowPlaying()
    let weather = Weather()
    let github = GitHub()
    let habits = Habits()
    let tasks = TickTickTasks()
    let polar = Polar()
    let reminders = RemindersStore()
    let screenTime = ScreenTime()
    let claude = ClaudeUsage()
    private(set) var active = false
    private var timer: Timer?

    func activate() {
        guard !active else { return }
        active = true
        if uses(.battery) { Battery.shared.start() }
        guard !Demo.isOn else { Demo.fill(); return }
        if uses(.music) { nowPlaying.start() }
        if uses(.reminders) { reminders.refresh() }
        if uses(.habits) { habits.tick(maxAge: 30) }
        if uses(.tasks) { tasks.tick(maxAge: 30) }
        if uses(.polar) { polar.tick(maxAge: 2 * 60) }
        tick()
        let t = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { Stores.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func deactivate() {
        active = false
        timer?.invalidate()
        timer = nil
        nowPlaying.stop()
        Battery.shared.stop()
    }

    /// Reads everything again now, whatever its age.
    func refresh() {
        guard active else { return }
        for kind in ConfigStore.shared.enabled {
            switch kind {
            case .music: nowPlaying.poll()
            case .weather: weather.refresh()
            case .github: github.refresh()
            case .habits: habits.refresh()
            case .tasks: tasks.refresh()
            case .polar: polar.refresh()
            case .reminders: reminders.refresh()
            case .battery: Battery.shared.read()
            case .claude: claude.refresh()
            case .screentime: screenTime.tick()
            case .clock: break
            }
        }
    }

    private func uses(_ kind: BoardKind) -> Bool { ConfigStore.shared.enabled.contains(kind) }

    private func tick() {
        for kind in ConfigStore.shared.enabled {
            switch kind {
            case .music: nowPlaying.tick()
            case .weather: weather.tick()
            case .github: github.tick()
            case .habits: habits.tick()
            case .tasks: tasks.tick()
            case .polar: polar.tick()
            case .reminders: reminders.tick()
            case .battery: Battery.shared.tick()
            case .claude: claude.tick()
            case .screentime, .clock: break
            }
        }
    }
}

enum Apps {
    /// Opens an app and puts the widgets away.
    @MainActor static func open(_ bundleID: String) {
        Board.shared.close()
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    @MainActor static func open(url: String) {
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
