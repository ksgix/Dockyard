// `WidgetsWindow --demo`: every widget filled with made-up data, for screenshots and demos.
// It reads none of your accounts, Reminders or music and saves nothing. The app icons are real.
import AppKit
import SwiftUI

extension Demo {
    @MainActor
    static func fill(_ w: Weather) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let dayFormat = DateFormatter()
        dayFormat.dateFormat = "yyyy-MM-dd"
        // Weather: a warm, partly cloudy afternoon.
        w.city = "Lisbon"
        w.temp = 22
        w.feelsLike = 21
        w.sky = .partly
        // `--sky snow --night` shows another sky.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--sky"), i + 1 < args.count, let sky = Sky(rawValue: args[i + 1]) { w.sky = sky }
        w.isDay = !args.contains("--night")
        w.wind = 14
        w.humidity = 55
        let skies: [Sky] = [.partly, .clear, .clear, .cloudy, .rain, .partly]
        w.days = skies.enumerated().map { i, sky in
            let date = calendar.date(byAdding: .day, value: i, to: today)!
            return Weather.Day(id: dayFormat.string(from: date), date: date, sky: sky,
                               high: [24, 26, 27, 23, 19, 22][i], low: [15, 16, 17, 15, 13, 14][i])
        }
        w.error = nil
    }

    @MainActor
    static func fill(_ cards: Stores) {
        var rng = SeededRandom(seed: 7)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let dayFormat = DateFormatter()
        dayFormat.dateFormat = "yyyy-MM-dd"

        fill(cards.weather)

        fill(cards.nowPlaying)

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

        cards.polar.day = polarDay(today: today, dayFormat: dayFormat, &rng)
        cards.polar.past = HealthFeed.sampleWorkouts()
        cards.polar.nights = HealthFeed.sampleNights()

        cards.claude.session = ClaudeLimit(percent: 42, resets: Date().addingTimeInterval(2 * 3600 + 10 * 60 + 30))
        cards.claude.week = ClaudeLimit(percent: 63, resets: calendar.date(byAdding: .day, value: 3, to: Date()))

        // Reminders: two due today, one overdue, and a few for the days after.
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
            item("r4", "Book train tickets", 1, 9, orange),
            item("r5", "Water the plants", 1, 18, blue),
            item("r6", "Return library books", 2, 12, blue),
        ]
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

    /// An invented track with generated artwork.
    @MainActor
    static func fill(_ np: NowPlaying) {
        np.running = true
        np.playing = true
        np.title = "Low Tide"
        np.artist = "The Quiet Coast"
        np.duration = np.controls ? 214 : 0
        np.position = np.controls ? 83 : 0
        np.artwork = artwork()
        np.tint = Color(red: 0.95, green: 0.55, blue: 0.35)
        np.error = nil
    }

    @MainActor static func healthDay() -> PolarDay {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        var rng = SeededRandom(seed: 7)
        return polarDay(today: Calendar.current.startOfDay(for: Date()), dayFormat: f, &rng)
    }

    /// A good night, a morning run and a desk day, in the same form as Polar sends it.
    @MainActor
    private static func polarDay(today: Date, dayFormat: DateFormatter, _ rng: inout SeededRandom) -> PolarDay {
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let end = calendar.date(bySettingHour: 18, minute: 20, second: 0, of: today)!
        func clock(_ minute: Int) -> String { String(format: "%02d:%02d", (minute / 60 + 24) % 24, (minute % 60 + 60) % 60) }

        // Minutes from 23:00. Deep sleep comes early in the night, REM late.
        var hypnogram: [String: Int] = [:]
        for (m, stage) in [(0, 2), (12, 3), (34, 4), (78, 3), (96, 1), (110, 3), (135, 4), (172, 3), (192, 1), (216, 0), (221, 2), (236, 3), (262, 4),
                           (280, 3), (298, 1), (330, 3), (352, 0), (356, 2), (372, 3), (396, 1), (436, 3), (452, 2)] {
            hypnogram[clock(23 * 60 + m)] = stage
        }
        let sleep: [String: Any] = ["nights": [[
            "date": dayFormat.string(from: today), "sleep_start_time": dayFormat.string(from: yesterday) + "T23:00:20+00:00",
            "sleep_end_time": dayFormat.string(from: today) + "T06:44:00+00:00", "light_sleep": 14_340, "deep_sleep": 5_940, "rem_sleep": 6_600,
            "sleep_score": 84, "hypnogram": hypnogram,
        ]]]

        // Heart rate every five minutes: low at night, up for the run at 7:30.
        func heart(_ date: Date, _ minutes: StrideTo<Int>) -> [String: Any] {
            let samples = minutes.map { m -> [String: Any] in
                let h = Double(m) / 60
                let calm = h >= 23 || h < 6.7 ? 53 - 5 * sin(.pi * min(1, (h >= 23 ? h - 23 : h + 1) / 7.7)) : 68 + 6 * sin(h * 1.7)
                let run = h >= 7.5 && h < 8.3 ? 84 * pow(sin(.pi * (h - 7.5) / 0.8), 0.5) : 0
                let walk = h >= 12.4 && h < 13 ? 24.0 : 0
                return ["heart_rate": Int(calm + run + walk + rng.next() * (h >= 6.7 && h < 23 ? 11 : 4)), "sample_time": clock(m) + ":08"]
            }
            return ["date": dayFormat.string(from: date), "heart_rate_samples": samples]
        }
        // The run itself, recorded every five seconds: warming up, four hard stretches, cooling down.
        let pulse = stride(from: 0, to: 48 * 60, by: 5).map { s -> String in
            let m = Double(s) / 60
            let effort = m < 10 ? 92 + 5 * m : m > 41 ? 160 - 5 * (m - 41) : 151 + 19 * max(-0.6, sin((m - 10) * .pi / 3.9))
            return String(Int(effort + rng.next() * 4))
        }
        let run: [String: Any] = [
            "id": "demo", "start_time": dayFormat.string(from: today) + "T07:30:00", "duration": "PT48M", "detailed_sport_info": "ROAD_RUNNING",
            "distance": 8_240, "calories": 561, "heart_rate": ["average": 148, "maximum": 173],
            "training_load_pro": ["cardio-load": 96.4, "cardio-load-interpretation": "HIGH"],
            "heart_rate_zones": [(95, 114, "PT4M"), (114, 133, "PT6M"), (133, 152, "PT14M"), (152, 171, "PT20M"), (171, 190, "PT4M")].enumerated().map {
                ["index": $0.offset + 1, "lower-limit": $0.element.0, "upper-limit": $0.element.1, "in-zone": $0.element.2] as [String: Any]
            },
            "samples": [["recording-rate": 5, "sample-type": "0", "data": pulse.joined(separator: ",")] as [String: Any]],
        ]
        return PolarDay(sleep: sleep, recharge: ["recharges": [["date": dayFormat.string(from: today), "nightly_recharge_status": 5]]],
                        heart: [heart(yesterday, stride(from: 23 * 60, to: 24 * 60, by: 5)), heart(today, stride(from: 0, to: 18 * 60 + 10, by: 5))],
                        activity: ["steps": 9_214, "daily_activity": 86.0], exercises: [run], now: end)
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
