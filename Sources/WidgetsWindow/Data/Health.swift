// Sleep, heart rate and workouts from the other watches and apps. Each answer becomes the same
// day, so every widget can show any of them.
import Foundation
import SwiftUI

enum HealthApp: String, CaseIterable {
    case polar, strava, intervals, oura, whoop, withings, healthfile
    @MainActor init?(_ o: Options) { self.init(rawValue: o["from"]) }

    var name: String {
        switch self {
        case .polar: "Polar"
        case .strava: "Strava"
        case .intervals: "Training"
        case .oura: "Oura"
        case .whoop: "WHOOP"
        case .withings: "Withings"
        case .healthfile: "Health"
        }
    }
    var title: String { self == .intervals ? "Garmin, Suunto, COROS, Wahoo" : self == .healthfile ? "Apple Health" : name }
    var page: String? {
        switch self {
        case .polar: "https://flow.polar.com/diary"
        case .strava: "https://www.strava.com/dashboard"
        case .intervals: "https://intervals.icu"
        case .oura: "https://cloud.ouraring.com"
        case .whoop: "https://app.whoop.com"
        case .withings: "https://healthmate.withings.com"
        case .healthfile: nil
        }
    }
    static let sleepers: [HealthApp] = [.polar, .intervals, .oura, .whoop, .withings, .healthfile]
}

/// A day and the two weeks before it.
struct HealthRecord: Equatable {
    var day: PolarDay
    var workouts: [PolarDay.Workout] = []
    var nights: [PolarDay.Night] = []
}

final class HealthFeed: Feed {
    @Published private(set) var day: PolarDay?
    @Published private(set) var workouts: [PolarDay.Workout] = []
    @Published private(set) var nights: [PolarDay.Night] = []
    var app: HealthApp { HealthApp(rawValue: key) ?? .strava }
    override var every: Double { 600 }
    /// Heart rate recordings never change, so each is fetched once.
    private var recordings: [String: [PolarDay.Beat]] = [:]

    override func load() async throws {
        let r: HealthRecord = switch app {
        case .polar: HealthRecord(day: PolarDay(start: Date(), end: Date()))
        case .strava: try await strava()
        case .intervals: try await intervals()
        case .oura: try await oura()
        case .whoop: try await whoop()
        case .withings: try await withings()
        case .healthfile: try await file()
        }
        if r.day != day { day = r.day }
        if r.workouts != workouts { workouts = r.workouts }
        if r.nights != nights { nights = r.nights }
    }

    override func forget() { super.forget(); day = nil; workouts = []; nights = []; recordings = [:] }

    override func fill() {
        day = Demo.healthDay()
        workouts = Self.sampleWorkouts()
        nights = Self.sampleNights()
        guard app == .strava else { return }
        day?.night = nil; day?.recharge = nil; day?.steps = nil; day?.activity = nil
        day?.beats = day?.workouts.first?.beats ?? []
        day?.start = Calendar.current.startOfDay(for: Date())
    }

    // MARK: Asking

