// TickTick habits as a contribution graph (like GitHub's): each day's square is greener
// the more of your habits you did.
// Uses the official Open API (developer.ticktick.com) with the token Widgets Window saved
// when you connected TickTick (Settings → Accounts).
import AppKit
import SwiftUI

@MainActor
final class Habits: ObservableObject {
    struct Habit: Identifiable {
        let id: String
        let name: String
        let color: Color
        let goal: Double
        let unit: String
        var value: Double
        var done: Bool { value >= goal }
    }

    @Published var habits: [Habit] = []
    @Published var error: String?
    /// One entry per day for the graph, oldest first, ending today.
    @Published var days: [GitHub.Day] = []
    /// Days in a row (up to today or yesterday) with at least one habit done.
    @Published var streak = 0
    /// Habit id → date stamp (yyyymmdd) → value checked in.
    @Published private(set) var history: [String: [Int: Double]] = [:]
    /// How far back check-ins are read: a year, so the streak can be long.
    static let weeks = 54
    private var lastFetch = Date.distantPast
    private var failures = 0
    private let base = "https://api.ticktick.com/open/v1"

    var doneCount: Int { habits.filter(\.done).count }

    func tick(maxAge: Double = 5 * 60) {
        if Date().timeIntervalSince(lastFetch) >= maxAge { refresh() }
    }

    static var todayStamp: Int { stamp(Date()) }

    static func stamp(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return c.year! * 10000 + c.month! * 100 + c.day!
    }

    /// The last `n` days, oldest first.
    static func lastDays(_ n: Int) -> [Date] {
        let today = Calendar.current.startOfDay(for: Date())
        return (0..<n).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
    }

    func value(_ habit: Habit, on date: Date) -> Double { history[habit.id]?[Self.stamp(date)] ?? 0 }

    func refresh() {
        guard !Demo.isOn else { return }
        lastFetch = Date()
        guard let token = Keychain.get(.ticktick) else { error = "Connect TickTick"; habits = []; return }
        Task {
            do {
                let list = try await get("/habit", token) as? [[String: Any]] ?? []
                var habits: [Habit] = list.compactMap { h in
                    guard let id = h["id"] as? String, let name = h["name"] as? String else { return nil }
                    if let status = h["status"] as? Int, status != 0 { return nil }   // archived
                    return Habit(id: id, name: name, color: Color(hex: h["color"] as? String) ?? .green,
                                 goal: (h["goal"] as? Double) ?? 1, unit: (h["unit"] as? String) ?? "", value: 0)
                }
                var history: [String: [Int: Double]] = [:]
                if !habits.isEmpty {
                    let ids = habits.map(\.id).joined(separator: ",")
                    let from = Self.stamp(Self.lastDays(Self.weeks * 7).first!), to = Self.todayStamp
                    let checkins = try await get("/habit/checkins?habitIds=\(ids)&from=\(from)&to=\(to)", token)
                    history = Self.history(in: checkins)
                    for i in habits.indices { habits[i].value = history[habits[i].id]?[to] ?? 0 }
                }
                failures = 0
                self.habits = habits
                self.history = history
                rebuildGraph()
                error = nil
            } catch {
                // Right after launch or wake macOS can report "offline" for a moment. Keep
                // what we had, retry in a few seconds, and only say offline if it keeps failing.
                failures += 1
                if self.habits.isEmpty && failures >= 3 { self.error = "TickTick offline" }
                lastFetch = Date().addingTimeInterval(-5 * 60 + min(30, 4 * Double(failures)))
            }
        }
    }

    /// Sample habits and check-ins for `--demo`.
    func loadDemo(_ habits: [Habit], history: [String: [Int: Double]]) {
        self.habits = habits
        self.history = history
        error = nil
        rebuildGraph()
    }

