// GitHub contributions as a heatmap, plus unread notifications.
//
// With a token (Settings → Accounts) it uses the GraphQL and notifications APIs.
// Without one, it reads the public contribution graph of the username in Settings.
import AppKit
import SwiftUI

enum GitHubError: Error { case badToken }

@MainActor
final class GitHub: ObservableObject {
    struct Day { let date: String; let count: Int; let level: Int }

    @Published var login = ""
    @Published var days: [Day] = []
    @Published var notifications: Int?
    @Published var error: String?
    private var lastFetch = Date.distantPast

    var today: Int { days.last?.count ?? 0 }
    var total: Int { days.reduce(0) { $0 + $1.count } }
    var streak: Int {
        var d = days[...]
        if d.last?.level == 0 { d = d.dropLast() }   // today isn't over yet
        return d.reversed().prefix { $0.level > 0 }.count
    }

    func tick() {
        if Date().timeIntervalSince(lastFetch) >= 10 * 60 { refresh() }
    }

    func refresh() {
        guard !Demo.isOn else { return }
        lastFetch = Date()
        Task {
            do {
                if let token = Keychain.get(.github) {
                    try await loadWithToken(token)
                } else if let user = Optional(ConfigStore.shared.config.githubUser), !user.isEmpty {
                    login = user
                    notifications = nil
                    try await loadPublic(user)
                } else {
                    error = "Add your GitHub username"
                    return
                }
                error = nil
            } catch GitHubError.badToken {
                self.error = "GitHub token not accepted: check it in Settings → Accounts"
            } catch {
                self.error = "GitHub offline"
                lastFetch = Date().addingTimeInterval(-9 * 60)
            }
        }
    }

