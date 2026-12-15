// How much of your Claude limits is used. Claude Code knows it after each answer; a small
// add-on for it (claude-code/dockyard-usage) writes the numbers to a file, and this reads it.
// When the file is old, or on ⌘R, Widgets Window runs Claude Code's own `/usage` command, which
// uses none of your limits. Widgets Window never sees your Claude sign-in.
import Foundation

struct ClaudeLimit: Equatable {
    var percent: Double
    var resets: Date?

    /// Percent used now: nothing once the limit has been reset.
    func used(at now: Date) -> Double { hasReset(at: now) ? 0 : percent }
    func hasReset(at now: Date) -> Bool { resets.map { $0 <= now } ?? false }

    func caption(at now: Date) -> String {
        guard let resets else { return "" }
        let left = resets.timeIntervalSince(now)
        if left <= 0 { return Calendar.current.isDate(resets, inSameDayAs: now) ? "reset at \(resets.formatted(date: .omitted, time: .shortened))" : "has been reset" }
        return left < 24 * 3600 ? "resets in \(Int(left).durationText)" : "resets \(resets.formatted(.dateTime.weekday(.wide)))"
    }

    /// The moment itself, for a closer look.
    func exact(at now: Date) -> String {
        guard let resets, resets > now else { return caption(at: now) }
        let time = resets.formatted(date: .omitted, time: .shortened)
        return resets.timeIntervalSince(now) < 24 * 3600 ? "resets at \(time)" : "resets \(resets.formatted(.dateTime.weekday(.abbreviated))), \(time)"
    }

    /// `{"limits": [{"kind": "five_hour", "percentUsed": 23.5, "resetsAt": "2026-12-15T09:50:00.016Z"}]}`
    static func read(_ data: Data) -> [String: ClaudeLimit]? {
        guard let list = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["limits"] as? [[String: Any]] else { return nil }
        var limits: [String: ClaudeLimit] = [:]
        for l in list {
            guard let kind = l["kind"] as? String, let percent = (l["percentUsed"] as? NSNumber)?.doubleValue else { continue }
            limits[kind] = ClaudeLimit(percent: min(100, max(0, percent)), resets: (l["resetsAt"] as? String).flatMap(date))
        }
        return limits.isEmpty ? nil : limits
    }

    /// What `claude -p /usage` prints, such as
    /// "Current session: 12% used · 3m of 5h · resets Dec 15 at 3:50pm (Europe/London)".
    static func read(usage text: String, now: Date) -> [String: ClaudeLimit]? {
        var limits: [String: ClaudeLimit] = [:]
        for line in text.split(separator: "\n") {
            let kind = line.hasPrefix("Current session:") ? "five_hour" : line.hasPrefix("Current week (all models):") ? "seven_day" : nil
            guard let kind, let used = line.firstMatch(of: #/: (\d+(?:\.\d+)?)% used/#), let percent = Double(used.1) else { continue }
            limits[kind] = ClaudeLimit(percent: min(100, percent), resets: resetTime(line, now))
        }
        return limits.isEmpty ? nil : limits
    }

    private static func resetTime(_ line: Substring, _ now: Date) -> Date? {
        guard let m = line.firstMatch(of: #/resets (?:([A-Z][a-z]{2}) (\d{1,2})(?: at |, ))?(\d{1,2})(?::(\d{2}))?(am|pm) \(([^)]+)\)/#),
              let zone = TimeZone(identifier: String(m.6)), let hour = Int(m.3) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var time = DateComponents()
        time.hour = hour % 12 + (m.5 == "pm" ? 12 : 0)
        time.minute = m.4.flatMap { Int($0) } ?? 0
        if let name = m.1, let day = m.2.flatMap({ Int($0) }) {
            guard let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"].firstIndex(of: String(name)) else { return nil }
            time.month = month + 1
            time.day = day
        }
        // The year, and sometimes the day, isn't said: it's the next such time.
        return calendar.nextDate(after: now.addingTimeInterval(-120), matching: time, matchingPolicy: .nextTime)
    }

    /// The file the add-on writes, for `read` above.
    static func file(_ limits: [String: ClaudeLimit]) -> Data? {
        let list = limits.sorted { $0.key < $1.key }.map { kind, l -> [String: Any] in
            var entry: [String: Any] = ["kind": kind, "percentUsed": l.percent]
            if let resets = l.resets { entry["resetsAt"] = ISO8601DateFormatter().string(from: resets) }
            return entry
        }
        return try? JSONSerialization.data(withJSONObject: ["limits": list])
    }

    private static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions.insert(.withFractionalSeconds)
        return f.date(from: s)
    }
}

@MainActor
final class ClaudeUsage: ObservableObject {
    @Published var session: ClaudeLimit?
    @Published var week: ClaudeLimit?
    /// Whether Claude Code has the add-on. It loads it in the next session that's started.
    @Published private(set) var hasAddOn = false
    @Published private(set) var error: String?
    /// Claude Code is being asked right now.
    @Published private(set) var asking = false
    /// When the numbers are from, if asking for newer ones didn't work.
    @Published private(set) var old: Date?
    private var read: Date?
    private var asked = Date.distantPast

