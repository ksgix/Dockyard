import SwiftUI
import Network

/// TickTick via its Open API (https://developer.ticktick.com).
@MainActor
final class TickTickStore: ObservableObject {
    static let shared = TickTickStore()
    static let bundleID = "com.TickTick.task.mac"
    static let redirectURI = "http://localhost:8723/callback"
    private let base = "https://api.ticktick.com/open/v1"

    struct Project: Decodable { let id: String; let name: String; let closed: Bool? }
    struct TTTask: Decodable, Identifiable {
        let id: String
        let projectId: String
        let title: String
        let dueDate: String?
        let priority: Int?
        let status: Int?
    }
    struct Item: Identifiable {
        let task: TTTask
        let projectName: String
        let due: Date?
        var id: String { task.id }
    }

    @Published var items: [Item] = []
    @Published var error: String?
    @Published var hasToken = Keychain.get(.ticktick) != nil
    @Published var connecting = false

    private var timer: Timer?
    private var catcher: OAuthCodeCatcher?

    var dueToday: [Item] {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        return items.filter { ($0.due ?? .distantFuture) < end }
    }

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 180, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private static let dateParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        return f
    }()

    private func req(_ path: String, method: String = "GET", body: [String: Any]? = nil) throws -> URLRequest {
        guard let token = Keychain.get(.ticktick) else { throw URLError(.userAuthenticationRequired) }
        var r = URLRequest(url: URL(string: base + path)!)
        r.httpMethod = method
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return r
    }

    private func fetch<T: Decodable>(_ path: String) async throws -> T {
        let (data, resp) = try await URLSession.shared.data(for: req(path))
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw NSError(domain: "TickTick", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: http.statusCode == 401
                                     ? "TickTick token expired. Reconnect in Settings."
                                     : "TickTick returned HTTP \(http.statusCode)"])
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func refresh() {
        hasToken = Keychain.get(.ticktick) != nil
        guard hasToken else { return }
        struct Data: Decodable { let tasks: [TTTask]? }
        Task {
            do {
                let projects: [Project] = try await fetch("/project")
                var all: [Item] = []
                var sources: [(String, String)] = [("inbox", "Inbox")]
                sources += projects.filter { $0.closed != true }.map { ($0.id, $0.name) }
                for (id, name) in sources {
                    guard let d: Data = try? await fetch("/project/\(id)/data") else { continue }
                    for t in d.tasks ?? [] where (t.status ?? 0) == 0 {
                        all.append(Item(task: t, projectName: name, due: t.dueDate.flatMap { Self.dateParser.date(from: $0) }))
                    }
                }
                items = all.sorted {
                    switch ($0.due, $1.due) {
                    case let (a?, b?): a < b
                    case (nil, _?): false
                    case (_?, nil): true
                    default: ($0.task.priority ?? 0) > ($1.task.priority ?? 0)
                    }
                }
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func complete(_ item: Item) {
        items.removeAll { $0.id == item.id }
        Task {
            if let r = try? req("/project/\(item.task.projectId)/task/\(item.task.id)/complete", method: "POST") {
                _ = try? await URLSession.shared.data(for: r)
            }
        }
    }

    func add(_ title: String, dueToday: Bool) {
        var body: [String: Any] = ["title": title]
        if dueToday {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
            body["dueDate"] = f.string(from: Calendar.current.startOfDay(for: Date()))
            body["isAllDay"] = true
        }
        Task {
            if let r = try? req("/task", method: "POST", body: body) {
                _ = try? await URLSession.shared.data(for: r)
            }
            refresh()
        }
    }

    // MARK: OAuth

    /// Opens TickTick's consent page and catches the redirect on localhost.
    func connect(clientID: String, clientSecret: String) {
        guard !clientID.isEmpty, !clientSecret.isEmpty else { return }
        Keychain.set(clientSecret, for: .tickTickSecret)
        let state = UUID().uuidString
        let catcher = OAuthCodeCatcher(port: 8723, expectedState: state)
        self.catcher = catcher
        connecting = true
        catcher.start { [weak self] code in
            Task { @MainActor in
                guard let self else { return }
                self.catcher = nil
                guard let code else { self.connecting = false; self.error = "TickTick sign-in failed."; return }
                await self.exchange(code: code, clientID: clientID, clientSecret: clientSecret)
            }
        }
        var c = URLComponents(string: "https://ticktick.com/oauth/authorize")!
        c.queryItems = [
            .init(name: "scope", value: "tasks:read tasks:write"),
            .init(name: "client_id", value: clientID),
            .init(name: "state", value: state),
            .init(name: "redirect_uri", value: Self.redirectURI),
            .init(name: "response_type", value: "code"),
        ]
        NSWorkspace.shared.open(c.url!)
    }

    private func exchange(code: String, clientID: String, clientSecret: String) async {
        defer { connecting = false }
        var r = URLRequest(url: URL(string: "https://ticktick.com/oauth/token")!)
        r.httpMethod = "POST"
        let basic = Data("\(clientID):\(clientSecret)".utf8).base64EncodedString()
        r.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "code", value: code),
            .init(name: "grant_type", value: "authorization_code"),
            .init(name: "scope", value: "tasks:read tasks:write"),
            .init(name: "redirect_uri", value: Self.redirectURI),
        ]
        r.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        struct Token: Decodable { let access_token: String }
        do {
            let (data, _) = try await URLSession.shared.data(for: r)
            let t = try JSONDecoder().decode(Token.self, from: data)
            Keychain.set(t.access_token, for: .ticktick)
            error = nil
            refresh()
        } catch {
            self.error = "Couldn't get TickTick token: \(error.localizedDescription)"
        }
    }

    func disconnect() {
        Keychain.set(nil, for: .ticktick)
        items = []
        hasToken = false
    }
}