    private func rebuildGraph() {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let total = habits.count
        days = Self.lastDays(Self.weeks * 7).map { date in
            let done = habits.filter { value($0, on: date) >= $0.goal }.count
            let level = done == 0 || total == 0 ? 0 : max(1, min(4, Int((4 * Double(done) / Double(total)).rounded(.up))))
            return GitHub.Day(date: df.string(from: date), count: done, level: level)
        }
        var run = 0
        for (i, d) in days.reversed().enumerated() {
            if d.count > 0 { run += 1 } else if i > 0 { break }   // today can still be empty
        }
        streak = run
    }

    /// Stamps (habit id + day) with a check-in still on its way to TickTick.
    @Published private(set) var pending: Set<String> = []

    func isDone(_ habit: Habit, on date: Date) -> Bool { value(habit, on: date) >= habit.goal }

    /// Check in (or undo) a habit for a day, today by default. The square changes at once;
    /// if TickTick refuses, it goes back and the error shows for a few seconds.
    func toggle(_ habit: Habit, on date: Date = Date()) {
        guard let token = Keychain.get(.ticktick) else { error = "Connect TickTick"; return }
        let stamp = Self.stamp(date)
        let key = "\(habit.id)@\(stamp)"
        guard !pending.contains(key), date <= Date() else { return }
        let old = value(habit, on: date)
        let newValue = old >= habit.goal ? 0 : habit.goal
        set(habit.id, stamp, newValue)
        pending.insert(key)
        Task {
            var req = URLRequest(url: URL(string: base + "/habit/\(habit.id)/checkin")!)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["stamp": stamp, "value": newValue, "goal": habit.goal])
            let status = ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode ?? 0
            pending.remove(key)
            if (200..<300).contains(status) {
                lastFetch = Date().addingTimeInterval(-5 * 60 + 20)   // re-read soon, not on every click
            } else {
                set(habit.id, stamp, old)
                flash(status == 0 ? "TickTick offline: not saved" : "TickTick refused the check-in (\(status))")
            }
        }
    }

    /// Error text shown under the habits.
    @Published var saveError: String?

    private func flash(_ message: String) {
        saveError = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            if self?.saveError == message { self?.saveError = nil }
        }
    }

    private func set(_ id: String, _ stamp: Int, _ v: Double) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            history[id, default: [:]][stamp] = v
            if stamp == Self.todayStamp, let i = habits.firstIndex(where: { $0.id == id }) { habits[i].value = v }
            rebuildGraph()
        }
    }

    private func get(_ path: String, _ token: String) async throws -> Any {
        var req = URLRequest(url: URL(string: base + path)!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw NSError(domain: "TickTick", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code) for \(path.prefix(20))"]) }
        return try JSONSerialization.jsonObject(with: data)
    }

    /// The check-ins response is read loosely: `[{habitId, checkins}]`, `{habitId: [checkin]}`
    /// or `[checkin with habitId]`.
    private static func history(in json: Any) -> [String: [Int: Double]] {
        var out: [String: [Int: Double]] = [:]
        func take(_ c: [String: Any], _ habitId: String?) {
            guard let id = habitId ?? c["habitId"] as? String,
                  let s = (c["stamp"] as? Int) ?? Int(c["stamp"] as? String ?? "") else { return }
            let status = c["status"] as? Int
            let v = (c["value"] as? Double) ?? (status == 2 ? 1 : 0)
            out[id, default: [:]][s] = max(out[id]?[s] ?? 0, v)
        }
        if let dict = json as? [String: Any] {
            for (key, v) in dict {
                if let list = v as? [[String: Any]] { list.forEach { take($0, key) } }
                else if let inner = v as? [String: Any] { take(inner, key) }
            }
        } else if let list = json as? [[String: Any]] {
            for entry in list {
                // `[{habitId, checkins: [checkin]}]`, which is what the Open API returns today.
                if let nested = entry["checkins"] as? [[String: Any]] {
                    nested.forEach { take($0, entry["habitId"] as? String) }
                } else {
                    take(entry, nil)
                }
            }
        }
        return out
    }
}

extension Color {
    init?(hex: String?) {
        guard var h = hex?.trimmingCharacters(in: .whitespaces), !h.isEmpty else { return nil }
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = Int(h, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}