    private let file = Sandbox.dataDirectory.appendingPathComponent("claude-usage.json")
    private static let addOn = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/skills/dockyard-usage", isDirectory: true)

    /// Only looks at the file's date, unless it changed. Asks when that's over five minutes old.
    func tick() {
        guard !Demo.isOn else { return }
        look()
        if Date().timeIntervalSince(max(asked, read ?? .distantPast)) >= 5 * 60 { refresh() }
    }

    /// Asks Claude Code, if you've added the add-on.
    func refresh() {
        guard !Demo.isOn, !Sandbox.isOn, hasAddOn, !asking else { return }
        asking = true
        asked = Date()
        Task {
            let text = await ClaudeCode.usage()
            asking = false
            if let limits = text.flatMap({ ClaudeLimit.read(usage: $0, now: Date()) }), let data = ClaudeLimit.file(limits),
               (try? data.write(to: file, options: .atomic)) != nil {
                old = nil
                look()
            } else {
                old = read
            }
        }
    }

    private func look() {
        let has = FileManager.default.fileExists(atPath: Self.addOn.path)
        if has != hasAddOn { hasAddOn = has }
        guard let changed = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date, changed != read,
              // Half written: the next tick reads it.
              let data = try? Data(contentsOf: file), let limits = ClaudeLimit.read(data) else { return }
        read = changed
        old = nil
        session = limits["five_hour"]
        week = limits["seven_day"]
    }

    /// Copies the add-on from the app to where Claude Code looks for them.
    func install() {
        guard !Sandbox.isOn else { error = Sandbox.disabledNote; return }
        guard let source = Bundle.main.url(forResource: "dockyard-usage", withExtension: nil) else { error = "The add-on is missing from this build."; return }
        do {
            try FileManager.default.createDirectory(at: Self.addOn.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: Self.addOn.path) { try FileManager.default.copyItem(at: source, to: Self.addOn) }
            error = nil
            tick()
        } catch { self.error = "The add-on couldn't be copied: \(error.localizedDescription)" }
    }
}

/// Claude Code itself, as its own app or the Claude app installed it.
enum ClaudeCode {
    static func find() -> URL? {
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser
        var places = [home.appendingPathComponent(".local/bin/claude"), home.appendingPathComponent(".claude/local/claude"),
                      URL(fileURLWithPath: "/opt/homebrew/bin/claude"), URL(fileURLWithPath: "/usr/local/bin/claude")]
        // The Claude app keeps each version in a folder of its own.
        let app = home.appendingPathComponent("Library/Application Support/Claude")
        for folder in ["claude-code", "claude-code-fixed"] {
            let versions = inside(app.appendingPathComponent(folder))
            places += (versions + versions.flatMap(inside)).map { $0.appendingPathComponent("claude.app/Contents/MacOS/claude") }
        }
        func changed(_ url: URL) -> Date {
            (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        return places.filter { fm.isExecutableFile(atPath: $0.path) }.max { changed($0) < changed($1) }
    }

    private static func inside(_ folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    }

    /// The answer to `/usage`. It takes about a second, sends no message and leaves no session
    /// behind. Safe mode skips your own hooks, plugins and servers.
    static func usage() async -> String? {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: run()) }
        }
    }

    private static func run() -> String? {
        guard let tool = find() else { return nil }
        // An empty folder, so there's no project to look at.
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("dockyard-usage", isDirectory: true)
        try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        let p = Process(), out = Pipe()
        p.executableURL = tool
        p.arguments = ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--strict-mcp-config", "--safe-mode"]
        p.currentDirectoryURL = empty
        p.environment = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TMPDIR": NSTemporaryDirectory()]
        p.standardInput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.standardOutput = out
        guard (try? p.run()) != nil else { return nil }
        let late = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: late)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        late.cancel()
        guard p.terminationStatus == 0 else { return nil }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["result"] as? String
    }
}
