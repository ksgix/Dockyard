// The tasks widget's other apps. Each one's answer becomes the same list of tasks.
import AppKit
import EventKit
import SwiftUI

enum TaskApp: String, CaseIterable {
    case ticktick, reminders, things, omnifocus, todoist, notion, linear, jira, asana, clickup, github, gitlab

    @MainActor init?(_ o: Options) { self.init(rawValue: o["from"]) }

    var name: String {
        switch self {
        case .ticktick: "TickTick"
        case .reminders: "Apple Reminders"
        case .things: "Things"
        case .omnifocus: "OmniFocus"
        case .notion: "Notion"
        case .jira: "Jira"
        case .gitlab: "GitLab issues and reviews"
        case .todoist: "Todoist"
        case .linear: "Linear"
        case .asana: "Asana"
        case .clickup: "ClickUp"
        case .github: "GitHub issues and reviews"
        }
    }
    var heading: String { self == .github ? "GitHub" : self == .gitlab ? "GitLab" : self == .linear || self == .jira ? "Issues" : self == .reminders ? "Reminders" : "Tasks" }
    var service: Service? { Service(rawValue: rawValue) }
    /// Only what's for today. Work apps show everything that's yours.
    var byDay: Bool { [.ticktick, .reminders, .todoist].contains(self) }
    var adds: Bool { ![.clickup, .github, .gitlab, .jira].contains(self) }
    /// An issue is closed on its own page, not with a stray click.
    var completes: Bool { ![.github, .gitlab, .jira].contains(self) }
    var deletes: Bool { [.ticktick, .todoist, .reminders].contains(self) }

    @MainActor func open() {
        let app: String? = switch self {
        case .ticktick: "com.TickTick.task.mac"
        case .reminders: "com.apple.reminders"
        case .todoist: "com.todoist.mac.Todoist"
        case .linear: "com.linear"
        case .things: Script.things.ids[0]
        case .omnifocus: Script.omnifocus.ids.first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        case .notion: "notion.id"
        default: nil
        }
        if let app, NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) != nil { Apps.open(app); return }
        let page: String? = switch self {
        case .todoist: "https://app.todoist.com/app/today"
        case .linear: "https://linear.app"
        case .asana: "https://app.asana.com/0/my-tasks"
        case .clickup: "https://app.clickup.com"
        case .github: "https://github.com/issues/assigned"
        case .notion: "https://www.notion.so"
        case .jira: Accounts.shared.value(.jira, "url").nothing.map { Web.site($0) + "/jira/your-work" }
        case .gitlab: Web.site(Accounts.shared.value(.gitlab, "url")) + "/dashboard/issues"
        default: nil
        }
        if let page { Apps.open(url: page) }
    }
}

struct OtherTasks: View {
    @ObservedObject var feed: TaskFeed
    let from: TaskApp
    var body: some View { TasksTile(tasks: feed, from: from, problem: feed.problem) }
}

final class TaskFeed: Feed, TaskStore {
    @Published private(set) var items: [TickTickTask] = []
    @Published private(set) var saveError: String?
    @Published private(set) var deleted: TickTickTask?
    private var app: TaskApp { TaskApp(rawValue: key) ?? .todoist }
    /// Changed here, and hidden until the app has heard of it.
    private var gone: Set<String> = []
    private var removal: Task<Void, Never>?
    /// Where a new task goes: a Linear team, an Asana workspace.
    private var home: String?
    private var me: String?
    private var columns: NotionColumns?
    override var every: Double { 180 }

    private static let spring = Animation.spring(response: 0.3, dampingFraction: 0.85)

    override func load() async throws {
        let list = try await fetch()
        let end = Calendar.current.startOfDay(for: Date()).addingTimeInterval(26 * 3600)
        let today = Calendar.current.startOfDay(for: end)
        let shown = TickTickTaskList.sorted(list.filter { t in !app.byDay || t.due.map { $0 < today } ?? true }, now: Date()).filter { !gone.contains($0.id) }
        if shown != items { withAnimation(Self.spring) { items = shown } }
    }