/// Minimal one-shot HTTP listener on 127.0.0.1 that captures an OAuth `code`.
final class OAuthCodeCatcher {
    private let port: UInt16
    private let expectedState: String
    private var listener: NWListener?
    private var finished = false

    init(port: UInt16, expectedState: String) {
        self.port = port
        self.expectedState = expectedState
    }

    func start(_ completion: @escaping (String?) -> Void) {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        params.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!) else {
            completion(nil)
            return
        }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] conn in
            conn.start(queue: .main)
            conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                guard let self else { return }
                let request = String(data: data ?? Data(), encoding: .utf8) ?? ""
                let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                let items = URLComponents(string: "http://localhost" + path)?.queryItems ?? []
                let code = items.first { $0.name == "code" }?.value
                let state = items.first { $0.name == "state" }?.value
                let ok = code != nil && state == self.expectedState
                let body = ok ? "<h2>Dockyard is connected to TickTick.</h2><p>You can close this tab.</p>"
                              : "<h2>Sign-in didn't complete.</h2>"
                let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
                guard path.hasPrefix("/callback"), !self.finished else { return }
                self.finished = true
                self.listener?.cancel()
                completion(ok ? code : nil)
            }
        }
        listener.start(queue: .main)
        // Give up after 5 minutes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) { [weak self] in
            guard let self, !self.finished else { return }
            self.finished = true
            self.listener?.cancel()
            completion(nil)
        }
    }
}

struct TickTickWidget: View {
    @ObservedObject private var t = TickTickStore.shared

    var body: some View {
        WidgetTile(title: "TickTick", popoverWidth: 340) {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(.blue)
                if t.hasToken {
                    Text("\(t.dueToday.count)").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                }
            }
        } detail: {
            TickTickDetail()
        }
        .onAppear { t.start() }
    }
}

private struct TickTickDetail: View {
    @ObservedObject private var t = TickTickStore.shared

    var body: some View {
        if !t.hasToken {
            SetupHint(message: "Connect your TickTick account in Settings → Accounts.")
        } else {
            if let e = t.error { Text(e).font(.caption).foregroundStyle(.red) }
            AddField(placeholder: "Add task for today…") { t.add($0, dueToday: true) }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    section("Today & overdue", t.dueToday)
                    section("Upcoming & no date", Array(t.items.filter { item in !t.dueToday.contains { $0.id == item.id } }.prefix(15)))
                }
            }
            .frame(maxHeight: 380)
            HStack {
                Button("Open TickTick") { Links.openApp(TickTickStore.bundleID) }.buttonStyle(.link)
                Spacer()
                Button { t.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [TickTickStore.Item]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("\(title) (\(items.count))")
                ForEach(items) { item in
                    TaskRow(title: item.task.title, subtitle: item.projectName, due: item.due,
                            priority: item.task.priority ?? 0) { t.complete(item) }
                }
            }
        }
    }
}

/// Checkbox row shared by TickTick and Reminders.
struct TaskRow: View {
    let title: String
    var subtitle: String?
    var due: Date?
    var priority = 0
    let onComplete: () -> Void
    @State private var done = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                withAnimation { done = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onComplete() }
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? .green : priorityColor)
                    .font(.system(size: 15))
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).strikethrough(done).lineLimit(2)
                HStack(spacing: 6) {
                    if let due {
                        Text(due, format: Calendar.current.isDateInToday(due) ? .dateTime.hour().minute() : .dateTime.month().day())
                            .foregroundStyle(due < Calendar.current.startOfDay(for: Date()) ? .red : .secondary)
                    }
                    if let subtitle { Text(subtitle).foregroundStyle(.secondary) }
                }
                .font(.caption)
            }
            Spacer(minLength: 0)
        }
    }

    private var priorityColor: Color {
        switch priority {
        case 5: .red
        case 3: .orange
        case 1: .blue
        default: .secondary
        }
    }
}