    private nonisolated static func back(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: Calendar.current.startOfDay(for: Date())) ?? Date() }

    private func signed(_ s: Service, _ url: String, _ query: [String: String] = [:]) async throws -> JSON {
        let token = try await OAuth.shared.token(s)
        return try await Web.signedIn(s) { try await Web.json(url, query, headers: ["Authorization": "Bearer " + token]) }
    }

    private func strava() async throws -> HealthRecord {
        let list = try await signed(.strava, "https://www.strava.com/api/v3/athlete/activities", ["per_page": "60", "after": String(Int(Self.back(13).timeIntervalSince1970))])
        let all = list.list.compactMap(Health.strava)
        let today = await recorded(all) { id in
            let s = try await self.signed(.strava, "https://www.strava.com/api/v3/activities/\(id)/streams", ["keys": "heartrate,time", "key_by_type": "true"])
            return (s["time"]["data"].list.compactMap(\.number), s["heartrate"]["data"].list.compactMap(\.number))
        }
        return Health.record(workouts: all, today: today)
    }

    private func intervals() async throws -> HealthRecord {
        let key = try Accounts.shared.need(.intervals)
        let h = ["Authorization": "Basic " + Data("API_KEY:\(key)".utf8).base64EncodedString()], base = "https://intervals.icu/api/v1/"
        let q = ["oldest": Dates.day(Self.back(13)), "newest": Dates.day(Date())]
        let (well, done) = try await Web.signedIn(.intervals) {
            (try await Web.json(base + "athlete/0/wellness", q, headers: h), try await Web.json(base + "athlete/0/activities", q, headers: h))
        }
        let all = done.list.compactMap(Health.intervals)
        let today = await recorded(all) { id in
            let s = try await Web.json(base + "activity/\(id)/streams.json", ["types": "time,heartrate"], headers: h).list
            func data(_ t: String) -> [Double] { s.first { $0["type"].string == t }?["data"].list.map { $0.number ?? 0 } ?? [] }
            return (data("time"), data("heartrate"))
        }
        return Health.intervals(well, workouts: all, today: today)
    }

    private func oura() async throws -> HealthRecord {
        let base = "https://api.ouraring.com/v2/usercollection/", q = ["start_date": Dates.day(Self.back(13)), "end_date": Dates.day(Date().addingTimeInterval(86400))]
        let one = ["start_date": Dates.day(Self.back(1)), "end_date": Dates.day(Date().addingTimeInterval(86400))]
        let sleep = try await signed(.oura, base + "sleep", q), scores = try await signed(.oura, base + "daily_sleep", q)
        // A ring without a membership can refuse some of these. The rest still makes a day.
        let ready = try? await signed(.oura, base + "daily_readiness", one), moved = try? await signed(.oura, base + "daily_activity", one), trained = try? await signed(.oura, base + "workout", q)
        let f = ISO8601DateFormatter()
        let heart = try? await signed(.oura, base + "heartrate", ["start_datetime": f.string(from: Self.back(0)), "end_datetime": f.string(from: Date())])
        return Health.oura(sleep: sleep, scores: scores, ready: ready, moved: moved, heart: heart, trained: trained)
    }

    private func whoop() async throws -> HealthRecord {
        let base = "https://api.prod.whoop.com/developer/v2/", q = ["start": ISO8601DateFormatter().string(from: Self.back(13)), "limit": "25"]
        let sleep = try await signed(.whoop, base + "activity/sleep", q), trained = try await signed(.whoop, base + "activity/workout", q), rest = try await signed(.whoop, base + "recovery", ["limit": "1"])
        return Health.whoop(sleep: sleep, trained: trained, rest: rest)
    }

    private func withings() async throws -> HealthRecord {
        let days = ["startdateymd": Dates.day(Self.back(13)), "enddateymd": Dates.day(Date().addingTimeInterval(86400))]
        let sleep = try await Withings.ask("v2/sleep", days.merging(["action": "getsummary", "data_fields": "total_sleep_time,sleep_score,hr_average"]) { $1 })
        let moved = try? await Withings.ask("v2/measure", ["action": "getactivity", "startdateymd": Dates.day(Date()), "enddateymd": Dates.day(Date()), "data_fields": "steps"])
        let trained = try? await Withings.ask("v2/measure", days.merging(["action": "getworkouts", "data_fields": "calories,distance,hr_average,hr_max"]) { $1 })
        return Health.withings(sleep: sleep, moved: moved, trained: trained)
    }

    private func file() async throws -> HealthRecord {
        let path = try Accounts.shared.need(.healthfile, "path")
        return try await Task.detached(priority: .userInitiated) { try Health.read(path: path) }.value
    }

    /// Today's workouts with their own heart rate.
    private func recorded(_ all: [PolarDay.Workout], _ ask: (String) async throws -> ([Double], [Double])) async -> [PolarDay.Workout] {
        var out: [PolarDay.Workout] = []
        for var w in all where w.end > Self.back(0) {
            if let have = recordings[w.id] { w.beats = have } else if w.average != nil, let (times, beats) = try? await ask(w.id) {
                w.beats = Health.minutes(times, beats, from: w.start)
                recordings[w.id] = w.beats
            }
            out.append(w)
        }
        return out
    }

    // MARK: Samples

    nonisolated static func sampleWorkouts() -> [PolarDay.Workout] {
        let plan: [(Int, String, Double, Double?, Int)] = [(13, "Run", 42, 7100, 141), (12, "Ride", 88, 34200, 132), (10, "Strength training", 51, nil, 112), (9, "Run", 35, 6050, 144), (7, "Swim", 46, 1900, 128),
                                                           (6, "Run", 58, 10200, 146), (5, "Strength training", 48, nil, 109), (4, "Ride", 74, 28300, 129), (2, "Run", 33, 5800, 139), (1, "Yoga", 40, nil, 84), (0, "Run", 48, 8240, 148)]
        return plan.enumerated().map { i, p in
            let start = back(p.0).addingTimeInterval(7.5 * 3600), s = Sport.of(p.1)
            return .init(id: "s\(i)", sport: s.name, symbol: s.symbol, start: start, end: start.addingTimeInterval(p.2 * 60), distance: p.3, calories: Int(p.2 * 10.4), average: p.4, maximum: p.4 + 24, load: nil, loadLevel: nil, zones: [], beats: [])
        }
    }

    nonisolated static func sampleNights() -> [PolarDay.Night] {
        let hours = [7.2, 6.4, 7.9, 8.1, 5.9, 7.0, 7.6, 6.8, 7.4, 8.3, 6.1, 7.1, 7.8, 7.47], late = [0.0, 0.6, -0.3, 0.2, 1.4, 0.1, -0.2, 0.5, 0.0, 0.4, 1.1, 0.3, -0.1, 0.0]
        return hours.indices.map { i in
            let day = back(13 - i), start = day.addingTimeInterval((-1 + late[i]) * 3600), end = start.addingTimeInterval((hours[i] + 0.4) * 3600)
            // Cycles of about ninety minutes: deep sleep early, dreams late.
            var spans: [PolarDay.Span] = [], t = start, n = 0.0
            while t < end {
                for (stage, minutes) in [(PolarDay.Stage.light, 26.0), (.deep, max(6, 38 - 9 * n)), (.light, 18), (.rem, 8 + 7 * n), (.awake, n == 2 ? 6 : 0)] where minutes > 0 && t < end {
                    let e = min(end, t.addingTimeInterval(minutes * 60))
                    spans.append(.init(start: t, end: e, stage: stage))
                    t = e
                }
                n += 1
            }
            return .init(day: day, start: start, end: end, asleep: Int(hours[i] * 3600), score: 58 + Int(hours[i] * 3.6), stages: spans, beats: [])
        }
    }
}