    /// Pulls a token from the GitHub CLI if you're signed in there.
    nonisolated static func tokenFromGHCLI() -> String? {
        for path in ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"] where FileManager.default.fileExists(atPath: path) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = ["auth", "token"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = Pipe()
            guard (try? p.run()) != nil else { continue }
            p.waitUntilExit()
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if p.terminationStatus == 0, let out, !out.isEmpty { return out }
        }
        return nil
    }

    private func loadWithToken(_ token: String) async throws {
        let query = """
        { viewer { login contributionsCollection { contributionCalendar { weeks { contributionDays {
          date contributionCount contributionLevel } } } } } }
        """
        var req = URLRequest(url: URL(string: "https://api.github.com/graphql")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["query": query])
        let (data, response) = try await URLSession.shared.data(for: req)
        if [401, 403].contains((response as? HTTPURLResponse)?.statusCode) { throw GitHubError.badToken }
        struct R: Decodable {
            struct D: Decodable { let viewer: V }
            struct V: Decodable { let login: String; let contributionsCollection: C }
            struct C: Decodable { let contributionCalendar: Cal }
            struct Cal: Decodable { let weeks: [W] }
            struct W: Decodable { let contributionDays: [Day] }
            struct Day: Decodable { let date: String; let contributionCount: Int; let contributionLevel: String }
            let data: D
        }
        let r = try JSONDecoder().decode(R.self, from: data)
        let levels = ["NONE": 0, "FIRST_QUARTILE": 1, "SECOND_QUARTILE": 2, "THIRD_QUARTILE": 3, "FOURTH_QUARTILE": 4]
        login = r.data.viewer.login
        days = r.data.viewer.contributionsCollection.contributionCalendar.weeks.flatMap(\.contributionDays).map {
            Day(date: $0.date, count: $0.contributionCount, level: levels[$0.contributionLevel] ?? 0)
        }

        var n = URLRequest(url: URL(string: "https://api.github.com/notifications?per_page=50")!)
        n.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (nd, _) = try await URLSession.shared.data(for: n)
        notifications = (try? JSONSerialization.jsonObject(with: nd) as? [Any])?.count
    }

    /// The public profile graph: <td data-date=… data-level=…> cells and <tool-tip> counts.
    private func loadPublic(_ user: String) async throws {
        guard let url = URL(string: "https://github.com/users/\(user)/contributions") else { return }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let html = String(decoding: data, as: UTF8.self)

        var counts: [String: Int] = [:]
        for m in html.matches(of: #/<tool-tip[^>]*for="([^"]+)"[^>]*>([^<]*)<\/tool-tip>/#) {
            counts[String(m.1)] = Int(m.2.prefix { $0.isNumber }) ?? 0
        }
        var out: [Day] = []
        for m in html.matches(of: #/<td[^>]*ContributionCalendar-day[^>]*>/#) {
            let tag = String(m.0)
            guard let date = tag.firstMatch(of: #/data-date="([0-9-]+)"/#)?.1,
                  let level = tag.firstMatch(of: #/data-level="(\d)"/#)?.1 else { continue }
            let id = tag.firstMatch(of: #/id="([^"]+)"/#).map { String($0.1) } ?? ""
            out.append(Day(date: String(date), count: counts[id] ?? 0, level: Int(level) ?? 0))
        }
        days = out.sorted { $0.date < $1.date }
    }
}

/// Contribution squares, newest week on the right: as many weeks as fit. The squares under
/// the pointer grow, and `picked` is the day it's on.
struct Heatmap: View {
    let days: [GitHub.Day]
    @Binding var picked: GitHub.Day?
    @State private var at = CGPoint.zero
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        GeometryReader { g in
            let grid = Grid(days: days, size: g.size)
            Squares(days: days, at: at, lift: over && !calm ? 1 : 0, margin: grid.cell)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        let day = grid.day(at: p)
                        if day?.date != picked?.date { picked = day }
                        guard !over || abs(p.x - at.x) + abs(p.y - at.y) > 0.5 else { return }
                        if !over { at = p }
                        withAnimation(.easeOut(duration: 0.12)) { at = p; over = true }
                    case .ended:
                        picked = nil
                        withAnimation(.easeOut(duration: 0.3)) { over = false }
                    }
                }
        }
    }

    /// Where each day goes.
    private struct Grid {
        let gap: CGFloat, cell: CGFloat, step: CGFloat
        let shown: ArraySlice<GitHub.Day>
        /// Empty squares before the first day.
        let start: Int
        static let rows = 7

        init(days: [GitHub.Day], size: CGSize) {
            let rows = Self.rows
            gap = max(1, size.height / 26)
            cell = max(1, (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows))
            let columns = max(0, Int((size.width + gap) / (cell + gap)))
            // Align weeks so the last column ends on today (weeks start on Sunday).
            let total = columns > 0 && !days.isEmpty ? (columns - 1) * rows + Heatmap.weekday(days.last!.date) + 1 : 0
            shown = days.suffix(total)
            start = total - shown.count
            // The weeks spread out to fill the width exactly.
            step = columns > 1 ? (size.width - cell) / CGFloat(columns - 1) : cell + gap
        }

        func rect(_ i: Int) -> CGRect {
            let k = i + start
            return CGRect(x: CGFloat(k / Self.rows) * step, y: CGFloat(k % Self.rows) * (cell + gap), width: cell, height: cell)
        }

        func day(at p: CGPoint) -> GitHub.Day? {
            guard p.x >= 0, p.y >= 0 else { return nil }
            let i = Int(p.x / step) * Self.rows + min(Self.rows - 1, Int(p.y / (cell + gap))) - start
            return shown.indices.contains(shown.startIndex + i) ? shown[shown.startIndex + i] : nil
        }
    }

    private struct Squares: View, Animatable {
        let days: [GitHub.Day]
        var at: CGPoint
        var lift: CGFloat
        /// Room around the squares, for today's outline and glow and for the ones that grow.
        let margin: CGFloat
        var animatableData: AnimatablePair<CGPoint.AnimatableData, CGFloat> {
            get { .init(at.animatableData, lift) }
            set { at.animatableData = newValue.first; lift = newValue.second }
        }

        var body: some View {
            Canvas { g, size in
                let grid = Grid(days: days, size: CGSize(width: size.width - margin * 2, height: size.height - margin * 2))
                let cell = grid.cell
                var g = g
                g.translateBy(x: margin, y: margin)
                for (i, day) in grid.shown.enumerated() {
                    var rect = grid.rect(i)
                    let near = lift * max(0, 1 - hypot(rect.midX - at.x, rect.midY - at.y) / (cell * 3))
                    rect = rect.insetBy(dx: -cell * 0.16 * near, dy: -cell * 0.16 * near)
                    let path = Path(roundedRect: rect, cornerRadius: cell * 0.25)
                    let today = i == grid.shown.count - 1
                    if today, day.level > 0 {
                        // Today glows when there's something on it.
                        var glow = g
                        glow.addFilter(.shadow(color: Heatmap.color(4).opacity(0.9), radius: cell * 0.8))
                        glow.fill(path, with: .color(Heatmap.color(day.level)))
                    } else {
                        g.fill(path, with: .color(Heatmap.color(day.level)))
                    }
                    if near > 0.01 { g.fill(path, with: .color(.white.opacity(0.22 * near))) }
                    if today {
                        g.stroke(Path(roundedRect: rect.insetBy(dx: -0.5, dy: -0.5), cornerRadius: cell * 0.3),
                                 with: .color(.white.opacity(0.55)), lineWidth: max(0.5, cell * 0.12))
                    }
                }
            }
            .padding(-margin)
        }
    }

    static func color(_ level: Int) -> Color {
        switch level {
        case 1: Color(red: 0.05, green: 0.27, blue: 0.16)
        case 2: Color(red: 0.0, green: 0.43, blue: 0.2)
        case 3: Color(red: 0.15, green: 0.65, blue: 0.25)
        case 4: Color(red: 0.22, green: 0.83, blue: 0.33)
        default: Color.white.opacity(0.09)
        }
    }

    static func weekday(_ date: String) -> Int {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.timeZone = TimeZone(identifier: "UTC")
        guard let d = df.date(from: date) else { return 6 }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal.component(.weekday, from: d) - 1   // Sunday = 0
    }
}