    private func fetch() async throws -> [TickTickTask] {
        switch app {
        case .ticktick: return []
        case .reminders: return try await AppleReminders.open()
        case .todoist:
            return Self.todoist(try await ask("https://api.todoist.com/api/v1/tasks/filter", ["query": "overdue | today | no date", "limit": "100"]))
        case .linear:
            let j = try await linear("{ viewer { id teams(first: 1) { nodes { id } } assignedIssues(first: 60, filter: { state: { type: { nin: [\"completed\", \"canceled\"] } } }) { nodes { id identifier title dueDate priority url team { id } } } } }")
            me = j["viewer"]["id"].string
            home = j["viewer"]["teams"]["nodes"][0]["id"].string
            return Self.linear(j)
        case .asana:
            if home == nil {
                home = try await ask("https://app.asana.com/api/1.0/users/me", ["opt_fields": "workspaces.gid"])["data"]["workspaces"][0]["gid"].string
            }
            guard let home else { throw Problem(text: "There's no workspace in this Asana account.") }
            return Self.asana(try await ask("https://app.asana.com/api/1.0/tasks", ["assignee": "me", "workspace": home, "completed_since": "now", "limit": "60", "opt_fields": "name,due_on,due_at,permalink_url"]))
        case .clickup:
            if me == nil { me = try await ask("https://api.clickup.com/api/v2/user")["user"]["id"].string }
            let teams = try await ask("https://api.clickup.com/api/v2/team")["teams"].list.compactMap { $0["id"].string }
            var all: [TickTickTask] = []
            for t in teams.prefix(4) { all += Self.clickup(try await ask("https://api.clickup.com/api/v2/team/\(t)/task", ["assignees[]": me ?? "", "subtasks": "true", "order_by": "due_date"])) }
            return all
        case .github:
            let mine = try await ask("https://api.github.com/issues", ["filter": "assigned", "state": "open", "per_page": "50"])
            let reviews = try await ask("https://api.github.com/search/issues", ["q": "is:open is:pr review-requested:@me", "per_page": "30"])
            return Self.github(reviews["items"], mine)
        case .things: return Self.things(try await Script.ask(Script.things, Script.thingsToday))
        case .omnifocus: return Self.omnifocus(try await Script.ask(Script.omnifocus, "return evaluate javascript (item 1 of argv)", [Script.focusToday]))
        case .jira:
            let base = Web.site(try Accounts.shared.need(.jira, "url"))
            return Self.jira(try await ask(base + "/rest/api/3/search/jql", ["jql": "assignee = currentUser() AND statusCategory != Done ORDER BY duedate ASC, updated DESC", "fields": "summary,duedate,priority", "maxResults": "60"]), base)
        case .gitlab:
            let base = Web.site(try Accounts.shared.need(.gitlab, "url")) + "/api/v4/"
            let reviews = try await ask(base + "merge_requests", ["scope": "reviews_for_me", "state": "opened", "per_page": "30"])
            return Self.gitlab(reviews, try await ask(base + "issues", ["scope": "assigned_to_me", "state": "opened", "per_page": "50"]))
        case .notion:
            let c = try await notionColumns()
            var q: [String: Any] = ["page_size": 100]
            if let f = c.open { q["filter"] = f }
            return Self.notion(try await ask(Self.notionAPI + "data_sources/\(c.source)/query", method: "POST", send: q), c)
        }
    }

    // MARK: Notion

    private static let notionAPI = "https://api.notion.com/v1/"

    /// Which of a database's columns is the title, the date, the tick and the importance.
    struct NotionColumns: Equatable {
        var source = "", title = "", date: String?, done: String?, level: String?
        /// For a status column: what counts as finished.
        var finished: [String] = [], isStatus = false

        /// Everything that isn't finished.
        var open: [String: Any]? {
            guard let done else { return nil }
            if !isStatus { return ["property": done, "checkbox": ["equals": false]] }
            return finished.isEmpty ? nil : ["and": finished.map { ["property": done, "status": ["does_not_equal": $0]] as [String: Any] }]
        }

