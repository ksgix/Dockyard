// Signing in to Strava, Oura, WHOOP and Withings with your own app there. The browser comes back to this
// Mac with a code, which is swapped for tokens. They're kept in the Keychain and renewed here.
import AppKit

@MainActor
final class OAuth: ObservableObject {
    static let shared = OAuth()
    nonisolated static let redirect = "http://localhost:8723/callback"

    struct Site {
        var authorize: String, token: String, scope: String
        var extra: [String: String] = [:]
        /// What the token page wants besides the usual.
        var ask: [String: String] = [:]
    }
    private struct Tokens: Codable { var access: String, refresh: String?, expires: Date }

    @Published private(set) var connecting: Service?
    @Published private(set) var errors: [Service: String] = [:]
    private var catcher: OAuthCodeCatcher?
    private var renewing: [Service: Task<Tokens, Error>] = [:]

    func connect(_ s: Service) {
        guard let site = s.oauth, connecting == nil else { return }
        let id = Accounts.shared.value(s, "client"), secret = Accounts.shared.value(s, "secret")
        guard !id.isEmpty, !secret.isEmpty else { errors[s] = "Fill in the Client ID and Secret first."; return }
        errors[s] = nil
        connecting = s
        let state = UUID().uuidString
        let catcher = OAuthCodeCatcher(port: 8723, expectedState: state, service: s.title)
        self.catcher = catcher
        catcher.start { [weak self] code in
            Task { @MainActor in
                guard let self else { return }
                self.catcher = nil
                defer { self.connecting = nil }
                guard let code else { self.errors[s] = "\(s.title) sign-in didn't finish. Try again."; return }
                do {
                    self.save(s, try await Self.ask(site, ["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect, "client_id": id, "client_secret": secret], old: nil))
                    Accounts.shared.changed()
                } catch let e as Web.Status { self.errors[s] = "\(s.title) didn't accept the sign-in (\(e.code)). Check the Client ID, Secret and redirect URL."
                } catch { self.errors[s] = "Couldn't reach \(s.title): \(error.localizedDescription)" }
            }
        }
        var q = site.extra
        q["response_type"] = "code"; q["client_id"] = id; q["redirect_uri"] = Self.redirect; q["scope"] = site.scope; q["state"] = state
        if let url = try? Web.url(site.authorize, q) { NSWorkspace.shared.open(url) }
    }

    /// A token that still works, renewed first if it has to be.
    func token(_ s: Service) async throws -> String {
        guard let site = s.oauth, let data = Keychain.get(.init("\(s.rawValue).oauth"))?.data(using: .utf8),
              let now = try? JSONDecoder().decode(Tokens.self, from: data) else { throw Problem.connect(s, "Connect \(s.title) to see this.") }
        if now.expires > Date().addingTimeInterval(120) { return now.access }
        guard let refresh = now.refresh else { throw Problem.refused(s) }
        // WHOOP's refresh token works once, so two widgets must not both use it.
        if let t = renewing[s] { return try await t.value.access }
        let id = Accounts.shared.value(s, "client"), secret = Accounts.shared.value(s, "secret")
        let t = Task { try await Self.ask(site, ["grant_type": "refresh_token", "refresh_token": refresh, "client_id": id, "client_secret": secret], old: refresh) }
        renewing[s] = t
        defer { renewing[s] = nil }
        do {
            let new = try await t.value
            save(s, new)
            return new.access
        } catch let e as Web.Status where (400..<500).contains(e.code) && e.code != 429 { throw Problem.refused(s) }
    }

    private func save(_ s: Service, _ t: Tokens) {
        if let d = try? JSONEncoder().encode(t) { Keychain.set(String(decoding: d, as: UTF8.self), for: .init("\(s.rawValue).oauth")) }
    }

    private nonisolated static func ask(_ site: Site, _ form: [String: String], old: String?) async throws -> Tokens {
        var c = URLComponents()
        c.queryItems = form.merging(site.ask) { a, _ in a }.map { URLQueryItem(name: $0.key, value: $0.value) }
        let body = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let d = try await Web.data(site.token, headers: ["Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json"], method: "POST", body: body)
        var j = JSON(try JSONSerialization.jsonObject(with: d))
        // Withings wraps its answer.
        if j["body"].exists { j = j["body"] }
        guard let access = j["access_token"].string else { throw URLError(.cannotParseResponse) }
        return Tokens(access: access, refresh: j["refresh_token"].string ?? old, expires: Date().addingTimeInterval(j["expires_in"].number ?? 3600))
    }
}
