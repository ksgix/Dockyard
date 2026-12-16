// Slack, builds, deployments, errors, visitors, containers and the lights.
import Network
import SwiftUI

extension Catalog {
    static let workWidgets: [WidgetSpec] = [
        .fed("slack", "Slack mentions", "number", .code, "The newest messages that mention you", size: (4, 4), least: (3, 2), most: (8, 9), scales: false, keywords: "slack chat messages work team",
             services: { _ in [.slack] }, SlackFeed.self) { f, _ in SlackTile(feed: f) },
        .fed("builds", "Builds", "hammer.fill", .code, "The last runs of GitHub Actions or GitLab CI", size: (4, 4), least: (3, 2), most: (8, 9), scales: false, keywords: "github actions gitlab ci pipelines tests continuous integration",
             options: [.choice("from", "From", [("github", "GitHub Actions"), ("gitlab", "GitLab CI")]), .text("repos", "Projects", "owner/name; owner/other", note: "With semicolons between them.")],
             services: { [$0["from"] == "gitlab" ? .gitlab : .github] }, BuildFeed.self, key: { $0["from"] + "|" + $0["repos"] }) { f, _ in RunsTile(title: "Builds", feed: f) },
        .fed("vercel", "Vercel", "triangle.fill", .code, "Your latest deployments", size: (4, 4), least: (3, 2), most: (8, 9), scales: false, keywords: "vercel deployments website hosting next",
             services: { _ in [.vercel] }, DeployFeed.self) { f, _ in RunsTile(title: "Deployments", feed: f) },
        .fed("sentry", "Sentry", "ant.fill", .code, "Errors nobody has fixed yet, the newest first", size: (4, 4), least: (3, 2), most: (8, 9), scales: false, keywords: "sentry errors crashes bugs issues",
             services: { _ in [.sentry] }, SentryFeed.self) { f, _ in SentryTile(feed: f) },
        .fed("visitors", "Visitors", "person.3.fill", .code, "People on your website now, and the month", size: (4, 3), least: (3, 2), most: (8, 6), keywords: "plausible analytics website traffic",
             services: { _ in [.plausible] }, VisitorFeed.self) { f, _ in VisitorTile(feed: f) },
        .fed("docker", "Containers", "shippingbox.fill", .code, "What Docker runs on this Mac", size: (4, 3), least: (3, 2), most: (8, 8), scales: false, keywords: "docker orbstack colima podman containers",
             DockerFeed.self) { f, _ in DockerTile(feed: f) },
        .fed("lights", "Hue lights", "lightbulb.2.fill", .fun, "Your rooms. Click to switch, drag to dim", size: (4, 3), least: (2, 2), most: (8, 6), scales: false, keywords: "philips hue smart home lamps",
             services: { _ in [.hue] }, HueFeed.self) { f, _ in HueTile(feed: f) },
    ]
}

// MARK: - Slack

