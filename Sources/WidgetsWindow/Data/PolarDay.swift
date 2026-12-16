// What the Polar widget draws, read from AccessLink's answers. No network here, so it can
// be tested with Polar's own sample data.
import Foundation

struct PolarDay: Equatable {
    /// AccessLink's hypnogram codes.
    enum Stage: Int {
        case awake = 0, rem, lighter, light, deep, unknown

        var name: String {
            switch self {
            case .awake: "awake"
            case .rem: "REM sleep"
            case .lighter, .light: "light sleep"
            case .deep: "deep sleep"
            case .unknown: "asleep"
            }
        }
    }

    struct Span: Equatable { var start: Date, end: Date, stage: Stage }
    struct Beat: Equatable { var time: Date, bpm: Double }

    struct Night: Equatable {
        /// The day you woke up.
        var day: Date
        var start: Date, end: Date
        var asleep: Int
        var score: Int?
        var stages: [Span]
        var beats: [Beat]
    }

    var night: Night?
    /// 1 very poor ... 6 very good.
    var recharge: Int?
    var beats: [Beat] = []
    /// The ones that fall on the strip, in order.
    var workouts: [Workout] = []
    var steps: Int?
    /// Percent of the day's activity goal. It can go past 100.
    var activity: Double?
    /// What the strip covers: from falling asleep (or midnight) to now.
    var start: Date, end: Date

    var isEmpty: Bool { night == nil && beats.isEmpty && workouts.isEmpty && (steps ?? 0) == 0 }

    static let rechargeNames = ["very poor", "poor", "compromised", "OK", "good", "very good"]
    var rechargeName: String? { recharge.flatMap { (1...6).contains($0) ? Self.rechargeNames[$0 - 1] : nil } }

    /// How rested you are, in another app's own words.
    var recovery: String?

    /// An empty day, for the other apps to fill.
    init(start: Date, end: Date) { self.start = start; self.end = end }

    /// Puts AccessLink's answers together. Any of them can be missing: not every watch
    /// measures everything, and a day has no data until the watch syncs.
    init(sleep: Any?, recharge: Any?, heart: [Any?], activity: Any?, exercises: [Any] = [], now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let nights = (sleep as? [String: Any])?["nights"] as? [[String: Any]] ?? []
        // Polar sends about a month of nights. Working through all of them takes long enough to see.
        let newest = nights.compactMap { n in Self.day(n["date"], calendar).map { ($0, n) } }.sorted { $0.0 > $1.0 }
            .lazy.compactMap { Self.night($0.1, calendar) }.first
        // An older night would have an ambiguous weekday, and says nothing about today.
        if let newest, let age = calendar.dateComponents([.day], from: newest.day, to: today).day, age < 6 { night = newest }

        let charges = (recharge as? [String: Any])?["recharges"] as? [[String: Any]] ?? []
        let wanted = night?.day ?? today
        self.recharge = charges.first { Self.day($0["date"], calendar) == wanted }.flatMap { Self.int($0["nightly_recharge_status"]) }

        let a = activity as? [String: Any]
        steps = Self.int(a?["steps"])
        self.activity = Self.number(a?["daily_activity"])

        end = now
        start = today
        if let night, night.day == today { start = min(night.start, today) }
        // The night's first hours can be missing from the day's samples; the night has its own.
        let day = heart.flatMap { Self.beats($0, calendar) }
        let first = day.map(\.time).min() ?? .distantFuture
        let extra = night.map { $0.day == today ? $0.beats.filter { $0.time < first } : [] } ?? []
        workouts = exercises.compactMap { Self.workout($0, calendar) }.filter { [start, end] in $0.end > start && $0.start < end }.sorted { $0.start < $1.start }
        // A workout's own recording is finer than the day's, so it takes its place.
        let recorded = workouts.filter { !$0.beats.isEmpty }
        let rest = (extra + day).filter { b in !recorded.contains { $0.contains(b.time) } }
        beats = (rest + recorded.flatMap(\.beats)).filter { [start, end] in $0.time >= start && $0.time <= end }.sorted { $0.time < $1.time }
    }

    /// The measurement nearest to a moment, if there's one within ten minutes.
    func beat(near time: Date) -> Beat? {
        guard let b = beats.min(by: { abs($0.time.timeIntervalSince(time)) < abs($1.time.timeIntervalSince(time)) }),
              abs(b.time.timeIntervalSince(time)) <= 600 else { return nil }
        return b
    }