        init?(_ j: JSON) {
            guard let id = j["id"].string else { return nil }
            source = id
            let all = j["properties"].fields.sorted { $0.key < $1.key }
            func first(_ t: String) -> (key: String, value: JSON)? { all.first { $0.value["type"].string == t } }
            guard let t = first("title") else { return nil }
            title = t.key
            let dates = all.filter { $0.value["type"].string == "date" }
            date = (dates.first { ["due", "date", "deadline", "when"].contains($0.key.lowercased().split(separator: " ").first.map(String.init) ?? "") } ?? dates.first)?.key
            level = all.first { $0.value["type"].string == "select" && $0.key.lowercased().contains("priority") }?.key
            if let s = first("status") {
                done = s.key; isStatus = true
                let ids = s.value["status"]["groups"].list.last?["option_ids"].list.compactMap(\.string) ?? []
                finished = s.value["status"]["options"].list.filter { ids.contains($0["id"].string ?? "") }.compactMap { $0["name"].string }
            } else { done = first("checkbox")?.key }
        }
    }

    /// The 32 letters and digits at the end of a page's address.
    nonisolated static func notionID(_ link: String) -> String? {
        let path = link.components(separatedBy: "?")[0].replacingOccurrences(of: "-", with: "")
        guard let r = path.range(of: "[0-9a-fA-F]{32}(?=/?$)", options: .regularExpression) else { return nil }
        return String(path[r])
    }

    private func notionColumns() async throws -> NotionColumns {
        if let columns { return columns }
        let link = try Accounts.shared.need(.notion, "page")
        guard let id = Self.notionID(link) else { throw Problem(text: "That isn't a link to a Notion database. Check it in Settings.", account: .notion) }
        do {
            guard let source = try await ask(Self.notionAPI + "databases/" + id)["data_sources"][0]["id"].string,
                  let c = NotionColumns(try await ask(Self.notionAPI + "data_sources/" + source)) else { throw Problem(text: "There's no database at that Notion link.", account: .notion) }
            columns = c
            return c
        } catch let e as Web.Status where e.code == 404 || e.code == 400 { throw Problem(text: "Notion can't find that database. Add your integration to it under ••• → Connections.", account: .notion) }
    }

    override func fill() {
        let day = Calendar.current.startOfDay(for: Date())
        switch app {
        case .linear, .jira: items = [("WEB-41", "Login page jumps on small screens", 5), ("WEB-38", "Faster first load", 3), ("APP-112", "Offline mode", 1), ("APP-97", "New icons", 0)]
            .enumerated().map { TickTickTask(id: $1.0, projectId: "demo", title: "\($1.0) \($1.1)", due: $0 == 0 ? day : nil, allDay: true, priority: $1.2, order: $0) }
        case .github, .gitlab: items = [("pull", "Draw the map only once"), ("pull", "Update the install steps"), ("issue", "Crash when a feed is empty"), ("issue", "Support right-to-left text")]
            .enumerated().map { TickTickTask(id: "\($0)", projectId: $1.0, title: $1.1, due: nil, order: $0) }
        default: items = [TickTickTask(id: "1", projectId: "demo", title: "Send the slides", due: day.addingTimeInterval(-86400), allDay: true, priority: 5),
                          TickTickTask(id: "2", projectId: "demo", title: "Lunch with Sam", due: day.addingTimeInterval(12.5 * 3600)),
                          TickTickTask(id: "3", projectId: "demo", title: "Pay the rent", due: day, allDay: true, priority: 3),
                          TickTickTask(id: "4", projectId: "demo", title: "Find a birthday present", due: nil, priority: 1),
                          TickTickTask(id: "5", projectId: "demo", title: "Sort the photos", due: nil)]
        }
    }

    // MARK: Asking