final class SlackFeed: Feed {
    struct Message: Identifiable, Equatable { let id: String, from: String, place: String, text: String, date: Date, link: String }
    @Published private(set) var messages: [Message] = []
    private var me: String?
    override var every: Double { 90 }
    override func forget() { super.forget(); me = nil; messages = [] }
    override func load() async throws {
        let h = ["Authorization": "Bearer " + (try Accounts.shared.need(.slack))]
        func ask(_ method: String, _ q: [String: String] = [:]) async throws -> JSON {
            let j = try await Web.json("https://slack.com/api/" + method, q, headers: h)
            if j["ok"].bool == true { return j }
            switch j["error"].string ?? "" {
            case "invalid_auth", "not_authed", "token_revoked", "token_expired", "account_inactive": throw Problem.refused(.slack)
            case "missing_scope", "not_allowed_token_type": throw Problem(text: "Slack needs a user token with the scope search:read.", account: .slack)
            default: throw URLError(.badServerResponse)
            }
        }
        if me == nil { me = try await ask("auth.test")["user_id"].string }
        messages = Self.read(try await ask("search.messages", ["query": "<@\(me ?? "")>", "sort": "timestamp", "count": "20"]))
    }
    nonisolated static func read(_ j: JSON) -> [Message] {
        j["messages"]["matches"].list.compactMap { m in
            guard let t = m["ts"].string, let s = Double(t) else { return nil }
            let place = m["channel"]["name"].string ?? ""
            return Message(id: t + (m["channel"]["id"].string ?? ""), from: (m["username"].string ?? "").nothing ?? "Someone", place: m["type"].string == "im" ? "Direct message" : "#" + place, text: plain(m["text"].string ?? ""), date: Date(timeIntervalSince1970: s), link: m["permalink"].string ?? "")
        }
    }
    /// "<@U12|ana> see <https://x.y|this> &amp; that" as "@ana see this & that".
    nonisolated static func plain(_ s: String) -> String {
        var s = s.replacingOccurrences(of: #"<@[A-Z0-9]+\|([^>]+)>"#, with: "@$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"<@[A-Z0-9]+>"#, with: "@you", options: .regularExpression)
        s = s.replacingOccurrences(of: #"<#[A-Z0-9]+\|([^>]*)>"#, with: "#$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"<[^>|]+\|([^>]+)>"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"<((?:https?|mailto):[^>]+)>"#, with: "$1", options: .regularExpression)
        return s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "\n", with: " ")
    }
    override func fill() {
        messages = [("Mara", "#harbour", "@you can you look at the crane drawing before lunch?", 4), ("Teo", "Direct message", "Thanks, that fixed it!", 38), ("Ines", "#design", "The new lamp icon is in. @you, what do you think?", 95), ("Okafor", "#general", "@you and Lena are on call this weekend", 320), ("Juno", "#trains", "Timetable is merged, @you can deploy", 1300)]
            .map { Message(id: $0.0, from: $0.0, place: $0.1, text: $0.2, date: Date().addingTimeInterval(-60 * Double($0.3)), link: "") }
    }
}

private struct SlackTile: View {
    let feed: SlackFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: "Mentions", help: "Open Slack") { Apps.open(url: "slack://open", yours: true) }
                if f.messages.isEmpty { Nothing(text: "Nobody has mentioned you.") } else {
                    Rows(items: f.messages, height: 62, gap: 4) { m in
                        HStack(alignment: .top, spacing: 11 * u) {
                            Face(name: m.from, size: 36, square: true)
                            VStack(alignment: .leading, spacing: 1 * u) {
                                HStack(spacing: 6 * u) {
                                    Text(m.from).font(.system(size: 13.5 * u, weight: .semibold)).lineLimit(1)
                                    Text(m.place).font(.system(size: 11.5 * u)).foregroundStyle(.quiet).lineLimit(1)
                                    Spacer(minLength: 0)
                                    Text(Dates.ago(m.date)).font(.system(size: 11.5 * u)).foregroundStyle(.quiet).fixedSize()
                                }
                                Text(m.text).font(.system(size: 13 * u)).lineLimit(2).opacity(0.88)
                            }
                        }
                        .frame(height: 62 * u, alignment: .top).opens(m.link)
                    }
                }
            }
        }
        .card()
    }
}

// MARK: - Builds and deployments

struct Run: Identifiable, Equatable {
    enum State { case good, bad, busy, waiting, off }
    let id: String, name: String, about: String, state: State, date: Date, link: String

    static func state(_ s: String) -> State {
        switch s.lowercased() {
        case "success", "ready": .good
        case "failure", "failed", "error", "timed_out", "startup_failure": .bad
        case "in_progress", "running", "building", "initializing": .busy
        case "queued", "pending", "waiting", "requested", "created", "preparing", "waiting_for_resource", "scheduled", "manual", "action_required", "blocked": .waiting
        default: .off
        }
    }
}

@MainActor protocol HasRuns: Feed { var runs: [Run] { get } }

