// Sleep, recovery, heart rate, workouts and activity from a Polar watch, through Polar AccessLink
// (https://www.polar.com/accesslink-api). The data is as new as the watch's last sync.
import Foundation

@MainActor
final class Polar: ObservableObject {
    @Published var day: PolarDay?
    @Published var error: String?
    private var lastFetch = Date.distantPast
    private var failures = 0
    private nonisolated static let base = "https://www.polaraccesslink.com/v3"
    /// The last 30 days of workouts as Polar lists them, and the recordings and heart rate
    /// zones of those on the strip. A recording never changes, so each is fetched once.
    private var exercises: [[String: Any]] = []
    private var recordings: [String: [String: Any]] = [:]
    /// The last weeks' workouts, without their recordings, and nights.
    @Published var past: [PolarDay.Workout] = []
    @Published var nights: [PolarDay.Night] = []

    func tick(maxAge: Double = 10 * 60) {
        if Date().timeIntervalSince(lastFetch) >= maxAge { refresh() }
    }

    func refresh() {
        guard !Demo.isOn else { return }
        lastFetch = Date()
        guard let token = Keychain.get(.polar) else { day = nil; error = nil; exercises = []; recordings = [:]; return }
        let today = Self.name(Date())
        let yesterday = Self.name(Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date())
        Task {
            do {
                async let sleep = Self.get("/users/sleep", token)
                async let recharge = Self.get("/users/nightly-recharge", token)
                async let before = Self.get("/users/continuous-heart-rate/\(yesterday)", token)
                async let heart = Self.get("/users/continuous-heart-rate/\(today)", token)
                async let activity = Self.get("/users/activities/\(today)", token)
                async let trained = Self.get("/exercises", token)
                let all = try await [sleep, recharge, before, heart, activity]
                // Without the workouts there's still a day to show.
                if let list = try? await trained { exercises = list.json as? [[String: Any]] ?? [] }
                // Not on the main thread: it can take long enough to stop an animation.
                @MainActor func read() async -> PolarDay {
                    let trained = Answer(json: exercises.map { $0.merging(recordings[$0["id"] as? String ?? ""] ?? [:]) { _, new in new } })
                    return await Task.detached(priority: .userInitiated) {
                        PolarDay(sleep: all[0].json, recharge: all[1].json, heart: [all[2].json, all[3].json], activity: all[4].json, exercises: trained.json as? [Any] ?? [])
                    }.value
                }
                let first = await read()
                let weeks = exercises.compactMap { PolarDay.workout($0, .current) }.sorted { $0.start < $1.start }
                if weeks != past { past = weeks }
                let slept = PolarDay.nights(all[0].json)
                if slept != nights { nights = slept }
                let shown = first.workouts.map(\.id)
                recordings = recordings.filter { shown.contains($0.key) }
                let missing = shown.filter { recordings[$0] == nil }
                for id in missing {
                    guard let name = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                          let full = try? await Self.get("/exercises/\(name)?samples=true&zones=true", token).json as? [String: Any] else { continue }
                    recordings[id] = full.filter { ["samples", "heart_rate_zones", "heart-rate-zones"].contains($0.key) }
                }
                failures = 0
                guard PolarAuth.shared.hasToken else { return }   // disconnected meanwhile
                if all.allSatisfy(\.refused) {
                    day = nil
                    error = "Polar won't share your data yet. Accept its consents at account.polar.com."
                } else {
                    let new = missing.isEmpty ? first : await read()
                    guard PolarAuth.shared.hasToken else { return }
                    if new != day { day = new }
                    error = nil
                }
            } catch Failure.signedOut {
                day = nil
                error = "Polar signed Widgets Window out. Connect it again."
            } catch {
                // Keep what's shown, and only say so if it keeps failing (see Habits).
                failures += 1
                if day == nil && failures >= 3 { self.error = "Polar can't be reached right now." }
                lastFetch = Date().addingTimeInterval(-10 * 60 + min(60, 5 * Double(failures)))
            }
        }
    }

    enum Failure: Error { case signedOut, status(Int) }

    struct Answer: @unchecked Sendable {
        var json: Any?
        /// 403: a consent is missing, or this account can't have this data.
        var refused = false
    }

    /// Days without data answer 204 or 404, which isn't an error.
    nonisolated static func get(_ path: String, _ token: String) async throws -> Answer {
        var r = URLRequest(url: URL(string: base + path)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: r)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return Answer(json: try JSONSerialization.jsonObject(with: data))
        case 204, 404: return Answer()
        case 403: return Answer(refused: true)
        case 401: throw Failure.signedOut
        case let code: throw Failure.status(code)
        }
    }

    /// Lets this Polar account's data be read. Needed once after signing in; 409 means it's
    /// already done. The member ID is only a label on Polar's side, so it's a random one.
    nonisolated static func register(_ token: String) async throws {
        var r = URLRequest(url: URL(string: base + "/users")!, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["member-id": UUID().uuidString])
        let code = (try await URLSession.shared.data(for: r).1 as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) || code == 409 else { throw Failure.status(code) }
    }

    /// 2026-12-15, whatever calendar the Mac uses.
    private static func name(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}