    private func ask(_ url: String, _ query: [String: String] = [:], method: String = "GET", send: Any? = nil) async throws -> JSON {
        guard let s = app.service else { return JSON(nil) }
        var h: [String: String] = [:]
        switch app {
        case .clickup: h["Authorization"] = try Accounts.shared.need(s)
        case .jira: h["Authorization"] = "Basic " + Data("\(try Accounts.shared.need(s, "user")):\(try Accounts.shared.need(s))".utf8).base64EncodedString()
        case .gitlab: h["PRIVATE-TOKEN"] = try Accounts.shared.need(s)
        case .notion:
            h["Authorization"] = "Bearer " + (try Accounts.shared.need(s))
            h["Notion-Version"] = "2026-03-11"
        case .github:
            guard let t = Keychain.get(.github) else { throw Problem.connect(.github, "Add a GitHub token to see your issues and reviews.") }
            h["Authorization"] = "Bearer " + t
            h["Accept"] = "application/vnd.github+json"
        default: h["Authorization"] = "Bearer " + (try Accounts.shared.need(s))
        }
        return try await Web.signedIn(s) { try await Web.json(url, query, headers: h, method: method, send: send) }
    }

    private func linear(_ query: String, _ variables: [String: Any] = [:]) async throws -> JSON {
        let token = try Accounts.shared.need(.linear)
        do {
            let j = try await Web.json("https://api.linear.app/graphql", headers: ["Authorization": token], method: "POST", send: ["query": query, "variables": variables])
            guard j["data"].exists else { throw URLError(.badServerResponse) }
            return j["data"]
        } catch let e as Web.Status where [400, 401, 403].contains(e.code) { throw Problem.refused(.linear) }
    }

    // MARK: Changing

    func complete(_ task: TickTickTask) {
        hide(task)
        guard !sample else { return }
        send(task, "not completed") { [self] in
            switch app {
            case .reminders: try AppleReminders.complete(task.id)
            case .todoist: _ = try await ask("https://api.todoist.com/api/v1/tasks/\(task.id)/close", method: "POST")
            case .asana: _ = try await ask("https://app.asana.com/api/1.0/tasks/\(task.id)", method: "PUT", send: ["data": ["completed": true]])
            case .linear:
                let states = try await linear("query($t: String!) { team(id: $t) { states(filter: { type: { eq: \"completed\" } }) { nodes { id position } } } }", ["t": task.projectId])["team"]["states"]["nodes"].list
                guard let done = states.min(by: { ($0["position"].number ?? 0) < ($1["position"].number ?? 0) })?["id"].string else { throw URLError(.badServerResponse) }
                let r = try await linear("mutation($i: String!, $s: String!) { issueUpdate(id: $i, input: { stateId: $s }) { success } }", ["i": task.id, "s": done])
                guard r["issueUpdate"]["success"].bool == true else { throw URLError(.badServerResponse) }
            case .clickup:
                // Every list names its last step itself.
                let steps = try await ask("https://api.clickup.com/api/v2/list/\(task.projectId)")["statuses"].list
                guard let done = (steps.first { $0["type"].string == "closed" } ?? steps.last)?["status"].string else { throw URLError(.badServerResponse) }
                _ = try await ask("https://api.clickup.com/api/v2/task/\(task.id)", method: "PUT", send: ["status": done])
            case .things: _ = try await Script.ask(Script.things, "set status of to do id (item 1 of argv) to completed", [task.id])
            case .omnifocus: _ = try await Script.ask(Script.omnifocus, "return evaluate javascript (item 1 of argv)", ["Task.byIdentifier(\(Self.quoted(task.id))).markComplete()"])
            case .notion:
                let c = try await notionColumns()
                guard let d = c.done else { throw URLError(.unsupportedURL) }
                guard !c.isStatus || !c.finished.isEmpty else { throw URLError(.unsupportedURL) }
                _ = try await ask(Self.notionAPI + "pages/\(task.id)", method: "PATCH", send: ["properties": [d: c.isStatus ? ["status": ["name": c.finished[0]]] as [String: Any] : ["checkbox": true]]])
            default: break
            }
        }
    }