extension Sport {
    /// "TrailRun", "Outdoor Run" or "weightlifting" as words and a figure.
    static func of(_ name: String) -> (name: String, symbol: String) {
        var words = ""
        for (i, c) in name.enumerated() {
            if c.isUppercase, i > 0, words.last?.isLowercase == true { words += " " }
            words.append(c == "_" || c == "-" ? " " : c)
        }
        words = words.lowercased().trimmingCharacters(in: .whitespaces)
        let code = words.uppercased().replacingOccurrences(of: " ", with: "_")
        let short = [("RUN", "run"), ("RIDE", "outdoor.cycle"), ("BIKE", "outdoor.cycle"), ("CYCL", "outdoor.cycle"), ("WEIGHT", "strengthtraining.traditional"), ("STRENGTH", "strengthtraining.traditional"),
                     ("WALK", "walk"), ("HIKE", "hiking"), ("SWIM", "pool.swim"), ("ROW", "rower"), ("ELLIPTICAL", "elliptical"), ("SOCCER", "soccer"), ("SKI", "skiing.downhill"), ("DANCE", "dance"), ("CLIMB", "climbing")]
        let known = symbol(code)
        let figure = known != "figure.mixed.cardio" ? known : short.first { code.contains($0.0) }.map { "figure." + $0.1 } ?? known
        return (words.isEmpty ? "Workout" : words.prefix(1).uppercased() + words.dropFirst(), figure)
    }
}

/// Reads the answers. No network here, so it can be tested.
enum Health {
    typealias Workout = PolarDay.Workout
    typealias Beat = PolarDay.Beat
    typealias Night = PolarDay.Night

    private static var today: Date { Calendar.current.startOfDay(for: Date()) }

