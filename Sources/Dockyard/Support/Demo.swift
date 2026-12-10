// `Dockyard --demo`: every card filled with made-up data, for screenshots and demos.
// It reads none of your accounts, Reminders or music, saves nothing, and leaves Apple's
// Dock and other apps' windows alone. Battery and the app icons are real.
import AppKit
import SwiftUI

extension Demo {
    /// A tidy bar: common apps, every card, no unpinned running apps.
    static var config: DockConfig {
        var c = DockConfig()
        c.pinnedApps = DockConfig.defaultPinned
        c.widgets = [.weather, .nowplaying, .habits, .reminders, .github, .screentime, .folder].map { WidgetEntry(kind: $0, enabled: true) }
        c.showRunningApps = false
        c.hideSystemDock = false
        c.autohide = false
        c.keepWindowsAboveBar = false
        c.weatherCity = "Lisbon"
        return c
    }

    @MainActor
    static func fill() {
        let cards = Cards.shared
        var rng = SeededRandom(seed: 7)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let dayFormat = DateFormatter()
        dayFormat.dateFormat = "yyyy-MM-dd"

        // Weather: a warm, partly cloudy afternoon.
        let w = cards.weather
        w.city = "Lisbon"
        w.temp = 22
        w.feelsLike = 21
        w.sky = .partly
        w.isDay = true
        w.wind = 14
        w.humidity = 55
        let skies: [Sky] = [.partly, .clear, .clear, .cloudy, .rain, .partly]
        w.days = skies.enumerated().map { i, sky in
            let date = calendar.date(byAdding: .day, value: i, to: today)!
            return Weather.Day(id: dayFormat.string(from: date), date: date, sky: sky,
                               high: [24, 26, 27, 23, 19, 22][i], low: [15, 16, 17, 15, 13, 14][i])
        }
        w.error = nil

        // Now Playing: an invented track with generated artwork.
        let np = cards.nowPlaying
        np.running = true
        np.playing = true
        np.title = "Low Tide"
        np.artist = "The Quiet Coast"
        np.duration = 214
        np.position = 83
        np.artwork = artwork()
        np.tint = Color(red: 0.95, green: 0.55, blue: 0.35)
        np.error = nil

        // Habits: five habits, mostly kept over the past year.
        let habits: [Habits.Habit] = [
            .init(id: "read", name: "Read 20 pages", color: Color(red: 0.35, green: 0.6, blue: 1), goal: 1, unit: "", value: 1),
            .init(id: "run", name: "Morning run", color: Color(red: 1, green: 0.55, blue: 0.25), goal: 1, unit: "", value: 1),
            .init(id: "water", name: "Drink water", color: Color(red: 0.3, green: 0.8, blue: 0.85), goal: 8, unit: "glasses", value: 5),
            .init(id: "meditate", name: "Meditate", color: Color(red: 0.7, green: 0.5, blue: 1), goal: 1, unit: "", value: 1),
            .init(id: "spanish", name: "Spanish lesson", color: Color(red: 0.35, green: 0.8, blue: 0.45), goal: 1, unit: "", value: 0),
        ]
        var history: [String: [Int: Double]] = [:]
        for date in Habits.lastDays(Habits.weeks * 7) {
            let stamp = Habits.stamp(date)
            for h in habits {
                let kept = rng.next() < (h.id == "spanish" ? 0.55 : 0.8)
                history[h.id, default: [:]][stamp] = kept ? h.goal : (h.goal > 1 ? Double(Int(rng.next() * h.goal)) : 0)
            }
        }
        let todayStamp = Habits.todayStamp
        for h in habits { history[h.id, default: [:]][todayStamp] = h.value }
        cards.habits.loadDemo(habits, history: history)

        // TickTick tasks: one overdue, one with a time today, one all-day today, two undated.
        let cal = Calendar.current, midnight = cal.startOfDay(for: Date())
        cards.tasks.loadDemo([
            TickTickTask(id: "t1", projectId: "demo", title: "Renew passport", due: cal.date(byAdding: .day, value: -2, to: midnight)!, allDay: true),
            TickTickTask(id: "t2", projectId: "demo", title: "Gym", due: midnight, allDay: true),
            TickTickTask(id: "t3", projectId: "demo", title: "Call the dentist", due: cal.date(byAdding: .hour, value: 16, to: midnight)!, allDay: false),
            TickTickTask(id: "t4", projectId: "demo", title: "Plan the trip to Lisbon", due: nil, priority: 5),
            TickTickTask(id: "t5", projectId: "demo", title: "Read chapter 4", due: nil, priority: 1),
        ])

        // Reminders: two due today, one overdue, more later this month.
        let r = cards.reminders
        func item(_ id: String, _ title: String, _ days: Int, _ hour: Int, _ color: Color) -> RemindersStore.Item {
            let day = calendar.date(byAdding: .day, value: days, to: today)!
            return .init(id: id, title: title, due: calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), color: color)
        }
        let blue = Color(red: 0.25, green: 0.55, blue: 1), orange = Color(red: 1, green: 0.6, blue: 0.2)
        r.items = [
            item("r1", "Renew passport photos", -1, 10, orange),
            item("r2", "Call the dentist", 0, 11, blue),
            item("r3", "Pick up dry cleaning", 0, 17, blue),
        ]
        var byDay: [Date: [RemindersStore.Item]] = [:]
        for it in r.items { byDay[calendar.startOfDay(for: it.due!), default: []].append(it) }
        for (i, (title, days)) in [("Book train tickets", 3), ("Team offsite", 6), ("Pay rent", 9), ("Plant herbs", 12)].enumerated() {
            let it = item("m\(i)", title, days, 9, i % 2 == 0 ? blue : orange)
            byDay[calendar.startOfDay(for: it.due!), default: []].append(it)
        }
        r.byDay = byDay
        r.error = nil