    func add(_ title: String, priority: Int, onFail: @escaping (String) -> Void) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let new = TickTickTask(id: "new-" + UUID().uuidString, projectId: "", title: title, due: nil, priority: priority, order: (items.map(\.order).min() ?? 0) - 1)
        withAnimation(Self.spring) { items = TickTickTaskList.sorted(items + [new], now: Date()) }
        guard !sample else { return }
        Task {
            do {
                switch app {
                case .reminders: try AppleReminders.add(title, priority)
                case .todoist:
                    var body: [String: Any] = ["content": title]
                    if priority > 0 { body["priority"] = priority >= 5 ? 4 : priority >= 3 ? 3 : 2 }
                    _ = try await ask("https://api.todoist.com/api/v1/tasks", method: "POST", send: body)
                case .asana: _ = try await ask("https://app.asana.com/api/1.0/tasks", method: "POST", send: ["data": ["name": title, "assignee": "me", "workspace": home ?? ""]])
                case .linear:
                    var input: [String: Any] = ["title": title, "teamId": home ?? "", "priority": priority >= 5 ? 2 : priority >= 3 ? 3 : priority > 0 ? 4 : 0]
                    input["assigneeId"] = me
                    let r = try await linear("mutation($i: IssueCreateInput!) { issueCreate(input: $i) { success } }", ["i": input])
                    guard r["issueCreate"]["success"].bool == true else { throw URLError(.badServerResponse) }
                case .things: _ = try await Script.ask(Script.things, "make new to do with properties {name:(item 1 of argv)} at beginning of list id \"TMTodayListSource\"", [title])
                case .omnifocus: _ = try await Script.ask(Script.omnifocus, "return evaluate javascript (item 1 of argv)", ["(() => { const t = new Task(\(Self.quoted(title))); t.flagged = true; return 1 })()"])
                case .notion:
                    let c = try await notionColumns()
                    _ = try await ask(Self.notionAPI + "pages", method: "POST", send: ["parent": ["type": "data_source_id", "data_source_id": c.source], "properties": [c.title: ["title": [["text": ["content": title]]]]]])
                default: break
                }
                reload()   // brings it back with its real id
            } catch {
                withAnimation(Self.spring) { items.removeAll { $0.id == new.id } }
                onFail(title)
                say("\(app.name) didn't take it: not added")
            }
        }
    }

    /// The app hears of it four seconds later, unless you press Undo.
    func delete(_ task: TickTickTask) {
        guard !task.id.hasPrefix("new-") else { return }
        if let d = deleted { removal?.cancel(); remove(d) }
        hide(task)
        withAnimation(.easeOut(duration: 0.2)) { deleted = task }
        removal = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.2)) { self.deleted = nil }
            remove(task)
        }
    }

    func undoDelete() {
        guard let task = deleted else { return }
        removal?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { deleted = nil }
        bringBack(task)
    }

    private func remove(_ task: TickTickTask) {
        guard !sample else { return }
        send(task, "not deleted") { [self] in
            if app == .reminders { try AppleReminders.delete(task.id) } else { _ = try await ask("https://api.todoist.com/api/v1/tasks/\(task.id)", method: "DELETE") }
        }
    }

    private func send(_ task: TickTickTask, _ failure: String, _ work: @escaping () async throws -> Void) {
        guard !task.id.hasPrefix("new-") else { return }
        Task {
            do {
                try await work()
                // Their lists can be a moment behind.
                try? await Task.sleep(for: .seconds(20))
                gone.remove(task.id)
            } catch {
                bringBack(task)
                say("\(app.name) didn't take it: \(failure)")
            }
        }
    }

    private func hide(_ task: TickTickTask) {
        gone.insert(task.id)
        withAnimation(Self.spring) { items.removeAll { $0.id == task.id } }
    }

    private func bringBack(_ task: TickTickTask) {
        gone.remove(task.id)
        guard !items.contains(where: { $0.id == task.id }) else { return }
        withAnimation(Self.spring) { items = TickTickTaskList.sorted(items + [task], now: Date()) }
    }

    private func say(_ text: String) {
        saveError = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if self?.saveError == text { self?.saveError = nil } }
    }

    override func forget() { super.forget(); home = nil; me = nil; columns = nil; items = [] }

    // MARK: Reading

    /// Text as JavaScript writes it, so nothing in a title can become code.
    nonisolated static func quoted(_ s: String) -> String {
        (try? JSONSerialization.data(withJSONObject: [s])).map { String(String(decoding: $0, as: UTF8.self).dropFirst().dropLast()) } ?? "\"\""
    }

    nonisolated static func things(_ s: String) -> [TickTickTask] {
        Script.rows(s).enumerated().compactMap { i, r in
            guard r.count >= 3 else { return nil }
            let d = r[1].split(separator: "-").compactMap { Int($0) }
            let due = d.count == 3 ? Calendar.current.date(from: DateComponents(year: d[0], month: d[1], day: d[2])) : nil
            return TickTickTask(id: r[0], projectId: "", title: r[2...].joined(separator: " "), due: due, allDay: true, order: i)
        }
    }

    nonisolated static func omnifocus(_ s: String) -> [TickTickTask] {
        JSON(try? JSONSerialization.jsonObject(with: Data(s.utf8))).list.enumerated().compactMap { i, t in
            guard let id = t["id"].string, let name = t["name"].string else { return nil }
            return TickTickTask(id: id, projectId: "", title: name, due: t["due"].number.map(Date.init(timeIntervalSince1970:)), priority: t["flagged"].bool == true ? 5 : 0, order: i)
        }
    }

    nonisolated static func jira(_ j: JSON, _ base: String) -> [TickTickTask] {
        j["issues"].list.enumerated().compactMap { i, t in
            guard let id = t["id"].string, let key = t["key"].string else { return nil }
            let level = t["fields"]["priority"]["name"].string?.lowercased() ?? ""
            return TickTickTask(id: id, projectId: "", title: "\(key) \(t["fields"]["summary"].string ?? "")", due: t["fields"]["duedate"].date, allDay: true,
                                priority: ["highest": 5, "high": 5, "medium": 3, "low": 1, "lowest": 1][level] ?? 0, order: i, link: base + "/browse/" + key)
        }
    }

    nonisolated static func gitlab(_ reviews: JSON, _ issues: JSON) -> [TickTickTask] {
        (reviews.list.map { ("pull", $0) } + issues.list.map { ("issue", $0) }).enumerated().compactMap { i, x in
            guard let id = x.1["id"].string, let title = x.1["title"].string else { return nil }
            return TickTickTask(id: x.0 + id, projectId: x.0, title: title, due: x.1["due_date"].date, allDay: true, order: i, link: x.1["web_url"].string)
        }
    }

    nonisolated static func notion(_ j: JSON, _ c: NotionColumns) -> [TickTickTask] {
        j["results"].list.enumerated().compactMap { i, p in
            guard let id = p["id"].string else { return nil }
            let v = p["properties"], title = v[c.title]["title"].list.compactMap { $0["plain_text"].string }.joined()
            guard !title.isEmpty else { return nil }
            let due = c.date.flatMap { v[$0]["date"]["start"].string }, level = c.level.flatMap { v[$0]["select"]["name"].string }?.lowercased() ?? ""
            return TickTickTask(id: id, projectId: "", title: title, due: due.flatMap(Dates.read), allDay: (due?.count ?? 0) <= 10,
                                priority: level.contains("high") || level.contains("urgent") ? 5 : level.contains("medium") ? 3 : level.contains("low") ? 1 : 0, order: i, link: p["url"].string)
        }
    }

    nonisolated static func todoist(_ j: JSON) -> [TickTickTask] {
        j["results"].list.compactMap { t in
            guard let id = t["id"].string, let title = t["content"].string else { return nil }
            let due = t["due"]["date"].string
            return TickTickTask(id: id, projectId: "", title: title, due: due.flatMap(Dates.read), allDay: (due?.count ?? 0) <= 10,
                                priority: [4: 5, 3: 3, 2: 1][t["priority"].int ?? 1] ?? 0, order: t["child_order"].int ?? 0, link: "https://app.todoist.com/app/task/\(id)")
        }
    }

    nonisolated static func linear(_ j: JSON) -> [TickTickTask] {
        j["viewer"]["assignedIssues"]["nodes"].list.enumerated().compactMap { i, t in
            guard let id = t["id"].string, let title = t["title"].string else { return nil }
            return TickTickTask(id: id, projectId: t["team"]["id"].string ?? "", title: "\(t["identifier"].string ?? "") \(title)", due: t["dueDate"].date, allDay: true,
                                priority: [1: 5, 2: 5, 3: 3, 4: 1][t["priority"].int ?? 0] ?? 0, order: i, link: t["url"].string)
        }
    }

    nonisolated static func asana(_ j: JSON) -> [TickTickTask] {
        j["data"].list.enumerated().compactMap { i, t in
            guard let id = t["gid"].string, let title = t["name"].string, !title.isEmpty else { return nil }
            return TickTickTask(id: id, projectId: "", title: title, due: t["due_at"].date ?? t["due_on"].date, allDay: !t["due_at"].exists, order: i, link: t["permalink_url"].string)
        }
    }

    nonisolated static func clickup(_ j: JSON) -> [TickTickTask] {
        j["tasks"].list.enumerated().compactMap { i, t in
            guard let id = t["id"].string, let title = t["name"].string else { return nil }
            return TickTickTask(id: id, projectId: t["list"]["id"].string ?? "", title: title, due: t["due_date"].number.map { Date(timeIntervalSince1970: $0 / 1000) }, allDay: true,
                                priority: ["urgent": 5, "high": 3, "low": 1][t["priority"]["priority"].string ?? ""] ?? 0, order: i, link: t["url"].string)
        }
    }

    nonisolated static func github(_ lists: JSON...) -> [TickTickTask] {
        var seen: Set<String> = []
        return lists.flatMap(\.list).enumerated().compactMap { i, t in
            guard let id = t["id"].string, let title = t["title"].string, seen.insert(id).inserted else { return nil }
            return TickTickTask(id: id, projectId: t["pull_request"].exists ? "pull" : "issue", title: title, due: nil, order: i, link: t["html_url"].string)
        }
    }
}