final class BuildFeed: Feed, HasRuns {
    @Published private(set) var runs: [Run] = []
    override var every: Double { runs.contains { $0.state == .busy } ? 45 : 180 }
    override func load() async throws {
        let p = key.components(separatedBy: "|"), repos = titles(p.count > 1 ? p[1] : "").filter { $0.contains("/") }.prefix(6)
        guard !repos.isEmpty else { throw Problem(text: "Put projects like owner/name in this widget's options.") }
        var found: [Run] = []
        for r in repos {
            do {
                if p[0] == "gitlab" {
                    let t = Accounts.shared.value(.gitlab, "token"), id = r.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_."))) ?? r
                    found += Self.gitlab(try await Web.signedIn(.gitlab) { try await Web.json(Web.site(Accounts.shared.value(.gitlab, "url")) + "/api/v4/projects/\(id)/pipelines", ["per_page": "10"], headers: t.isEmpty ? [:] : ["PRIVATE-TOKEN": t]) }, r)
                } else {
                    guard r.range(of: #"^[\w.-]+/[\w.-]+$"#, options: .regularExpression) != nil else { continue }
                    let t = Keychain.get(.github)
                    found += Self.github(try await Web.json("https://api.github.com/repos/\(r)/actions/runs", ["per_page": "10"], headers: t.map { ["Authorization": "Bearer " + $0] } ?? [:]), r)
                }
            } catch let e as Web.Status where e.code == 404 { throw Problem(text: "There's no project called \(r), or the token may not see it.") }
        }
        runs = found.sorted { $0.date > $1.date }
    }
    nonisolated static func github(_ j: JSON, _ repo: String) -> [Run] {
        j["workflow_runs"].list.compactMap { r in
            guard let id = r["id"].string, let d = (r["run_started_at"].date ?? r["created_at"].date) else { return nil }
            return Run(id: id, name: r["display_title"].string ?? r["name"].string ?? repo, about: [repo.components(separatedBy: "/").last, r["head_branch"].string, r["name"].string].compactMap { $0 }.joined(separator: ", "), state: Run.state(r["conclusion"].string ?? r["status"].string ?? ""), date: d, link: r["html_url"].string ?? "")
        }
    }
    nonisolated static func gitlab(_ j: JSON, _ repo: String) -> [Run] {
        j.list.compactMap { r in
            guard let id = r["id"].string, let d = r["created_at"].date else { return nil }
            return Run(id: id, name: r["name"].string ?? "Pipeline \(id)", about: [repo.components(separatedBy: "/").last, r["ref"].string].compactMap { $0 }.joined(separator: ", "), state: Run.state(r["status"].string ?? ""), date: d, link: r["web_url"].string ?? "")
        }
    }
    override func fill() { runs = Self.sample("harbour") }
    nonisolated static func sample(_ n: String) -> [Run] {
        [("Draw the lighthouse at night", "\(n), main", Run.State.busy, 1), ("Faster timetable search", "\(n), main", .good, 46), ("Fix the ferry schedule", "\(n), ferries", .bad, 130), ("Fix the ferry schedule, again", "\(n), ferries", .good, 180), ("Update the crane library", "cranes, main", .good, 900), ("New lamp icons", "lamps, icons", .off, 2300)]
            .enumerated().map { Run(id: "\($0)", name: $1.0, about: $1.1, state: $1.2, date: Date().addingTimeInterval(-60 * Double($1.3)), link: "") }
    }
}

final class DeployFeed: Feed, HasRuns {
    @Published private(set) var runs: [Run] = []
    override var every: Double { runs.contains { $0.state == .busy } ? 20 : 120 }
    override func load() async throws {
        let h = ["Authorization": "Bearer " + (try Accounts.shared.need(.vercel))]
        runs = Self.read(try await Web.signedIn(.vercel) { try await Web.json("https://api.vercel.com/v6/deployments", ["limit": "20"], headers: h) })
    }
    nonisolated static func read(_ j: JSON) -> [Run] {
        j["deployments"].list.compactMap { d in
            guard let id = d["uid"].string, let t = d["created"].number else { return nil }
            let m = d["meta"]
            return Run(id: id, name: (m["githubCommitMessage"].string ?? m["gitlabCommitMessage"].string ?? m["bitbucketCommitMessage"].string ?? d["name"].string ?? "Deployment").components(separatedBy: "\n")[0],
                       about: [d["name"].string, m["githubCommitRef"].string ?? m["gitlabCommitRef"].string, d["target"].string == "production" ? "production" : nil].compactMap { $0 }.joined(separator: ", "),
                       state: Run.state(d["state"].string ?? d["readyState"].string ?? ""), date: Date(timeIntervalSince1970: t / 1000), link: d["inspectorUrl"].string ?? "https://" + (d["url"].string ?? "vercel.com"))
        }
    }
    override func fill() { runs = BuildFeed.sample("harbour-site") }
}

private struct RunsTile<F: HasRuns>: View {
    let title: String, feed: F
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: title)
                if f.runs.isEmpty { Nothing(text: "Nothing has run yet.") } else {
                    Rows(items: f.runs, height: 46, gap: 6) { r in
                        HStack(spacing: 11 * u) {
                            Dot(state: r.state).frame(width: 20 * u, height: 20 * u)
                            VStack(alignment: .leading, spacing: 1 * u) {
                                Text(r.name).font(.system(size: 14 * u, weight: .medium)).lineLimit(1)
                                Text(r.about).font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1)
                            }
                            Spacer(minLength: 4 * u)
                            Text(Dates.ago(r.date)).font(.system(size: 12 * u)).foregroundStyle(.quiet).monospacedDigit()
                        }
                        .frame(height: 46 * u).opens(r.link)
                    }
                }
            }
        }
        .card()
    }

    private struct Dot: View {
        let state: Run.State
        @Environment(\.unit) private var u
        var body: some View {
            switch state {
            case .good: Image(systemName: "checkmark.circle.fill").font(.system(size: 18 * u)).foregroundStyle(Palette.green).accessibilityLabel("Done")
            case .bad: Image(systemName: "xmark.circle.fill").font(.system(size: 18 * u)).foregroundStyle(Palette.red).accessibilityLabel("Failed")
            case .busy: Looping(loop: "spin", speed: 1) { Circle().trim(from: 0.1, to: 0.75).stroke(Palette.yellow, style: StrokeStyle(lineWidth: 2.5 * u, lineCap: .round)).padding(2 * u) }.accessibilityLabel("Running")
            case .waiting: Image(systemName: "clock.fill").font(.system(size: 17 * u)).foregroundStyle(Palette.blue).accessibilityLabel("Waiting")
            case .off: Image(systemName: "minus.circle.fill").font(.system(size: 18 * u)).foregroundStyle(.white.opacity(0.4)).accessibilityLabel("Stopped")
            }
        }
    }
}

