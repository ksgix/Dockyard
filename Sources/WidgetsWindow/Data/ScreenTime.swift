// Screen time for today, by app.
//
// macOS has no public API for its own Screen Time numbers, so Widgets Window keeps its
// own: whenever you switch apps, and every 30 s in between, it adds the time to the app
// you were in, as long as the screen is on and unlocked. Like Apple's, that includes
// reading and watching without touching the Mac; unlike Apple's, it's this Mac only.
// Time from before Widgets Window started comes from macOS's power log (ScreenLog), without
// apps. Totals are saved per day in
// ~/Library/Application Support/Dockyard/ScreenTime/screentime-YYYY-MM-DD.json.
import AppKit
import SwiftUI

@MainActor
final class ScreenTime: ObservableObject {
    @Published var seconds: [String: Int] = [:]   // bundle ID → seconds today
    private var day = ScreenTime.dayKey()
    private var lastTick = Date()
    private var lastSave = Date.distantPast

    var total: Int { seconds.values.reduce(0, +) }
    /// Time that belongs to no app we know of.
    static let other = "other"
    var top: [(id: String, seconds: Int)] { seconds.filter { $0.key != Self.other }.sorted { $0.value > $1.value }.map { ($0.key, $0.value) } }

    /// The app in front since the last tick.
    private var front = NSWorkspace.shared.frontmostApplication
    private var timer: Timer?

    private var watching: [NSObjectProtocol] = []
    var running: Bool { timer != nil }

    /// The only thing that runs while the window is closed, and only if a widget on one of your
    /// pages shows it.
    func start() {
        guard timer == nil, !Demo.isOn else { return }
        day = Self.dayKey()
        seconds = Self.load(day)
        lastTick = Date()
        front = NSWorkspace.shared.frontmostApplication
        let center = NSWorkspace.shared.notificationCenter
        watching.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                Stores.shared.screenTime.tick()
                Stores.shared.screenTime.front = app
            }
        })
        // Count up to the moment it sleeps, and not the sleep itself.
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            watching.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { Stores.shared.screenTime.tick(); Stores.shared.screenTime.save() }
            })
        }
        let t = Timer(timeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated { Stores.shared.screenTime.tick() }
        }
        t.tolerance = 10   // lets macOS group it with other wake-ups
        RunLoop.main.add(t, forMode: .common)
        timer = t
        fillGap()
    }

    /// The last widget with screen time was removed. What's missed meanwhile comes from macOS's
    /// power log, should it come back today.
    func stop() {
        guard running else { return }
        tick()
        save()
        timer?.invalidate()
        timer = nil
        watching.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        watching = []
    }

    /// Adds the time the screen was on today before Widgets Window was there to count it.
    private func fillGap() {
        let today = day
        Task.detached(priority: .utility) {
            let on = ScreenLog.secondsOnToday()
            await MainActor.run {
                let me = Stores.shared.screenTime
                me.tick()
                guard me.day == today, on - me.total >= 60 else { return }
                me.seconds[Self.other, default: 0] += on - me.total
                me.save()
            }
        }
    }

    func tick() {
        guard running else { return }
        let now = Date()
        let elapsed = now.timeIntervalSince(lastTick)
        guard elapsed >= 1 else { return }
        lastTick = now

        if Self.dayKey() != day {   // midnight: start a new day
            save()
            day = Self.dayKey()
            seconds = [:]
        }
        let locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
        if !locked, CGDisplayIsAsleep(CGMainDisplayID()) == 0 {
            // Background agents (permission prompts, menu bar helpers) aren't apps you use.
            let app = front.flatMap { $0.activationPolicy == .regular ? $0.bundleIdentifier : nil } ?? Self.other
            // After a sleep `elapsed` is huge; a timer tick is never more than about 40 s.
            seconds[app, default: 0] += Int(min(elapsed, 45).rounded())
        }
        if now.timeIntervalSince(lastSave) >= 60 { save() }
    }

    private static func dayKey() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: Date())
    }

    private static func url(_ day: String) -> URL {
        let dir = Sandbox.dataDirectory.appendingPathComponent("ScreenTime")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("screentime-\(day).json")
    }

    private static func load(_ day: String) -> [String: Int] {
        guard let data = try? Data(contentsOf: url(day)) else { return [:] }
        return (try? JSONDecoder().decode([String: Int].self, from: data)) ?? [:]
    }

    func save() {
        guard !Demo.isOn else { return }
        lastSave = Date()
        if let data = try? JSONEncoder().encode(seconds) { try? data.write(to: Self.url(day), options: .atomic) }
    }
}
