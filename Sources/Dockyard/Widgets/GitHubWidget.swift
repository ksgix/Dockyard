import SwiftUI

@MainActor
final class GitHubStore: ObservableObject {
    static let shared = GitHubStore()

    struct Issue: Decodable, Identifiable {
        let id: Int
        let number: Int
        let title: String
        let html_url: String
        let repository_url: String
        var repo: String { repository_url.components(separatedBy: "/repos/").last ?? "" }
    }

    struct Note: Decodable, Identifiable {
        struct Subject: Decodable { let title: String; let type: String; let url: String? }
        struct Repo: Decodable { let full_name: String; let html_url: String }
        let id: String
        let reason: String
        let subject: Subject
        let repository: Repo

        var webURL: String {
            guard let api = subject.url else { return repository.html_url }
            return api
                .replacingOccurrences(of: "https://api.github.com/repos/", with: "https://github.com/")
                .replacingOccurrences(of: "/pulls/", with: "/pull/")
        }
    }

    struct ContributionDay: Identifiable { let id: String; let count: Int }

    @Published var login: String?
    @Published var reviewRequests: [Issue] = []
    @Published var myPRs: [Issue] = []
    @Published var assigned: [Issue] = []
    @Published var notifications: [Note] = []
    @Published var contributions: [ContributionDay] = []
    @Published var totalContributions = 0
    @Published var error: String?
    @Published var hasToken = Keychain.get(.github) != nil

    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard let token = Keychain.get(.github) else {
            hasToken = false
            return
        }
        hasToken = true
        Task {
            do {
                async let rr = search("is:open is:pr review-requested:@me archived:false", token)
                async let mine = search("is:open is:pr author:@me archived:false", token)
                async let asg = search("is:open is:issue assignee:@me archived:false", token)
                async let notes: [Note] = get("https://api.github.com/notifications?per_page=30", token)
                reviewRequests = try await rr
                myPRs = try await mine
                assigned = try await asg
                notifications = try await notes
                error = nil
                try? await loadContributions(token)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func request(_ url: String, _ token: String) -> URLRequest {
        var r = URLRequest(url: URL(string: url)!)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        return r
    }

    private func get<T: Decodable>(_ url: String, _ token: String) async throws -> T {
        let (data, resp) = try await URLSession.shared.data(for: request(url, token))
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw NSError(domain: "GitHub", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "GitHub returned HTTP \(http.statusCode)"])
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func search(_ q: String, _ token: String) async throws -> [Issue] {
        struct R: Decodable { let items: [Issue] }
        var c = URLComponents(string: "https://api.github.com/search/issues")!
        c.queryItems = [.init(name: "q", value: q), .init(name: "per_page", value: "20"), .init(name: "sort", value: "updated")]
        let r: R = try await get(c.url!.absoluteString, token)
        return r.items
    }

    private func loadContributions(_ token: String) async throws {
        struct R: Decodable {
            struct D: Decodable { let viewer: V }
            struct V: Decodable { let login: String; let contributionsCollection: C }
            struct C: Decodable { let contributionCalendar: Cal }
            struct Cal: Decodable { let totalContributions: Int; let weeks: [W] }
            struct W: Decodable { let contributionDays: [Day] }
            struct Day: Decodable { let date: String; let contributionCount: Int }
            let data: D
        }
        let query = "query { viewer { login contributionsCollection { contributionCalendar { totalContributions weeks { contributionDays { date contributionCount } } } } } }"
        var r = request("https://api.github.com/graphql", token)
        r.httpMethod = "POST"
        r.httpBody = try JSONSerialization.data(withJSONObject: ["query": query])
        let (data, _) = try await URLSession.shared.data(for: r)
        let decoded = try JSONDecoder().decode(R.self, from: data)
        login = decoded.data.viewer.login
        let cal = decoded.data.viewer.contributionsCollection.contributionCalendar
        totalContributions = cal.totalContributions
        let days = cal.weeks.flatMap(\.contributionDays).suffix(7 * 17)
        contributions = days.map { ContributionDay(id: $0.date, count: $0.contributionCount) }
    }

    /// Pulls a token from the GitHub CLI if the user is logged in there.
    static func tokenFromGHCLI() -> String? {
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
}

struct GitHubWidget: View {
    @ObservedObject private var g = GitHubStore.shared

    var body: some View {
        WidgetTile(title: "GitHub", popoverWidth: 360) {
            HStack(spacing: 5) {
                Image(systemName: "arrow.triangle.pull").font(.system(size: 17, weight: .semibold))
                if g.hasToken {
                    VStack(alignment: .leading, spacing: 1) {
                        if !g.reviewRequests.isEmpty { CountBadge(count: g.reviewRequests.count, color: .orange) }
                        if !g.notifications.isEmpty { CountBadge(count: g.notifications.count, color: .blue) }
                    }
                }
            }
        } detail: {
            GitHubDetail()
        }
        .onAppear { g.start() }
    }
}

private struct GitHubDetail: View {
    @ObservedObject private var g = GitHubStore.shared

    var body: some View {
        if !g.hasToken {
            SetupHint(message: "Add a GitHub token (or import it from the GitHub CLI) in Settings → Accounts.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let e = g.error { Text(e).font(.caption).foregroundStyle(.red) }
                    if !g.contributions.isEmpty { contributionGrid }
                    list("Review requested", g.reviewRequests, color: .orange)
                    list("Your open PRs", g.myPRs, color: .green)
                    list("Assigned issues", g.assigned, color: .purple)
                    notifications
                }
            }
            .frame(maxHeight: 460)
            HStack {
                Button("Open GitHub") { Links.open("https://github.com") }.buttonStyle(.link)
                Spacer()
                Button { g.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless)
            }
        }
    }

    private var contributionGrid: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel("\(g.totalContributions) contributions this year\(g.login.map { " · @\($0)" } ?? "")")
            let maxCount = max(1, g.contributions.map(\.count).max() ?? 1)
            let weeks = stride(from: 0, to: g.contributions.count, by: 7).map {
                Array(g.contributions[$0..<min($0 + 7, g.contributions.count)])
            }
            HStack(spacing: 3) {
                ForEach(weeks.indices, id: \.self) { w in
                    VStack(spacing: 3) {
                        ForEach(weeks[w]) { d in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(d.count == 0 ? Color.primary.opacity(0.08)
                                      : Color.green.opacity(0.3 + 0.7 * Double(d.count) / Double(maxCount)))
                                .frame(width: 14, height: 14)
                                .help("\(d.count) on \(d.id)")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func list(_ title: String, _ items: [GitHubStore.Issue], color: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel("\(title) (\(items.count))")
                ForEach(items.prefix(8)) { i in
                    Button { Links.open(i.html_url) } label: {
                        HStack(alignment: .top, spacing: 6) {
                            Circle().fill(color).frame(width: 6, height: 6).padding(.top, 5)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(i.title).lineLimit(2)
                                Text("\(i.repo) #\(i.number)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var notifications: some View {
        if !g.notifications.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel("Notifications (\(g.notifications.count))")
                ForEach(g.notifications.prefix(10)) { n in
                    Button { Links.open(n.webURL) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(n.subject.title).lineLimit(2)
                            Text("\(n.repository.full_name) · \(n.reason.replacingOccurrences(of: "_", with: " "))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