// MARK: - Sentry

final class SentryFeed: Feed {
    struct Issue: Identifiable, Equatable { let id: String, title: String, place: String, count: Int, people: Int, date: Date, link: String, past: [Double] }
    @Published private(set) var issues: [Issue] = []
    override var every: Double { 180 }
    override func load() async throws {
        let org = try Accounts.shared.need(.sentry, "org"), h = ["Authorization": "Bearer " + (try Accounts.shared.need(.sentry))]
        guard let o = org.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) else { throw Problem.refused(.sentry) }
        issues = Self.read(try await Web.signedIn(.sentry) { try await Web.json("https://sentry.io/api/0/organizations/\(o)/issues/", ["query": "is:unresolved", "statsPeriod": "24h", "limit": "25", "sort": "date"], headers: h) })
    }
    nonisolated static func read(_ j: JSON) -> [Issue] {
        j.list.compactMap { i in
            guard let id = i["id"].string, let t = i["title"].string else { return nil }
            return Issue(id: id, title: t, place: [i["project"]["name"].string ?? i["project"]["slug"].string, i["culprit"].string?.nothing].compactMap { $0 }.joined(separator: ", "), count: i["count"].int ?? 0, people: i["userCount"].int ?? 0,
                         date: i["lastSeen"].date ?? Date(), link: i["permalink"].string ?? "", past: i["stats"]["24h"].list.compactMap { $0[1].number })
        }
    }
    override func fill() {
        issues = [("Timetable is empty after midnight", "harbour", 412, 96, 3), ("Lamp colour isn't a number", "lamps", 87, 12, 22), ("Can't read the tide table", "harbour", 41, 30, 64), ("Crane turned too far", "cranes", 9, 2, 300), ("No such platform", "trains", 3, 3, 900)]
            .enumerated().map { i, x in Issue(id: "\(i)", title: x.0, place: x.1, count: x.2, people: x.3, date: Date().addingTimeInterval(-60 * Double(x.4)), link: "", past: wave(24, Double(x.2) / 20, Double(x.2) / 34, 2.5 + Double(i)).map { max(0, $0) }) }
    }
}

