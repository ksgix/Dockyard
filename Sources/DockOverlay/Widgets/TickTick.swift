// TickTick habits: today's progress as rings; check in from the mini window.
// Uses the official Open API (developer.ticktick.com) with the token Widgets Window saved
// when you connected TickTick (Settings → TickTick).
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
    private var lastFetch = Date.distantPast
    private let base = "https://api.ticktick.com/open/v1"

    var doneCount: Int { habits.filter(\.done).count }

    func tick() {
        if Date().timeIntervalSince(lastFetch) >= 5 * 60 { refresh() }
    }

    static var todayStamp: Int {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return c.year! * 10000 + c.month! * 100 + c.day!
    }

    func refresh() {
        lastFetch = Date()
        guard let token = DockyardKeychain.token("ticktick") else { error = "Connect TickTick in Widgets Window"; habits = []; return }
        Task {
            do {
                let list = try await get("/habit", token) as? [[String: Any]] ?? []
                var habits: [Habit] = list.compactMap { h in
                    guard let id = h["id"] as? String, let name = h["name"] as? String else { return nil }
                    if let status = h["status"] as? Int, status != 0 { return nil }   // archived
                    return Habit(id: id, name: name, color: Color(hex: h["color"] as? String) ?? .green,
                                 goal: (h["goal"] as? Double) ?? 1, unit: (h["unit"] as? String) ?? "", value: 0)
                }
                if !habits.isEmpty {
                    let ids = habits.map(\.id).joined(separator: ",")
                    let stamp = Self.todayStamp
                    let checkins = try await get("/habit/checkins?habitIds=\(ids)&from=\(stamp)&to=\(stamp)", token)
                    let values = Self.values(in: checkins, stamp: stamp)
                    for i in habits.indices { habits[i].value = values[habits[i].id] ?? 0 }
                }
                self.habits = habits
                error = nil
            } catch {
                self.error = "TickTick offline"
                lastFetch = Date().addingTimeInterval(-4 * 60)
            }
        }
    }

    /// Check in (or undo) today's value for a habit.
    func toggle(_ habit: Habit) {
        guard let token = DockyardKeychain.token("ticktick"),
              let i = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        let newValue = habit.done ? 0 : habit.goal
        habits[i].value = newValue
        Task {
            var req = URLRequest(url: URL(string: base + "/habit/\(habit.id)/checkin")!)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["stamp": Self.todayStamp, "value": newValue, "goal": habit.goal])
            _ = try? await URLSession.shared.data(for: req)
            refresh()
        }
    }

    private func get(_ path: String, _ token: String) async throws -> Any {
        var req = URLRequest(url: URL(string: base + path)!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONSerialization.jsonObject(with: data)
    }

    /// The check-ins response is read loosely: either `{habitId: [checkin]}` or `[checkin with habitId]`.
    private static func values(in json: Any, stamp: Int) -> [String: Double] {
        var out: [String: Double] = [:]
        func take(_ c: [String: Any], _ habitId: String?) {
            guard let id = habitId ?? c["habitId"] as? String else { return }
            let s = (c["stamp"] as? Int) ?? Int(c["stamp"] as? String ?? "") ?? stamp
            guard s == stamp else { return }
            let status = c["status"] as? Int
            out[id] = max(out[id] ?? 0, (c["value"] as? Double) ?? (status == 2 ? 1 : 0))
        }
        if let dict = json as? [String: Any] {
            for (key, v) in dict {
                if let list = v as? [[String: Any]] { list.forEach { take($0, key) } }
                else if let inner = v as? [String: Any] { take(inner, key) }
            }
        } else if let list = json as? [[String: Any]] {
            list.forEach { take($0, nil) }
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

struct HabitRing: View {
    let progress: Double
    let color: Color
    let width: CGFloat
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.22), lineWidth: width)
            Circle().trim(from: 0, to: min(1, progress)).stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if progress >= 1 {
                Image(systemName: "checkmark").font(.system(size: width * 1.6, weight: .heavy)).foregroundStyle(color)
            }
        }
    }
}

struct HabitsWidget: View {
    @ObservedObject var h: Habits
    let s: CGFloat
    var body: some View {
        WidgetCard(s: s, padding: 8 * s) {
            HStack(spacing: 7 * s) {
                VStack(alignment: .leading, spacing: 0) {
                    if h.habits.isEmpty {
                        Image(systemName: "checkmark.circle").font(.system(size: 15 * s, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                        Text(h.error == nil ? "No habits" : "Connect").font(.system(size: 8 * s, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                    } else {
                        Text("\(h.doneCount)/\(h.habits.count)").font(.system(size: 16 * s, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Text("habits").font(.system(size: 8 * s, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                    }
                }
                .fixedSize()
                Spacer(minLength: 0)
                HStack(spacing: 5 * s) {
                    ForEach(h.habits.prefix(4)) { habit in
                        HabitRing(progress: habit.value / max(habit.goal, 0.001), color: habit.color, width: 3 * s)
                            .frame(width: 19 * s, height: 19 * s)
                    }
                    if h.habits.isEmpty {
                        ForEach(0..<3, id: \.self) { _ in HabitRing(progress: 0, color: .white, width: 3 * s).frame(width: 19 * s, height: 19 * s).opacity(0.4) }
                    }
                }
            }
        }
    }
}

struct HabitsDetail: View {
    @ObservedObject var h: Habits
    var body: some View {
        DetailCard(title: "Habits · Today", action: ("Open TickTick", { Apps.open("com.TickTick.task.mac") })) {
            if let e = h.error {
                Text(e == "Connect TickTick in Widgets Window"
                     ? "Connect TickTick in Widgets Window (Settings → TickTick). Dock Overlay reads the same sign-in."
                     : e)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else if h.habits.isEmpty {
                Text("No active habits.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(h.habits) { habit in
                Button { h.toggle(habit) } label: {
                    HStack(spacing: 10) {
                        HabitRing(progress: habit.value / max(habit.goal, 0.001), color: habit.color, width: 3).frame(width: 22, height: 22)
                        Text(habit.name).font(.system(size: 13, weight: .medium)).strikethrough(habit.done, color: .secondary)
                        Spacer()
                        if habit.goal > 1 {
                            Text("\(Int(habit.value))/\(Int(habit.goal)) \(habit.unit)").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