/// Reminders as plain tasks: overdue, today's and undated ones.
@MainActor
private enum AppleReminders {
    static let store = EKEventStore()

    static func open() async throws -> [TickTickTask] {
        if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined { _ = try? await store.requestFullAccessToReminders() }
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
            throw Problem(text: "Allow Widgets Window to see your reminders.", link: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders", button: "Open System Settings")
        }
        let p = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { done in
            store.fetchReminders(matching: p) { list in
                done.resume(returning: (list ?? []).enumerated().map { i, r in
                    TickTickTask(id: r.calendarItemIdentifier, projectId: "", title: r.title ?? "", due: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                                 allDay: r.dueDateComponents?.hour == nil, priority: (1...4).contains(r.priority) ? 5 : r.priority == 5 ? 3 : r.priority > 5 ? 1 : 0, order: i)
                })
            }
        }
    }

    private static func find(_ id: String) throws -> EKReminder {
        guard let r = store.calendarItem(withIdentifier: id) as? EKReminder else { throw URLError(.fileDoesNotExist) }
        return r
    }
    static func complete(_ id: String) throws { let r = try find(id); r.isCompleted = true; try store.save(r, commit: true) }
    static func delete(_ id: String) throws { try store.remove(try find(id), commit: true) }
    static func add(_ title: String, _ priority: Int) throws {
        let r = EKReminder(eventStore: store)
        r.title = title
        r.priority = priority >= 5 ? 1 : priority >= 3 ? 5 : priority > 0 ? 9 : 0
        r.calendar = store.defaultCalendarForNewReminders()
        try store.save(r, commit: true)
    }
}