private struct SentryTile: View {
    let feed: SentryFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: "Open errors", help: "Open Sentry") { Apps.open(url: "https://sentry.io/issues/") }
                if f.issues.isEmpty { Nothing(text: "No open errors.") } else {
                    Rows(items: f.issues, height: 50, gap: 5) { i in
                        HStack(spacing: 11 * u) {
                            VStack(alignment: .leading, spacing: 1 * u) {
                                Text(i.title).font(.system(size: 14 * u, weight: .medium)).lineLimit(1)
                                Text([i.place, Dates.ago(i.date)].joined(separator: ", ")).font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1)
                            }
                            Spacer(minLength: 4 * u)
                            if i.past.contains(where: { $0 > 0 }) { Bars(values: i.past, color: Palette.red) { _ in true }.frame(width: 62 * u, height: 24 * u).help("The last 24 hours") }
                            Text(Double(i.count).short).font(.numeral(21 * u)).frame(width: 44 * u, alignment: .trailing).help("\(i.count) times, \(i.people) people")
                        }
                        .frame(height: 50 * u).opens(i.link)
                    }
                }
            }
        }
        .card()
    }
}

// MARK: - Plausible

final class VisitorFeed: Feed {
    @Published private(set) var now = 0
    @Published private(set) var days: [Double] = []
    @Published private(set) var views = 0
    @Published private(set) var site = ""
    private var lastDays = Date.distantPast
    override var every: Double { 60 }
    override func forget() { super.forget(); lastDays = .distantPast }
    override func load() async throws {
        let site = try Accounts.shared.need(.plausible, "site"), h = ["Authorization": "Bearer " + (try Accounts.shared.need(.plausible))], base = Web.site(Accounts.shared.value(.plausible, "url"))
        try await Web.signedIn(.plausible) {
            // The month changes slowly, and an hour has a limited number of questions.
            if Date().timeIntervalSince(self.lastDays) > 900 {
                self.read(try await Web.json(base + "/api/v2/query", headers: h, method: "POST", send: ["site_id": site, "metrics": ["visitors", "pageviews"], "date_range": "30d", "dimensions": ["time:day"], "include": ["time_labels": true]] as [String: Any]))
                self.lastDays = Date()
            }
            self.now = (try? await Web.json(base + "/api/v1/stats/realtime/visitors", ["site_id": site], headers: h))?.int ?? 0
        }
        self.site = site
    }
    /// Days without visitors are only in the labels.
    func read(_ j: JSON) {
        let by = Dictionary(j["results"].list.compactMap { r in r["dimensions"][0].string.map { ($0, r["metrics"]) } }, uniquingKeysWith: { a, _ in a })
        let labels = j["meta"]["time_labels"].list.compactMap(\.string)
        days = (labels.isEmpty ? by.keys.sorted() : labels).map { by[$0]?[0].number ?? 0 }
        views = by.values.compactMap { $0[1].int }.reduce(0, +)
    }
    override func fill() { now = 17; site = "harbour.example"; days = wave(30, 420, 110, 2.2, rise: 260).enumerated().map { $0 % 7 > 4 ? $1 * 0.6 : $1 }; views = 38214 }
}

private struct VisitorTile: View {
    let feed: VisitorFeed
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    var body: some View {
        Fed(feed: feed) { f in
            let c = look.accent ?? Palette.violet
            VStack(alignment: .leading, spacing: 8 * u) {
                Heading(text: f.site, help: "Open Plausible") { Apps.open(url: Web.site(Accounts.shared.value(.plausible, "url")) + "/" + f.site) }
                HStack(alignment: .firstTextBaseline, spacing: 18 * u) {
                    HStack(alignment: .firstTextBaseline, spacing: 7 * u) {
                        Circle().fill(Palette.green).frame(width: 9 * u, height: 9 * u).background(PulseRing(color: NSColor(Palette.green)).frame(width: 34 * u, height: 34 * u)).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 8 * u }
                        Text(f.now.formatted()).font(.numeral(40 * u)).contentTransition(.numericText(value: Double(f.now))).animation(.snappy, value: f.now)
                        Text("now").font(.system(size: 13 * u)).foregroundStyle(.quiet)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6 * u) {
                        Text((f.days.last ?? 0).formatted(.number.precision(.fractionLength(0)))).font(.numeral(26 * u))
                        Text("today").font(.system(size: 13 * u)).foregroundStyle(.quiet)
                    }
                    Spacer(minLength: 0)
                }
                .lineLimit(1).frame(height: 38 * u)
                Bars(values: f.days, color: c)
                Text("\(Double(f.days.reduce(0, +)).short) visits and \(Double(f.views).short) pages in 30 days").font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1)
            }
        }
        .card()
    }
}

