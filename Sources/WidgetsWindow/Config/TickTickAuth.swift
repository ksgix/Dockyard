import AppKit
import Network

/// Signs in to TickTick's Open API (https://developer.ticktick.com) with OAuth and keeps
/// the token in the Keychain. The TickTick widgets read it from there.
@MainActor
final class TickTickAuth: ObservableObject {
    static let shared = TickTickAuth()
    static let redirectURI = "http://localhost:8723/callback"

    @Published var hasToken = Keychain.get(.ticktick) != nil
    @Published var connecting = false
    @Published var error: String?
    private var catcher: OAuthCodeCatcher?

    func saveToken(_ token: String) {
        Keychain.set(token, for: .ticktick)
        hasToken = Keychain.get(.ticktick) != nil
        Stores.shared.habits.refresh(); Stores.shared.tasks.refresh()
    }

    // MARK: OAuth

    /// Opens TickTick's consent page and catches the redirect on localhost.
    func connect(clientID: String, clientSecret: String) {
        guard !clientID.isEmpty, !clientSecret.isEmpty else { return }
        Keychain.set(clientSecret, for: .tickTickSecret)
        let state = UUID().uuidString
        let catcher = OAuthCodeCatcher(port: 8723, expectedState: state, service: "TickTick")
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
            hasToken = true
            Stores.shared.habits.refresh(); Stores.shared.tasks.refresh()
        } catch {
            self.error = "Couldn't get TickTick token: \(error.localizedDescription)"
        }
    }

    func disconnect() {
        Keychain.set(nil, for: .ticktick)
        hasToken = false
        Stores.shared.habits.refresh(); Stores.shared.tasks.refresh()
    }
}

/// Minimal one-shot HTTP listener on 127.0.0.1 that captures an OAuth `code`.
final class OAuthCodeCatcher {
    private let port: UInt16
    private let expectedState: String
    private let service: String
    private var listener: NWListener?
    private var finished = false

    init(port: UInt16, expectedState: String, service: String) {
        self.port = port
        self.expectedState = expectedState
        self.service = service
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
                let body = ok ? "<h2>\(self.service) sent you back to Widgets Window.</h2><p>You can close this tab.</p>"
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
