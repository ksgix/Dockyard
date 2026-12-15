import AppKit

/// Signs in to Polar AccessLink with your own API client and keeps the token in the Keychain.
@MainActor
final class PolarAuth: ObservableObject {
    static let shared = PolarAuth()
    nonisolated static let redirectURI = "http://localhost:8723/callback"

    @Published var hasToken = Keychain.get(.polar) != nil
    @Published var connecting = false
    @Published var error: String?
    private var catcher: OAuthCodeCatcher?

    /// Opens Polar's consent page and catches the redirect on localhost.
    func connect(clientID: String, clientSecret: String) {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !secret.isEmpty else { return }
        Keychain.set(secret, for: .polarSecret)
        error = nil
        connecting = true
        let state = UUID().uuidString
        let catcher = OAuthCodeCatcher(port: 8723, expectedState: state, service: "Polar")
        self.catcher = catcher
        catcher.start { [weak self] code in
            Task { @MainActor in
                guard let self else { return }
                self.catcher = nil
                guard let code else { self.connecting = false; self.error = "Polar sign-in didn't finish. Try again."; return }
                await self.exchange(code: code, clientID: id, clientSecret: secret)
            }
        }
        var c = URLComponents(string: "https://flow.polar.com/oauth2/authorization")!
        c.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: id),
            .init(name: "redirect_uri", value: Self.redirectURI),
            .init(name: "scope", value: "accesslink.read_all"),
            .init(name: "state", value: state),
        ]
        NSWorkspace.shared.open(c.url!)
    }

    func exchange(code: String, clientID: String, clientSecret: String) async {
        defer { connecting = false }
        var r = URLRequest(url: URL(string: "https://polarremote.com/v2/oauth2/token")!, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("Basic " + Data("\(clientID):\(clientSecret)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Accept")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "grant_type", value: "authorization_code"),
            .init(name: "code", value: code),
            .init(name: "redirect_uri", value: Self.redirectURI),
        ]
        r.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        struct Token: Decodable { let access_token: String? ; let error: String? }
        do {
            let (data, _) = try await URLSession.shared.data(for: r)
            let answer = try? JSONDecoder().decode(Token.self, from: data)
            guard let token = answer?.access_token else {
                error = answer?.error == "invalid_client" ? "Polar doesn't know this Client ID and Secret. Check both and try again."
                                                          : "Polar didn't accept the sign-in (\(answer?.error ?? "no reason given")). Try again."
                return
            }
            try await Polar.register(token)
            Keychain.set(token, for: .polar)
            hasToken = Keychain.get(.polar) != nil
            error = hasToken ? nil : "The Keychain didn't save Polar's token."
            Stores.shared.polar.refresh()
        } catch Polar.Failure.status(403) {
            error = "Accept Polar's consents at account.polar.com, then connect again."
        } catch Polar.Failure.status(let status) {
            error = "Polar refused to register Widgets Window (\(status)). Try again."
        } catch {
            self.error = "Couldn't reach Polar: \(error.localizedDescription)"
        }
    }

    func disconnect() {
        Keychain.set(nil, for: .polar)
        hasToken = false
        error = nil
        Stores.shared.polar.refresh()
    }
}