    /// A value every second or so becomes one a minute, and the highest one is kept.
    static func minutes(_ times: [Double], _ beats: [Double], from start: Date) -> [Beat] {
        var by: [Int: [Double]] = [:]
        for (t, b) in zip(times, beats) where b > 0 && t >= 0 && t < 2 * 86400 { by[Int(t / 60), default: []].append(b) }
        let peak = by.values.compactMap { $0.max() }.max()
        return by.sorted { $0.key < $1.key }.map { m, v in Beat(time: start.addingTimeInterval(Double(m) * 60 + 30), bpm: v.max() == peak ? peak! : v.reduce(0, +) / Double(v.count)) }
    }

    static func record(workouts: [Workout], today list: [Workout]? = nil, night: Night? = nil, beats: [Beat] = []) -> HealthRecord {
        let now = Date()
        var d = PolarDay(start: today, end: now)
        d.night = night
        if let night, night.day == today, night.end > night.start { d.start = min(today, night.start) }
        d.workouts = (list ?? workouts).filter { $0.end > d.start && $0.start < now }.sorted { $0.start < $1.start }
        let own = d.workouts.filter { !$0.beats.isEmpty }
        d.beats = (beats.filter { b in !own.contains { $0.contains(b.time) } } + own.flatMap(\.beats)).filter { $0.time >= d.start && $0.time <= now }.sorted { $0.time < $1.time }
        return HealthRecord(day: d, workouts: workouts.sorted { $0.start < $1.start })
    }

    private static func whole(_ j: JSON) -> Int? { j.int.flatMap { $0 > 0 ? $0 : nil } }

    static func strava(_ j: JSON) -> Workout? {
        guard let id = j["id"].string, let start = j["start_date"].date, let long = j["elapsed_time"].number, long > 0 else { return nil }
        let s = Sport.of(j["sport_type"].string ?? j["type"].string ?? "Workout")
        return Workout(id: id, sport: s.name, symbol: s.symbol, start: start, end: start.addingTimeInterval(long), distance: j["distance"].number.flatMap { $0 >= 10 ? $0 : nil },
                       calories: whole(j["calories"]), average: whole(j["average_heartrate"]), maximum: whole(j["max_heartrate"]), load: whole(j["suffer_score"]), zones: [], beats: [])
    }

    static func intervals(_ j: JSON) -> Workout? {
        guard let id = j["id"].string, let start = j["start_date"].date ?? j["start_date_local"].date, let long = j["elapsed_time"].number ?? j["moving_time"].number, long > 0 else { return nil }
        let s = Sport.of(j["type"].string ?? "Workout")
        // The upper edge of each zone, and the seconds spent in it.
        let edges = j["icu_hr_zones"].list.compactMap(\.int), times = j["icu_hr_zone_times"].list.map { $0.int ?? 0 }
        var zones = zip(edges, times).enumerated().map { i, z in PolarDay.Zone(index: i + 1, low: i == 0 ? 0 : edges[i - 1], high: z.0, seconds: z.1) }
        // Seven zones are shown as five: the last three are all very hard.
        if zones.count > 5 { zones[4].seconds = zones[4...].map(\.seconds).reduce(0, +); zones[4].high = zones.last!.high; zones.removeLast(zones.count - 5) }
        return Workout(id: id, sport: s.name, symbol: s.symbol, start: start, end: start.addingTimeInterval(long), distance: j["distance"].number.flatMap { $0 >= 10 ? $0 : nil }, calories: whole(j["calories"]),
                       average: whole(j["average_heartrate"]), maximum: whole(j["max_heartrate"]), load: whole(j["icu_training_load"]), zones: zones, beats: [])
    }

    /// Wellness has how long you slept, but not when.
    static func intervals(_ well: JSON, workouts: [Workout], today list: [Workout]) -> HealthRecord {
        let nights = well.list.compactMap { w -> Night? in
            guard let day = w["id"].date, let s = w["sleepSecs"].int, s > 0 else { return nil }
            return Night(day: day, start: day, end: day, asleep: s, score: w["sleepScore"].int, stages: [], beats: [])
        }
        var r = record(workouts: workouts, today: list, night: nights.last.flatMap { $0.day >= today.addingTimeInterval(-6 * 86400) ? $0 : nil })
        r.nights = nights
        let now = well.list.last { $0["id"].string == Dates.day(Date()) } ?? well.list.last
        r.day.steps = now?["id"].string == Dates.day(Date()) ? now?["steps"].int : nil
        r.day.recovery = [now?["readiness"].int.map { "Readiness \($0)" }, now?["restingHR"].int.map { "\($0) bpm resting" }].compactMap { $0 }.joined(separator: ", ").nothing
        return r
    }

