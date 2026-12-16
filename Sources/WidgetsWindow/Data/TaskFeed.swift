// The tasks widget's other apps. Each one's answer becomes the same list of tasks.
import AppKit
import EventKit
import SwiftUI

enum TaskApp: String, CaseIterable {
    case ticktick, reminders, todoist, linear, asana, clickup, github

    @MainActor init?(_ o: Options) { self.init(rawValue: o["from"]) }

    var name: String {
        switch self {
        case .ticktick: "TickTick"
        case .reminders: "Apple Reminders"
        case .todoist: "Todoist"
        case .linear: "Linear"
        case .asana: "Asana"
        case .clickup: "ClickUp"
        case .github: "GitHub issues and reviews"
        }
    }
    var heading: String { self == .github ? "GitHub" : self == .linear ? "Issues" : self == .reminders ? "Reminders" : "Tasks" }
    var service: Service? { Service(rawValue: rawValue) }
    /// Only what's for today. Work apps show everything that's yours.
    var byDay: Bool { [.ticktick, .reminders, .todoist].contains(self) }
    var adds: Bool { ![.clickup, .github].contains(self) }
    /// An issue is closed on its own page, not with a stray click.
    var completes: Bool { self != .github }
    var deletes: Bool { [.ticktick, .todoist, .reminders].contains(self) }

    @MainActor func open() {
        let app: String? = switch self {
        case .ticktick: "com.TickTick.task.mac"
        case .reminders: "com.apple.reminders"
        case .todoist: "com.todoist.mac.Todoist"
        case .linear: "com.linear"
        default: nil
        }
        if let app, NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) != nil { Apps.open(app); return }
        let page: String? = switch self {
        case .todoist: "https://app.todoist.com/app/today"
        case .linear: "https://linear.app"
        case .asana: "https://app.asana.com/0/my-tasks"
        case .clickup: "https://app.clickup.com"
        case .github: "https://github.com/issues/assigned"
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
        }
    }

    override func fill() {
        let day = Calendar.current.startOfDay(for: Date())
        switch app {
        case .linear: items = [("WEB-41", "Login page jumps on small screens", 5), ("WEB-38", "Faster first load", 3), ("APP-112", "Offline mode", 1), ("APP-97", "New icons", 0)]
            .enumerated().map { TickTickTask(id: $1.0, projectId: "demo", title: "\($1.0) \($1.1)", due: $0 == 0 ? day : nil, allDay: true, priority: $1.2, order: $0) }
        case .github: items = [("pull", "Draw the map only once"), ("pull", "Update the install steps"), ("issue", "Crash when a feed is empty"), ("issue", "Support right-to-left text")]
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

    override func forget() { super.forget(); home = nil; me = nil; items = [] }

    // MARK: Reading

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