// MARK: - Docker

final class DockerFeed: Feed {
    struct Box: Identifiable, Equatable { let id: String, name: String, image: String, status: String, state: String, ports: [Int]; var runs: Bool { state == "running" } }
    @Published private(set) var boxes: [Box] = []
    override var every: Double { 10 }
    private static var sockets: [String] { ["/var/run/docker.sock"] + [".docker/run/docker.sock", ".orbstack/run/docker.sock", ".colima/default/docker.sock", ".rd/docker.sock", ".lima/docker/sock/docker.sock"].map { NSHomeDirectory() + "/" + $0 } }
    override func load() async throws {
        guard let s = Self.sockets.first(where: { FileManager.default.fileExists(atPath: $0) }) else { throw Problem(text: "Docker isn't running.") }
        guard let d = try? await Self.ask(s, "/containers/json?all=1") else { throw Problem(text: "Docker isn't running.") }
        boxes = Self.read(JSON(try JSONSerialization.jsonObject(with: d)))
    }
    nonisolated static func read(_ j: JSON) -> [Box] {
        j.list.compactMap { c in
            guard let id = c["Id"].string else { return nil }
            return Box(id: id, name: (c["Names"][0].string ?? String(id.prefix(12))).trimmingCharacters(in: CharacterSet(charactersIn: "/")), image: (c["Image"].string ?? "").components(separatedBy: "@")[0], status: c["Status"].string ?? "", state: c["State"].string ?? "",
                       ports: Array(Set(c["Ports"].list.compactMap { $0["PublicPort"].int })).sorted())
        }.sorted { ($0.runs ? 0 : 1, $0.name) < ($1.runs ? 0 : 1, $1.name) }
    }
    /// One question over the socket Docker listens on. Version 1.0 of the protocol ends the answer by hanging up.
    private nonisolated static func ask(_ socket: String, _ path: String) async throws -> Data {
        let c = NWConnection(to: .unix(path: socket), using: .tcp), answer = Answer()
        defer { c.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (k: CheckedContinuation<Data, Error>) in
                answer.then = k
                c.stateUpdateHandler = { s in
                    switch s { case .failed(let e), .waiting(let e): answer.end(.failure(e)); case .cancelled: answer.end(.failure(CancellationError())); default: break }
                }
                c.start(queue: answer.queue)
                answer.queue.asyncAfter(deadline: .now() + 8) { answer.end(.failure(URLError(.timedOut))) }
                c.send(content: Data("GET \(path) HTTP/1.0\r\nHost: docker\r\n\r\n".utf8), completion: .contentProcessed { e in if let e { answer.end(.failure(e)) } })
                func more() {
                    c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { d, _, done, e in
                        if let d { answer.data += d }
                        if let e { answer.end(.failure(e)) } else if done || answer.data.count > 8_000_000 {
                            let gap = Data("\r\n\r\n".utf8)
                            if answer.data.prefix(20).contains(Data(" 200 ".utf8)), let r = answer.data.range(of: gap) { answer.end(.success(answer.data.subdata(in: r.upperBound..<answer.data.endIndex))) } else { answer.end(.failure(URLError(.badServerResponse))) }
                        } else { more() }
                    }
                }
                more()
            }
        } onCancel: { c.cancel() }
    }
    /// Only touched on its own queue.
    private final class Answer: @unchecked Sendable {
        let queue = DispatchQueue(label: "docker")
        var data = Data(), then: CheckedContinuation<Data, Error>?
        func end(_ r: Result<Data, Error>) { then?.resume(with: r); then = nil }
    }
    override func fill() {
        boxes = [("harbour-db", "postgres:17", "Up 3 days", "running", [5432]), ("harbour-web", "harbour/web:dev", "Up 2 hours", "running", [3000]), ("cache", "valkey:8", "Up 3 days", "running", [6379]), ("mail-test", "mailpit", "Exited (0) 2 days ago", "exited", []), ("old-crane", "crane:0.9", "Exited (1) 5 weeks ago", "exited", [])]
            .map { Box(id: $0.0, name: $0.0, image: $0.1, status: $0.2, state: $0.3, ports: $0.4) }
    }
}