    static func oura(sleep: JSON, scores: JSON, ready: JSON?, moved: JSON?, heart: JSON?, trained: JSON?) -> HealthRecord {
        let score = Dictionary(scores["data"].list.compactMap { s in s["day"].string.flatMap { d in s["score"].int.map { (d, $0) } } }, uniquingKeysWith: { $1 })
        let nights = sleep["data"].list.filter { ["long_sleep", nil].contains($0["type"].string) }.compactMap { n -> Night? in
            guard let name = n["day"].string, let day = n["day"].date, let start = n["bedtime_start"].date, let end = n["bedtime_end"].date, end > start else { return nil }
            // One digit for every five minutes: 1 deep, 2 light, 3 dreams, 4 awake.
            let stages = merged((n["sleep_phase_5_min"].string ?? "").enumerated().map { i, c in
                (start.addingTimeInterval(Double(i) * 300), [Character("1"): PolarDay.Stage.deep, "2": .light, "3": .rem, "4": .awake][c] ?? .unknown)
            }, until: end)
            let from = n["heart_rate"]["timestamp"].date ?? start, step = n["heart_rate"]["interval"].number ?? 300
            let beats = n["heart_rate"]["items"].list.enumerated().compactMap { i, b in b.number.map { Beat(time: from.addingTimeInterval(Double(i) * step), bpm: $0) } }
            return Night(day: day, start: start, end: end, asleep: n["total_sleep_duration"].int ?? 0, score: score[name], stages: stages, beats: beats)
        }.sorted { $0.day < $1.day }
        let workouts = trained?["data"].list.compactMap { w -> Workout? in
            guard let id = w["id"].string, let start = w["start_datetime"].date, let end = w["end_datetime"].date, end > start else { return nil }
            let s = Sport.of(w["activity"].string ?? "Workout")
            return Workout(id: id, sport: s.name, symbol: s.symbol, start: start, end: end, distance: w["distance"].number.flatMap { $0 >= 10 ? $0 : nil }, calories: whole(w["calories"]), zones: [], beats: [])
        } ?? []
        let beats = heart?["data"].list.compactMap { b in b["timestamp"].date.flatMap { t in b["bpm"].number.map { Beat(time: t, bpm: $0) } } } ?? []
        let night = nights.last.flatMap { $0.day >= today.addingTimeInterval(-6 * 86400) ? $0 : nil }
        let first = beats.map(\.time).min() ?? .distantFuture
        var r = record(workouts: workouts, night: night, beats: (night?.day == today ? night?.beats.filter { $0.time < first } ?? [] : []) + beats)
        r.nights = nights
        let name = Dates.day(Date()), act = moved?["data"].list.last { $0["day"].string == name }
        r.day.steps = act?["steps"].int
        if let done = act?["active_calories"].number, let goal = act?["target_calories"].number, goal > 0 { r.day.activity = done / goal * 100 }
        r.day.recovery = ready?["data"].list.last?["score"].int.map { "Readiness \($0)" }
        return r
    }

    static func withings(sleep: JSON, moved: JSON?, trained: JSON?) -> HealthRecord {
        let nights = sleep["series"].list.compactMap { n -> Night? in
            guard let a = n["startdate"].number, let b = n["enddate"].number, b > a else { return nil }
            let start = Date(timeIntervalSince1970: a), end = Date(timeIntervalSince1970: b)
            return Night(day: Calendar.current.startOfDay(for: end), start: start, end: end, asleep: n["data"]["total_sleep_time"].int ?? Int(b - a), score: n["data"]["sleep_score"].int, stages: [], beats: [])
        }.sorted { $0.day < $1.day }
        let names = [1: "Walk", 2: "Run", 3: "Hike", 6: "Ride", 7: "Swim", 12: "Tennis", 16: "Strength training", 17: "Workout", 18: "Elliptical", 19: "Pilates", 20: "Basketball", 21: "Soccer", 28: "Yoga", 29: "Dance", 30: "Boxing", 34: "Ski", 35: "Snowboard", 187: "Rowing", 195: "Climbing", 306: "Walk", 307: "Run", 308: "Ride"]
        let workouts = trained?["series"].list.compactMap { w -> Workout? in
            guard let a = w["startdate"].number, let b = w["enddate"].number, b > a else { return nil }
            let s = Sport.of(names[w["category"].int ?? 0] ?? "Workout"), x = w["data"]
            return Workout(id: w["id"].string ?? "\(Int(a))", sport: s.name, symbol: s.symbol, start: Date(timeIntervalSince1970: a), end: Date(timeIntervalSince1970: b), distance: x["distance"].number.flatMap { $0 >= 10 ? $0 : nil }, calories: whole(x["calories"]),
                           average: whole(x["hr_average"]), maximum: whole(x["hr_max"]), zones: [], beats: [])
        } ?? []
        var r = record(workouts: workouts, night: nights.last.flatMap { $0.day >= today.addingTimeInterval(-6 * 86400) ? $0 : nil })
        r.nights = nights
        r.day.steps = moved?["activities"].list.last { $0["date"].string == Dates.day(Date()) }?["steps"].int
        return r
    }