    func workout(at time: Date) -> Workout? { workouts.last { $0.contains(time) } }
    func stage(at time: Date) -> Stage? { night?.stages.first { $0.start <= time && time < $0.end }?.stage }

    // MARK: Reading

    /// The last two weeks' nights, oldest first.
    static func nights(_ json: Any?) -> [Night] {
        let all = (json as? [String: Any])?["nights"] as? [[String: Any]] ?? []
        return all.sorted { ($0["date"] as? String ?? "") > ($1["date"] as? String ?? "") }.prefix(14).compactMap { night($0, .current) }.reversed()
    }

    private static func night(_ n: [String: Any], _ calendar: Calendar) -> Night? {
        guard let day = day(n["date"], calendar),
              let start = wallClock(n["sleep_start_time"], calendar),
              let end = wallClock(n["sleep_end_time"], calendar), end > start else { return nil }
        let staged = ["light_sleep", "deep_sleep", "rem_sleep", "unrecognized_sleep_stage"].compactMap { int(n[$0]) }.reduce(0, +)
        let whole = Int(end.timeIntervalSince(start)) - (int(n["total_interruption_duration"]) ?? 0)
        let changes = clock(n["hypnogram"], after: start, calendar).filter { $0.0 < end }
        let stages = changes.enumerated().map { i, c in
            Span(start: c.0, end: i + 1 < changes.count ? changes[i + 1].0 : end, stage: Stage(rawValue: Int(c.1)) ?? .unknown)
        }
        return Night(day: day, start: start, end: end, asleep: staged > 0 ? staged : max(0, whole), score: int(n["sleep_score"]),
                     stages: stages, beats: clock(n["heart_rate_samples"], after: start, calendar).filter { $0.1 > 0 }.map { Beat(time: $0.0, bpm: $0.1) })
    }

    private static func beats(_ json: Any?, _ calendar: Calendar) -> [Beat] {
        guard let d = json as? [String: Any], let day = day(d["date"], calendar) else { return [] }
        return (d["heart_rate_samples"] as? [[String: Any]] ?? []).compactMap { s in
            guard let bpm = number(s["heart_rate"]), bpm > 0, let t = s["sample_time"] as? String, let time = at(t, on: day, calendar) else { return nil }
            return Beat(time: time, bpm: bpm)
        }
    }

    /// `{"23:41": 2, "00:12": 4}`, in order. Times earlier than the start belong to the next day.
    private static func clock(_ json: Any?, after start: Date, _ calendar: Calendar) -> [(Date, Double)] {
        let day = calendar.startOfDay(for: start)
        let minute = calendar.dateInterval(of: .minute, for: start)?.start ?? start
        return (json as? [String: Any] ?? [:]).compactMap { key, value -> (Date, Double)? in
            guard let v = number(value), var t = at(key, on: day, calendar) else { return nil }
            if t < minute, let next = calendar.date(byAdding: .day, value: 1, to: day), let later = at(key, on: next, calendar) { t = later }
            return (t, v)
        }.sorted { $0.0 < $1.0 }
    }

    private static func at(_ time: String, on day: Date, _ calendar: Calendar) -> Date? {
        let p = time.split(separator: ":").compactMap { Int($0.prefix(2)) }
        guard p.count >= 2 else { return nil }
        return calendar.date(bySettingHour: p[0], minute: p[1], second: p.count > 2 ? p[2] : 0, of: day)
    }

    private static func day(_ v: Any?, _ calendar: Calendar) -> Date? {
        guard let p = (v as? String)?.prefix(10).split(separator: "-").compactMap({ Int($0) }), p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// "2020-01-01T00:39:07+03:00" as the watch showed it: the samples only have the
    /// watch's own time, so the time zone is left out everywhere.
    static func wallClock(_ v: Any?, _ calendar: Calendar) -> Date? {
        guard let s = v as? String, s.count >= 16, let day = day(s, calendar) else { return nil }
        return at(String(s.dropFirst(11).prefix(8)), on: day, calendar)
    }

    static func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap(Double.init) }
    static func int(_ v: Any?) -> Int? { number(v).map { Int($0.rounded()) } }
}