private struct DockerTile: View {
    let feed: DockerFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            let up = f.boxes.filter(\.runs).count
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: "Containers", side: "\(up) of \(f.boxes.count) running")
                if f.boxes.isEmpty { Nothing(text: "No containers.") } else {
                    Rows(items: f.boxes, height: 40, gap: 5) { b in
                        HStack(spacing: 11 * u) {
                            Image(systemName: "shippingbox.fill").font(.system(size: 17 * u)).foregroundStyle(b.runs ? Palette.blue : b.state == "restarting" || b.state == "dead" ? Palette.red : .white.opacity(0.3)).frame(width: 24 * u)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(b.name).font(.system(size: 13.5 * u, weight: .semibold)).lineLimit(1)
                                Text(b.status).font(.system(size: 11.5 * u)).foregroundStyle(.quiet).lineLimit(1)
                            }
                            Spacer(minLength: 4 * u)
                            if let p = b.ports.first { Text(":" + String(p)).font(.system(size: 12 * u, weight: .medium)).monospacedDigit().padding(.horizontal, 8 * u).padding(.vertical, 3 * u).background(.white.opacity(0.12), in: Capsule()) }
                        }
                        .opacity(b.runs ? 1 : 0.65).frame(height: 40 * u).opens(b.ports.first.map { "http://localhost:\($0)" }).help(b.image)
                    }
                }
            }
        }
        .card()
    }
}

// MARK: - Philips Hue