    /// Kilograms by day, the oldest first.
    static func weight(_ j: JSON) -> [(date: Date, kg: Double)] {
        j["measuregrps"].list.compactMap { g in
            guard let t = g["date"].number, let m = g["measures"].list.first(where: { $0["type"].int == 1 }), let v = m["value"].number else { return nil }
            return (Date(timeIntervalSince1970: t), v * pow(10, Double(m["unit"].int ?? 0)))
        }.sorted { $0.date < $1.date }
    }

    static func whoop(sleep: JSON, trained: JSON, rest: JSON) -> HealthRecord {
        let nights = sleep["records"].list.filter { $0["nap"].bool != true }.compactMap { n -> Night? in
            guard let start = n["start"].date, let end = n["end"].date, end > start else { return nil }
            let s = n["score"]["stage_summary"]
            let asleep = ["total_light_sleep_time_milli", "total_slow_wave_sleep_time_milli", "total_rem_sleep_time_milli"].compactMap { s[$0].number }.reduce(0, +) / 1000
            return Night(day: Calendar.current.startOfDay(for: end), start: start, end: end, asleep: asleep > 0 ? Int(asleep) : Int(end.timeIntervalSince(start)), score: n["score"]["sleep_performance_percentage"].int, stages: [], beats: [])
        }.sorted { $0.day < $1.day }
        let workouts = trained["records"].list.compactMap { w -> Workout? in
            guard let id = w["id"].string, let start = w["start"].date, let end = w["end"].date, end > start else { return nil }
            let s = Sport.of(w["sport_name"].string ?? "Workout"), x = w["score"], z = x["zone_durations"]
            let zones = ["zone_one_milli", "zone_two_milli", "zone_three_milli", "zone_four_milli", "zone_five_milli"].enumerated().map { i, k in PolarDay.Zone(index: i + 1, low: 0, high: 0, seconds: (z[k].int ?? 0) / 1000) }
            return Workout(id: id, sport: s.name, symbol: s.symbol, start: start, end: end, distance: x["distance_meter"].number.flatMap { $0 >= 10 ? $0 : nil }, calories: x["kilojoule"].number.map { Int($0 / 4.184) },
                           average: whole(x["average_heart_rate"]), maximum: whole(x["max_heart_rate"]), loadLevel: nil, zones: zones, beats: [])
        }
        var r = record(workouts: workouts, night: nights.last.flatMap { $0.day >= today.addingTimeInterval(-6 * 86400) ? $0 : nil })
        r.nights = nights
        let s = rest["records"][0]["score"]
        r.day.recovery = [s["recovery_score"].int.map { "Recovery \($0)%" }, s["resting_heart_rate"].int.map { "\($0) bpm resting" }].compactMap { $0 }.joined(separator: ", ").nothing
        return r
    }

    /// Neighbours in the same stage become one span.
    static func merged(_ steps: [(Date, PolarDay.Stage)], until end: Date) -> [PolarDay.Span] {
        var out: [PolarDay.Span] = []
        for (i, s) in steps.enumerated() where s.0 < end {
            let stop = i + 1 < steps.count ? min(end, steps[i + 1].0) : end
            if let l = out.last, l.stage == s.1, l.end == s.0 { out[out.count - 1].end = stop } else { out.append(.init(start: s.0, end: stop, stage: s.1)) }
        }
        return out
    }