        // GitHub: a year of contributions, busier on weekdays.
        let g = cards.github
        g.login = "dockyard"
        g.days = (0..<371).reversed().map { back in
            let date = calendar.date(byAdding: .day, value: -back, to: today)!
            let weekend = calendar.isDateInWeekend(date)
            let count = back < 12 || rng.next() < (weekend ? 0.35 : 0.85) ? 1 + Int(rng.next() * (weekend ? 4 : 11)) : 0
            let level = count == 0 ? 0 : min(4, 1 + count / 3)
            return GitHub.Day(date: dayFormat.string(from: date), count: back == 0 ? 6 : count, level: back == 0 ? 2 : level)
        }
        g.notifications = 3
        g.error = nil

        // Screen time: a normal working day so far.
        cards.screenTime.seconds = [
            "com.microsoft.VSCode": 2 * 3600 + 14 * 60,
            "com.google.Chrome": 1 * 3600 + 32 * 60,
            "com.apple.Safari": 41 * 60,
            "com.spotify.client": 26 * 60,
            "com.apple.Terminal": 18 * 60,
            "com.apple.finder": 7 * 60,
        ]
    }

    /// Album art: a sunset over the sea, drawn in code.
    private static func artwork() -> NSImage {
        let size = NSSize(width: 300, height: 300)
        return NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: [NSColor(calibratedRed: 0.98, green: 0.62, blue: 0.38, alpha: 1),
                                NSColor(calibratedRed: 0.86, green: 0.36, blue: 0.47, alpha: 1),
                                NSColor(calibratedRed: 0.33, green: 0.22, blue: 0.5, alpha: 1)])?.draw(in: rect, angle: -90)
            NSColor(calibratedRed: 1, green: 0.88, blue: 0.6, alpha: 0.95).setFill()
            NSBezierPath(ovalIn: NSRect(x: 95, y: 105, width: 110, height: 110)).fill()
            NSColor(calibratedRed: 0.16, green: 0.2, blue: 0.38, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: 300, height: 128)).fill()
            NSColor(calibratedRed: 1, green: 0.8, blue: 0.55, alpha: 0.5).setFill()
            for (y, w) in [(112.0, 120.0), (96.0, 90.0), (80.0, 60.0), (64.0, 34.0)] {
                NSBezierPath(roundedRect: NSRect(x: 150 - w / 2, y: y, width: w, height: 4), xRadius: 2, yRadius: 2).fill()
            }
            return true
        }
    }
}

/// Same numbers every run, so screenshots don't change between builds.
private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}
