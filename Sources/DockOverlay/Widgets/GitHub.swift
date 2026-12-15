// GitHub contributions as a mini heatmap, plus unread notifications.
//
// With the token Widgets Window saved (Settings → GitHub) it uses the GraphQL API and the
// notifications API. Without one, it reads the public contribution graph of
// `defaults write app.dockyard.tile.overlay githubUser <login>`.
import AppKit
import SwiftUI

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
        lastFetch = Date()
        Task {
            do {
                if let token = DockyardKeychain.token("github") {
                    try await loadWithToken(token)
                } else if let user = UserDefaults.standard.string(forKey: "githubUser"), !user.isEmpty {
                    login = user
                    notifications = nil
                    try await loadPublic(user)
                } else {
                    error = "Set githubUser"
                    return
                }
                error = nil
            } catch {
                self.error = "GitHub offline"
                lastFetch = Date().addingTimeInterval(-9 * 60)
            }
        }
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
        let (data, _) = try await URLSession.shared.data(for: req)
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

/// Contribution squares, newest week on the right.
struct Heatmap: View {
    let days: [GitHub.Day]
    let rows: Int = 7

    var body: some View {
        Canvas { g, size in
            let gap = max(1, size.height / 26)
            let cell = (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            let columns = Int((size.width + gap) / (cell + gap))
            guard !days.isEmpty, columns > 0 else { return }
            // Align weeks so the last column ends on today (weeks start on Sunday).
            let lastWeekday = Self.weekday(days.last!.date)
            let total = (columns - 1) * rows + lastWeekday + 1
            let shown = days.suffix(total)
            let start = total - shown.count
            let x0 = size.width - CGFloat(columns) * (cell + gap) + gap
            for (i, day) in shown.enumerated() {
                let k = i + start
                let rect = CGRect(x: x0 + CGFloat(k / rows) * (cell + gap), y: CGFloat(k % rows) * (cell + gap), width: cell, height: cell)
                g.fill(Path(roundedRect: rect, cornerRadius: cell * 0.25), with: .color(Self.color(day.level)))
            }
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

struct GitHubWidget: View {
    @ObservedObject var gh: GitHub
    let s: CGFloat
    var body: some View {
        WidgetCard(s: s, padding: 7 * s) {
            HStack(spacing: 7 * s) {
                VStack(alignment: .leading, spacing: 0) {
                    if let e = gh.error {
                        Text(e).font(.system(size: 9 * s, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                            .lineLimit(2).frame(width: 40 * s, alignment: .leading)
                    } else {
                        Text("\(gh.today)").font(.system(size: 18 * s, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Text("today").font(.system(size: 8 * s, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                        if let n = gh.notifications, n > 0 {
                            Label("\(n)", systemImage: "bell.fill").font(.system(size: 8 * s, weight: .bold)).foregroundStyle(.orange)
                        }
                    }
                }
                .fixedSize()
                Heatmap(days: gh.days).padding(.vertical, 6 * s)
            }
        }
    }
}

struct GitHubDetail: View {
    @ObservedObject var gh: GitHub
    var body: some View {
        DetailCard(title: gh.login.isEmpty ? "GitHub" : "GitHub · \(gh.login)",
                   action: ("Open GitHub", { Apps.open(url: gh.notifications != nil ? "https://github.com/notifications" : "https://github.com/\(gh.login)") })) {
            if let e = gh.error {
                Text(e == "Set githubUser"
                     ? "Sign in to GitHub in Widgets Window, or run:\ndefaults write app.dockyard.tile.overlay githubUser <login>"
                     : e)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            HStack(spacing: 18) {
                stat("\(gh.today)", "today")
                stat("\(gh.streak)", gh.streak == 1 ? "day streak" : "days streak")
                stat("\(gh.total)", "this year")
                if let n = gh.notifications { stat("\(n)", "unread") }
            }
            Heatmap(days: gh.days).frame(height: 62)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 18, weight: .bold, design: .rounded))
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }
}