    // MARK: Apple Health

    /// The newest files that Health Auto Export saved, put together.
    static func read(path: String) throws -> HealthRecord {
        let fm = FileManager.default, url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        var folder: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &folder) else { throw Problem(text: "The folder with your health data isn't there any more. Choose it again.", account: .healthfile) }
        var files = [url]
        if folder.boolValue {
            let all = fm.enumerator(at: url, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsPackageDescendants])?.prefix(5000).compactMap { $0 as? URL } ?? []
            // Still in iCloud: ask for it, and it's here next time.
            for f in all where f.pathExtension == "icloud" { try? fm.startDownloadingUbiquitousItem(at: f) }
            func age(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
            files = all.filter { $0.pathExtension.lowercased() == "json" }.map { ($0, age($0)) }.sorted { $0.1 > $1.1 }.prefix(16).map(\.0)
        }
        let answers = files.compactMap { f -> JSON? in
            guard let size = (try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size < 60_000_000, let d = try? Data(contentsOf: f) else { return nil }
            return (try? JSONSerialization.jsonObject(with: d)).map(JSON.init)
        }
        guard !answers.isEmpty else { throw Problem(text: "There's no JSON file from Health Auto Export in that folder yet.", account: .healthfile) }
        return apple(answers)
    }

    static func apple(_ files: [JSON]) -> HealthRecord {
        // The newest file comes first, and wins where two have the same moment.
        func points(_ name: String) -> [JSON] { files.flatMap { $0["data"]["metrics"].list.filter { $0["name"].string == name }.flatMap { $0["data"].list } } }
        func date(_ p: JSON, _ keys: String...) -> Date? { keys.lazy.compactMap { p[$0].date }.first }
        let oldest = today.addingTimeInterval(-14 * 86400)

        var seen: Set<Date> = []
        let beats = points("heart_rate").compactMap { p -> Beat? in
            guard let t = date(p, "date"), t >= today.addingTimeInterval(-43200), let b = p["Avg"].number ?? p["avg"].number ?? p["qty"].number, b > 0, seen.insert(t).inserted else { return nil }
            return Beat(time: t, bpm: b)
        }
        seen = []
        let steps = points("step_count").compactMap { p -> Double? in
            guard let t = date(p, "date"), t >= today, seen.insert(t).inserted else { return nil }
            return p["qty"].number
        }

        // A night is either one line with its sums, or every stage on its own.
        var nights: [Date: Night] = [:], parts: [Date: [PolarDay.Span]] = [:], had: Set<Date> = []
        for p in points("sleep_analysis") {
            if let start = date(p, "sleepStart", "inBedStart"), let end = date(p, "sleepEnd", "inBedEnd"), end > start, end >= oldest {
                let day = Calendar.current.startOfDay(for: end)
                let hours = p["totalSleep"].number.flatMap { $0 > 0 ? $0 : nil } ?? p["asleep"].number.flatMap { $0 > 0 ? $0 : nil } ?? ["core", "deep", "rem"].compactMap { p[$0].number }.reduce(0, +)
                guard hours > 0, (nights[day]?.asleep ?? 0) < Int(hours * 3600) else { continue }
                nights[day] = Night(day: day, start: start, end: end, asleep: Int(hours * 3600), score: nil, stages: [], beats: [])
            } else if let start = date(p, "startDate", "start"), let end = date(p, "endDate", "end"), end > start, end >= oldest, let v = p["value"].string, had.insert(start).inserted {
                let stage: PolarDay.Stage? = switch v.lowercased() {
                case "deep": .deep
                case "rem": .rem
                case "core": .light
                case "asleep", "unspecified": .unknown
                case "awake": .awake
                default: nil
                }
                // Sleep after six in the evening belongs to the next morning.
                if let stage { parts[Calendar.current.startOfDay(for: end.addingTimeInterval(6 * 3600)), default: []].append(.init(start: start, end: end, stage: stage)) }
            }
        }
        for (day, spans) in parts {
            let s = spans.sorted { $0.start < $1.start }
            guard let first = s.first, let last = s.map(\.end).max() else { continue }
            let asleep = s.filter { $0.stage != .awake }.map { $0.end.timeIntervalSince($0.start) }.reduce(0, +)
            if asleep > 0 { nights[day] = Night(day: day, start: first.start, end: last, asleep: Int(asleep), score: nil, stages: s, beats: []) }
        }

        var ids: Set<String> = []
        let workouts = files.flatMap { $0["data"]["workouts"].list }.compactMap { w -> Workout? in
            guard let start = date(w, "start"), let end = date(w, "end"), end > start, end >= oldest else { return nil }
            let id = w["id"].string ?? "\(start.timeIntervalSince1970)"
            guard ids.insert(id).inserted else { return nil }
            let s = Sport.of(w["name"].string ?? "Workout"), far = w["distance"], burned = w["activeEnergyBurned"].exists ? w["activeEnergyBurned"] : w["activeEnergy"]
            let metres = far["qty"].number.map { $0 * (["mi": 1609.34, "km": 1000, "m": 1][far["units"].string ?? "km"] ?? 1000) }
            let own = w["heartRateData"].list.compactMap { p in date(p, "date").flatMap { t in (p["Avg"].number ?? p["qty"].number).map { Beat(time: t, bpm: $0) } } }
            return Workout(id: id, sport: s.name, symbol: s.symbol, start: start, end: end, distance: metres.flatMap { $0 >= 10 ? $0 : nil },
                           calories: burned["qty"].number.map { Int($0 / (burned["units"].string == "kJ" ? 4.184 : 1)) },
                           average: whole(w["heartRate"]["avg"]["qty"]) ?? whole(w["avgHeartRate"]["qty"]), maximum: whole(w["heartRate"]["max"]["qty"]) ?? whole(w["maxHeartRate"]["qty"]), zones: [], beats: own)
        }
        let sorted = nights.values.sorted { $0.day < $1.day }
        var r = record(workouts: workouts, night: sorted.last.flatMap { $0.day >= today.addingTimeInterval(-6 * 86400) ? $0 : nil }, beats: beats)
        r.nights = sorted
        r.day.steps = steps.isEmpty ? nil : Int(steps.reduce(0, +))
        r.day.recovery = points("resting_heart_rate").compactMap { p in date(p, "date").map { ($0, p["qty"].int) } }.max { $0.0 < $1.0 }?.1.map { "\($0) bpm resting" }
        return r
    }
}

