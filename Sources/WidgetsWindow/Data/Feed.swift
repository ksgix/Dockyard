// Where a widget's data comes from. A feed fetches only while a widget that uses it is on the
// open page, keeps the last answer for next time, and can fill itself with made-up data for the
// gallery and `--demo`.
import AppKit
import SwiftUI

/// Anything that's awake while the window is open.
@MainActor
protocol Source: AnyObject {
    func opened()
    /// Every second.
    func second()
    /// ⌘R: read everything again, whatever its age.
    func reload()
    func closed()
}

extension Source {
    func opened() {}
    func second() {}
    func reload() {}
    func closed() {}
}

/// Why there's nothing to show, and what to do about it.
struct Problem: Error, Equatable {
    var text: String
    /// The account to set up in Settings.
    var account: Service?
    /// Or a page to open.
    var link: String?, button: String?
    /// Or an app to start.
    var app: String?

    static func connect(_ s: Service, _ text: String) -> Problem { Problem(text: text, account: s) }
    static func refused(_ s: Service) -> Problem { Problem(text: "\(s.title) didn't accept the sign-in. Check it in Settings.", account: s) }
}

@MainActor
class Feed: ObservableObject, Source {
    /// What this one is about: a city, a user name, a list of coins.
    let key: String
    let sample: Bool
    @Published var problem: Problem?
    @Published private(set) var loaded = false
    private var last = Date.distantPast
    private var failures = 0
    private var work: Task<Void, Never>?
    private var again = false

    /// Seconds between fetches.
    var every: Double { 600 }

    required init(key: String, sample: Bool) {
        self.key = key
        self.sample = sample
        if sample { fill(); loaded = true }
    }

    /// Gets new data, or throws a `Problem` to show.
    func load() async throws {}
    /// Made-up data.
    func fill() {}

    func opened() {}
    func closed() {}
    func second() { if !sample, work == nil, Date().timeIntervalSince(last) >= every { reload() } }

    func reload() {
        guard !sample else { return }
        guard work == nil else { again = true; return }
        last = Date()
        work = Task { [weak self] in
            do {
                try await self?.load()
                self?.worked()
            } catch let p as Problem {
                if Task.isCancelled { return }
                self?.problem = p
            } catch {
                if Task.isCancelled { return }
                self?.failed()
            }
            guard let self, !Task.isCancelled else { return }
            work = nil
            if again { again = false; reload() }
        }
    }

    /// No widget shows it any more.
    func stop() { work?.cancel(); work = nil; again = false }

    /// The options or the account changed.
    func forget() { loaded = false; problem = nil; last = .distantPast }

    private func worked() {
        failures = 0
        if problem != nil { problem = nil }
        if !loaded { loaded = true }
    }

    /// Keep what's shown, try again soon, and only say so if there's nothing to show.
    private func failed() {
        failures += 1
        last = Date().addingTimeInterval(-every + min(every, min(120, 5 * Double(failures))))
        if !loaded, failures >= 2 { problem = Problem(text: "Can't be reached right now. Trying again.") }
    }
}

/// The feeds in use, one for each kind and key, so two widgets never fetch the same thing.
@MainActor
final class Feeds {
    private var all: [String: Feed] = [:]
    let sample: Bool
    init(sample: Bool) { self.sample = sample }

    func get<F: Feed>(_ type: F.Type, _ key: String = "") -> F {
        let name = "\(type)|\(key)"
        if let f = all[name] as? F { return f }
        let f = F(key: key, sample: sample)
        all[name] = f
        return f
    }

    /// Lets go of every feed but these, and stops what they were fetching.
    func keep(_ wanted: Set<ObjectIdentifier>) {
        for (name, f) in all where !wanted.contains(ObjectIdentifier(f)) { f.stop(); all[name] = nil }
    }
    var count: Int { all.count }

    /// An account changed: whatever was fetched with the old one isn't true any more.
    func forgetAll() { all.values.forEach { $0.forget() } }
}

// MARK: - The web