final class HueFeed: Feed {
    struct Room: Identifiable, Equatable { let id: String, name: String; var isOn: Bool, level: Double; var color: Color }
    @Published private(set) var rooms: [Room] = []
    /// Changed here a moment ago: the bridge needs a little while to say the same.
    private var touched = Date.distantPast
    override var every: Double { 5 }
    private func address() throws -> String {
        let key = Accounts.shared.value(.hue, "token"), url = try Accounts.shared.need(.hue, "url")
        guard !key.isEmpty else { throw Problem(text: "Press the button on your Hue Bridge, then click Pair in Settings.", account: .hue) }
        return Web.site(url, plain: true) + "/api/" + key
    }
    override func load() async throws {
        let base = try address(), j = try await Web.json(base + "/groups")
        if j[0]["error"].exists { throw Problem(text: "The Hue Bridge has forgotten this Mac. Pair it again in Settings.", account: .hue) }
        guard Date().timeIntervalSince(touched) > 2.5 else { return }
        let r = Self.read(j)
        if r != rooms { rooms = r }
    }
    nonisolated static func read(_ j: JSON) -> [Room] {
        j.fields.compactMap { id, g in
            guard ["Room", "Zone"].contains(g["type"].string ?? ""), let n = g["name"].string, !g["lights"].list.isEmpty else { return nil }
            return Room(id: id, name: n, isOn: g["state"]["any_on"].bool ?? false, level: min(1, (g["action"]["bri"].number ?? 254) / 254), color: color(g["action"]))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    /// What the lamps look like, near enough.
    nonisolated static func color(_ a: JSON) -> Color {
        if a["colormode"].string != "ct", let h = a["hue"].number, let s = a["sat"].number, s > 60 { return Color(hue: h / 65535, saturation: s / 254 * 0.75, brightness: 1) }
        // From candlelight, 500, to daylight, 153.
        let warm = min(1, max(0, ((a["ct"].number ?? 370) - 153) / 347))
        return Color(red: 1, green: 0.95 - 0.23 * warm, blue: 0.95 - 0.6 * warm)
    }
    func set(_ r: Room, on: Bool, level: Double? = nil) {
        guard let i = rooms.firstIndex(where: { $0.id == r.id }) else { return }
        rooms[i].isOn = on
        if let level { rooms[i].level = level }
        guard !sample, !Demo.isOn, let base = try? address(), r.id.allSatisfy(\.isNumber) else { return }
        touched = Date()
        var say: [String: Any] = ["on": on]
        if on, let level { say["bri"] = max(1, Int(level * 254)) }
        Task { _ = try? await Web.json(base + "/groups/\(r.id)/action", method: "PUT", send: say); touched = Date() }
    }
    override func fill() {
        rooms = [("Bedroom", false, 0.3, 480.0), ("Desk", true, 0.9, 200), ("Hallway", false, 0.5, 400), ("Kitchen", true, 0.65, 300), ("Living room", true, 0.4, 470), ("Porch", false, 1, 350)]
            .map { Room(id: $0.0, name: $0.0, isOn: $0.1, level: $0.2, color: Self.color(JSON(["ct": $0.3, "colormode": "ct"]))) }
    }

    /// Asks the bridge for a key. It gives one for half a minute after its button was pressed.
    static func pair() async -> String? {
        let url = Accounts.shared.value(.hue, "url")
        guard !url.isEmpty else { return "Enter the bridge's address first." }
        do {
            let r = try await Web.json(Web.site(url, plain: true) + "/api", method: "POST", send: ["devicetype": "widgets_window#mac"])
            if let k = r[0]["success"]["username"].string { Accounts.shared.set(.hue, "token", k); return nil }
            return r[0]["error"]["type"].int == 101 ? "Press the round button on the bridge, then click Pair again." : "The bridge didn't agree: \(r[0]["error"]["description"].string ?? "no reason given")."
        } catch { return "There's no Hue Bridge at \(url)." }
    }
}

private struct HueTile: View {
    let feed: HueFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            if f.rooms.isEmpty { Nothing(text: "No rooms yet. Make some in the Hue app.") } else {
                GeometryReader { g in
                    let gap = 10 * u, across = max(1, min(f.rooms.count, Int((g.size.width + gap) / (120 * u)))), w = (g.size.width - gap * CGFloat(across - 1)) / CGFloat(across)
                    let down = max(1, min((f.rooms.count + across - 1) / across, Int((g.size.height + gap) / (80 * u)))), h = (g.size.height - gap * CGFloat(down - 1)) / CGFloat(down)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: gap), count: across), spacing: gap) {
                        ForEach(f.rooms.prefix(across * down)) { r in Lamp(room: r) { f.set(r, on: $0, level: $1) }.frame(width: w, height: h) }
                    }
                }
            }
        }
        .card(12)
    }

    /// A room that glows as bright as its lamps.
    private struct Lamp: View {
        let room: HueFeed.Room, set: (Bool, Double?) -> Void
        @State private var drag: Double?
        @Environment(\.unit) private var u
        var body: some View {
            GeometryReader { g in
                let level = drag ?? (room.isOn ? room.level : 0), dark = level > 0.55
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 15 * u, style: .continuous).fill(.white.opacity(0.08))
                    Rectangle().fill(LinearGradient(colors: [room.color.opacity(0.95), room.color.mix(0.2).opacity(0.8)], startPoint: .top, endPoint: .bottom)).frame(width: g.size.width * level)
                    VStack(alignment: .leading, spacing: 1 * u) {
                        Image(systemName: level > 0 ? "lightbulb.fill" : "lightbulb").font(.system(size: 19 * u)).contentTransition(.symbolEffect(.replace))
                        Spacer(minLength: 0)
                        Text(room.name).font(.system(size: 13 * u, weight: .semibold)).lineLimit(1)
                        Text(level > 0 ? "\(Int((level * 100).rounded()))%" : "Off").font(.system(size: 11.5 * u)).opacity(0.75).monospacedDigit()
                    }
                    .foregroundStyle(dark ? Color.black.opacity(0.8) : .white).shadow(color: dark ? .clear : .black.opacity(level > 0 ? 0.4 : 0), radius: 3 * u)
                    .padding(.horizontal, 11 * u).padding(.vertical, 8 * u)
                }
                .clipShape(RoundedRectangle(cornerRadius: 15 * u, style: .continuous)).shadow(color: room.color.opacity(0.45 * level), radius: 12 * u)
                .contentShape(Rectangle())
                .animation(drag == nil ? .spring(duration: 0.35) : nil, value: level)
                .onTapGesture { set(!room.isOn, nil) }
                // It belongs to the lamp, not to the pages of the window.
                .highPriorityGesture(DragGesture(minimumDistance: 6).onChanged { drag = min(1, max(0, $0.location.x / g.size.width)) }.onEnded { v in
                    let l = min(1, max(0, v.location.x / g.size.width)); set(l > 0.02, l > 0.02 ? l : nil); drag = nil
                })
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { set(!room.isOn, nil) }
        }
    }
}