extension String {
    /// Nil instead of an empty string.
    var nothing: String? { isEmpty ? nil : self }
}

/// Withings answers every question with 200, and says inside whether it worked.
@MainActor
enum Withings {
    static func ask(_ path: String, _ what: [String: String]) async throws -> JSON {
        let token = try await OAuth.shared.token(.withings)
        let d = try await Web.signedIn(.withings) { try await Web.data("https://wbsapi.withings.net/" + path, headers: ["Authorization": "Bearer " + token, "Content-Type": "application/x-www-form-urlencoded"], method: "POST", body: Web.form(what)) }
        let j = JSON(try JSONSerialization.jsonObject(with: d))
        switch j["status"].int {
        case 0: return j["body"]
        case 100, 101, 102, 200, 401: throw Problem.refused(.withings)
        default: throw URLError(.badServerResponse)
        }
    }
}

final class WeightFeed: Feed {
    /// Kilograms.
    @Published private(set) var days: [(date: Date, kg: Double)] = []
    override var every: Double { 1800 }
    override func forget() { super.forget(); days = [] }
    override func load() async throws {
        let from = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? Date()
        if key == "intervals" {
            let h = ["Authorization": "Basic " + Data("API_KEY:\(try Accounts.shared.need(.intervals))".utf8).base64EncodedString()]
            let j = try await Web.signedIn(.intervals) { try await Web.json("https://intervals.icu/api/v1/athlete/0/wellness", ["oldest": Dates.day(from), "newest": Dates.day(Date())], headers: h) }
            days = j.list.compactMap { w in w["id"].date.flatMap { d in w["weight"].number.flatMap { $0 > 0 ? (d, $0) : nil } } }
        } else {
            days = Health.weight(try await Withings.ask("measure", ["action": "getmeas", "meastypes": "1", "category": "1", "startdate": String(Int(from.timeIntervalSince1970))]))
        }
    }
    override func fill() { days = wave(40, 72.4, 0.45, 2.4, rise: -1.8).enumerated().map { (Date().addingTimeInterval(-86400 * 2 * Double(39 - $0)), $1) } }
}
