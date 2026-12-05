// Screen time for today, by app.
//
// macOS has no public API for its own Screen Time numbers, so Dock Overlay keeps its
// own: every 5 s while you're active (input in the last 2 minutes, screen unlocked) it
// adds the time to the frontmost app. Totals are saved per day in
// ~/Library/Application Support/DockOverlay/screentime-YYYY-MM-DD.json, so they
// survive restarts, but time while Dock Overlay isn't running isn't counted.
import AppKit
import SwiftUI

@MainActor
final class ScreenTime: ObservableObject {
    @Published var seconds: [String: Int] = [:]   // bundle ID → seconds today
    private var day = ScreenTime.dayKey()
    private var lastTick = Date()
    private var lastSave = Date.distantPast

    var total: Int { seconds.values.reduce(0, +) }
    var top: [(id: String, seconds: Int)] { seconds.sorted { $0.value > $1.value }.map { ($0.key, $0.value) } }

    init() { seconds = Self.load(day) }

    func tick() {
        let now = Date()
        let elapsed = Int(now.timeIntervalSince(lastTick).rounded())
        guard elapsed >= 5 else { return }
        lastTick = now

        if Self.dayKey() != day {   // midnight: start a new day
            save()
            day = Self.dayKey()
            seconds = [:]
        }
        let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
        let locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
        // Only real apps: background agents (permission prompts, menu-bar helpers) don't count.
        if idle < 120, !locked, let front = NSWorkspace.shared.frontmostApplication, front.activationPolicy == .regular,
           let app = front.bundleIdentifier {
            seconds[app, default: 0] += min(elapsed, 30)
        }
        if now.timeIntervalSince(lastSave) >= 60 { save() }
    }

    private static func dayKey() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: Date())
    }

    private static func url(_ day: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DockOverlay")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("screentime-\(day).json")
    }

    private static func load(_ day: String) -> [String: Int] {
        guard let data = try? Data(contentsOf: url(day)) else { return [:] }
        return (try? JSONDecoder().decode([String: Int].self, from: data)) ?? [:]
    }

    func save() {
        lastSave = Date()
        if let data = try? JSONEncoder().encode(seconds) { try? data.write(to: Self.url(day), options: .atomic) }
    }

    static let palette: [Color] = [.blue, .purple, .pink, .orange, .teal, .gray]
}

/// One bar split into the top apps' shares.
struct UsageBar: View {
    let parts: [Int]
    var body: some View {
        GeometryReader { g in
            let total = max(1, parts.reduce(0, +))
            HStack(spacing: 1) {
                ForEach(Array(parts.enumerated()), id: \.offset) { i, v in
                    Rectangle().fill(ScreenTime.palette[min(i, ScreenTime.palette.count - 1)])
                        .frame(width: max(1, g.size.width * CGFloat(v) / CGFloat(total) - 1))
                }
            }
            .clipShape(Capsule())
        }
    }
}

struct ScreenTimeWidget: View {
    @ObservedObject var st: ScreenTime
    let s: CGFloat
    var body: some View {
        let top = st.top
        WidgetCard(s: s, padding: 8 * s) {
            HStack(spacing: 7 * s) {
                Image(systemName: "hourglass").font(.system(size: 14 * s, weight: .semibold)).foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 3 * s) {
                    HStack(alignment: .firstTextBaseline, spacing: 4 * s) {
                        Text(st.total.durationText).font(.system(size: 14 * s, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Spacer(minLength: 0)
                        ForEach(top.prefix(3), id: \.id) { app in
                            if let icon = Apps.icon(app.id) { Image(nsImage: icon).resizable().frame(width: 11 * s, height: 11 * s) }
                        }
                    }
                    UsageBar(parts: Self.parts(top)).frame(height: 4 * s)
                }
            }
        }
    }

    static func parts(_ top: [(id: String, seconds: Int)]) -> [Int] {
        let head = top.prefix(5).map(\.seconds)
        let rest = top.dropFirst(5).reduce(0) { $0 + $1.seconds }
        return rest > 0 ? head + [rest] : head
    }
}

struct ScreenTimeDetail: View {
    @ObservedObject var st: ScreenTime
    var body: some View {
        let top = st.top
        DetailCard(title: "Screen Time · Today") {
            Text(st.total.durationText).font(.system(size: 30, weight: .bold, design: .rounded))
            UsageBar(parts: ScreenTimeWidget.parts(top)).frame(height: 7)
            VStack(spacing: 7) {
                ForEach(Array(top.prefix(6).enumerated()), id: \.offset) { i, app in
                    HStack(spacing: 8) {
                        Circle().fill(ScreenTime.palette[min(i, 5)]).frame(width: 7, height: 7)
                        if let icon = Apps.icon(app.id) { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                        Text(Apps.name(app.id)).font(.system(size: 12)).lineLimit(1)
                        Spacer()
                        Text(app.seconds.durationText).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            Text("Counted by Dock Overlay while it runs (macOS doesn't share its own Screen Time).")
                .font(.system(size: 10)).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