enum Web {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 60
        c.httpCookieStorage = nil
        c.httpMaximumConnectionsPerHost = 4
        c.httpAdditionalHeaders = ["User-Agent": "WidgetsWindow/2.1 (macOS)"]
        return URLSession(configuration: c)
    }()

    struct Status: Error { let code: Int }

    static func url(_ base: String, _ query: [String: String] = [:]) throws -> URL {
        guard var c = URLComponents(string: base) else { throw URLError(.badURL) }
        if !query.isEmpty { c.queryItems = (c.queryItems ?? []) + query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        // A plus sign means a space to many servers.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = c.url, ["http", "https"].contains(url.scheme) else { throw URLError(.badURL) }
        return url
    }

    static func data(_ base: String, _ query: [String: String] = [:], headers: [String: String] = [:], method: String = "GET", body: Data? = nil, limit: Int = 12_000_000) async throws -> Data {
        try await answer(base, query, headers: headers, method: method, body: body, limit: limit).data
    }

    /// With what stands above the answer, where some keep the pass for the next question.
    static func answer(_ base: String, _ query: [String: String] = [:], headers: [String: String] = [:], method: String = "GET", body: Data? = nil, limit: Int = 12_000_000) async throws -> (data: Data, head: HTTPURLResponse?) {
        var r = URLRequest(url: try url(base, query), cachePolicy: .reloadIgnoringLocalCacheData)
        r.httpMethod = method
        r.httpBody = body
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await session.data(for: r)
        let head = response as? HTTPURLResponse, code = head?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw Status(code: code) }
        guard data.count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
        return (data, head)
    }

    static func json(_ base: String, _ query: [String: String] = [:], headers: [String: String] = [:], method: String = "GET", send: Any? = nil) async throws -> JSON {
        var h = headers
        var body: Data?
        if let send {
            body = try JSONSerialization.data(withJSONObject: send)
            h["Content-Type"] = "application/json"
        }
        let d = try await data(base, query, headers: h, method: method, body: body)
        return JSON(d.isEmpty ? nil : try JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed))
    }

    /// Unpacked here, and no larger than a widget can show.
    static func image(_ address: String, most: Int = 1600) async -> NSImage? {
        guard let d = try? await data(address) else { return nil }
        return await Task.detached(priority: .utility) { small(d, most) }.value
    }

    static func small(_ d: Data, _ most: Int) -> NSImage? {
        let choices: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: most]
        if let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), let cg = CGImageSourceCreateThumbnailAtIndex(s, 0, choices as CFDictionary) {
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        // Drawings, such as SVG.
        guard let i = NSImage(data: d), i.isValid else { return nil }
        return i
    }

    /// "gitlab.example.com/" as "https://gitlab.example.com". At home there's seldom a certificate.
    static func site(_ s: String, plain: Bool = false) -> String {
        var s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        return s.contains("://") ? s : (plain ? "http://" : "https://") + s
    }

    /// What a web form sends.
    static func form(_ fields: [String: String]) -> Data? {
        var c = URLComponents()
        c.queryItems = fields.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
    }

    /// Says which account a refusal is about.
    static func signedIn<T>(_ s: Service, _ ask: () async throws -> T) async throws -> T {
        do { return try await ask() } catch let e as Status where e.code == 401 || e.code == 403 { throw Problem.refused(s) }
    }
}

/// An answer from a server, read without trusting that anything is there.
struct JSON: @unchecked Sendable {
    let raw: Any?
    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }

    subscript(_ key: String) -> JSON { JSON((raw as? [String: Any])?[key]) }
    subscript(_ i: Int) -> JSON {
        guard let a = raw as? [Any], a.indices.contains(i) else { return JSON(nil) }
        return JSON(a[i])
    }
    var list: [JSON] { (raw as? [Any] ?? []).map(JSON.init) }
    var fields: [String: JSON] { (raw as? [String: Any] ?? [:]).mapValues(JSON.init) }
    var exists: Bool { raw != nil }
    var string: String? { raw as? String ?? (raw as? NSNumber)?.stringValue }
    var number: Double? {
        let n = (raw as? NSNumber)?.doubleValue ?? (raw as? String).flatMap(Double.init)
        return n.flatMap { $0.isFinite ? $0 : nil }
    }
    /// Never crashes on a number that's too big for an Int.
    var int: Int? { number.flatMap { abs($0) < 1e15 ? Int($0.rounded()) : nil } }
    var bool: Bool? { raw as? Bool }
    /// 2026-12-16T09:30:00Z, with or without fractions, or only the day.
    var date: Date? { string.flatMap(Dates.read) }
}

enum Dates {
    private static let formatters: [DateFormatter] = ["yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX", "yyyy-MM-dd'T'HH:mmXXXXX",
                                                      "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss Z", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd",
                                                      "EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, dd MMM yyyy HH:mm Z"].map { f in
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = f
        return d
    }

    static func read(_ s: String) -> Date? {
        for f in formatters { if let d = f.date(from: s) { return d } }
        return nil
    }

    /// 2026-12-16, whatever calendar the Mac uses.
    static func day(_ d: Date) -> String { formatters[8].string(from: d) }

    static func minute(_ d: Date) -> String { formatters[5].string(from: d) }

    /// "5m", "3h", "2d" ago.
    static func ago(_ d: Date, now: Date = Date()) -> String {
        let s = Int(now.timeIntervalSince(d))
        if s < 60 { return "now" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86400 { return "\(s / 3600)h" }
        return "\(s / 86400)d"
    }
}
