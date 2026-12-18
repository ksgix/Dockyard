// Apps on this Mac that answer AppleScript: Things, OmniFocus, Mail and Notes. Nothing is asked
// unless a widget that shows it is on the open page, and an app that isn't running stays closed.
import AppKit

@MainActor
enum Script {
    struct App { let name: String, ids: [String] }
    static let things = App(name: "Things", ids: ["com.culturedcode.ThingsMac"])
    static let omnifocus = App(name: "OmniFocus", ids: ["com.omnigroup.OmniFocus4", "com.omnigroup.OmniFocus3"])
    static let mail = App(name: "Mail", ids: ["com.apple.mail"])
    static let notes = App(name: "Notes", ids: ["com.apple.Notes"])

    /// `lines` go inside a `tell` for the app. What you typed is passed along as `argv`, never as part of the script.
    static func ask(_ app: App, _ lines: String, _ args: [String] = []) async throws -> String {
        guard let id = app.ids.first(where: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }) else { throw Problem(text: "\(app.name) isn't on this Mac.") }
        guard let running = app.ids.first(where: { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }) else {
            throw Problem(text: "\(app.name) isn't running.", button: "Open \(app.name)", app: id)
        }
        switch await NowPlaying.osascript(wrap(running, lines), args) {
        case .success(let text): return text
        case .failure(let e):
            if e.contains("-1743") { throw Problem(text: "Allow Widgets Window to control \(app.name).", link: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation", button: "Open System Settings") }
            throw URLError(.cannotParseResponse)
        }
    }

    nonisolated static func wrap(_ id: String, _ lines: String) -> String { "on run argv\nwith timeout of 20 seconds\ntell application id \"\(id)\"\n\(lines)\nend tell\nend timeout\nend run" }

    /// One thing a line, its parts separated by tabs.
    nonisolated static func rows(_ s: String) -> [[String]] { s.components(separatedBy: "\n").filter { !$0.isEmpty }.map { $0.components(separatedBy: "\t") } }

    static let thingsToday = """
    set out to ""
    repeat with t in to dos of list id "TMTodayListSource"
      if status of t is open then
        set d to ""
        set x to due date of t
        if x is not missing value then set d to (year of x as text) & "-" & (month of x as integer as text) & "-" & (day of x as text)
        set out to out & id of t & tab & d & tab & name of t & linefeed
      end if
    end repeat
    return out
    """

    static let focusToday = """
    JSON.stringify(flattenedTasks.filter(t => [Task.Status.Overdue, Task.Status.DueSoon].includes(t.taskStatus) || (t.flagged && [Task.Status.Available, Task.Status.Next].includes(t.taskStatus))).slice(0, 80).map(t => ({id: t.id.primaryKey, name: t.name, due: t.dueDate ? t.dueDate.getTime() / 1000 : null, flagged: t.flagged})))
    """

    static let newMail = """
    set out to (unread count of inbox as text) & linefeed
    set boxes to {}
    repeat with a in accounts
      repeat with x in {"INBOX", "Inbox"}
        try
          set b to mailbox (x as text) of a
          count of messages of b
          set end of boxes to b
          exit repeat
        end try
      end repeat
    end repeat
    if boxes is {} then set boxes to {inbox}
    repeat with b in boxes
      set n to count of messages of b
      if n > 12 then set n to 12
      repeat with i from 1 to n
        set m to message i of b
        set out to out & (id of m as text) & tab & (read status of m as text) & tab & (((current date) - (date received of m)) as integer as text) & tab & (extract name from sender of m) & tab & (message id of m) & tab & (subject of m) & linefeed
      end repeat
    end repeat
    return out
    """

    static let newNotes = """
    set out to ""
    set n to count of notes
    if n > 14 then set n to 14
    repeat with i from 1 to n
      set t to note i
      if not (password protected of t) then
        set b to plaintext of t
        if length of b > 400 then set b to text 1 thru 400 of b
        set AppleScript's text item delimiters to {return, linefeed, tab}
        set p to text items of b
        set AppleScript's text item delimiters to " "
        set b to p as text
        set AppleScript's text item delimiters to ""
        set out to out & id of t & tab & (((current date) - (modification date of t)) as integer as text) & tab & name of t & tab & b & linefeed
      end if
    end repeat
    return out
    """
}

// MARK: - Mail

final class MailFeed: Feed {
    struct Letter: Identifiable, Equatable { let id: String, from: String, subject: String, message: String, date: Date, isNew: Bool }
    @Published private(set) var letters: [Letter] = []
    @Published private(set) var unread = 0
    override var every: Double { 120 }

    override func load() async throws {
        let r = Self.read(try await Script.ask(Script.mail, Script.newMail))
        unread = r.unread
        if r.letters != letters { letters = r.letters }
    }
    nonisolated static func read(_ s: String, now: Date = Date()) -> (unread: Int, letters: [Letter]) {
        let rows = Script.rows(s)
        return (Int(rows.first?.first ?? "") ?? 0, rows.dropFirst().compactMap { r -> Letter? in
            guard r.count >= 6, let ago = Double(r[2]) else { return nil }
            // To the minute, so nothing changes when nothing is new.
            let t = (now.timeIntervalSince1970 - ago) / 60
            return Letter(id: r[0], from: r[3], subject: r[5...].joined(separator: " "), message: r[4], date: Date(timeIntervalSince1970: t.rounded() * 60), isNew: r[1] == "false")
        }.sorted { $0.date > $1.date })
    }
    override func fill() {
        unread = 3
        letters = [("Nora Lind", "Photos from the weekend", 4, true), ("The Rail Company", "Your ticket to Porto", 38, true), ("Tom", "Re: Lunch on Thursday?", 95, true), ("City Library", "Two books are due next week", 300, false), ("Ana Costa", "Notes from the meeting", 460, false), ("Bike Shop", "Your bike is ready", 1500, false)]
            .enumerated().map { Letter(id: "\($0)", from: $1.0, subject: $1.1, message: "", date: Date().addingTimeInterval(-60 * Double($1.2)), isNew: $1.3) }
    }
}

// MARK: - Notes

/// Apple Notes, or a folder of Markdown files such as an Obsidian vault. The key is "apple", or what to show and the folder.
final class NotesFeed: Feed {
    struct Page: Identifiable, Equatable { let id: String, title: String, text: String, date: Date; var isToDo = false }
    @Published private(set) var pages: [Page] = []
    override var every: Double { 60 }
    private var parts: [String] { key.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init) }
    var isApple: Bool { parts.first == "apple" }

    override func load() async throws {
        if isApple {
            let p = Self.apple(try await Script.ask(Script.notes, Script.newNotes))
            if p != pages { pages = p }
            return
        }
        let folder = parts.count > 1 ? parts[1] : "", todos = parts.first == "todos"
        guard !folder.isEmpty else { throw Problem(text: "Choose your vault or notes folder in this widget's options.") }
        let p = try await Task.detached(priority: .utility) { try Self.markdown(folder, todos: todos) }.value
        if p != pages { pages = p }
    }

    func open(_ p: Page) {
        guard !sample else { return }
        if isApple {
            Board.shared.close()
            Task { _ = try? await Script.ask(Script.notes, "show note id (item 1 of argv)\nactivate", [p.id]) }
        } else {
            let file = p.id.components(separatedBy: "#line")[0]
            if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "md.obsidian") != nil, let u = try? Self.obsidian(file) { Apps.open(url: u, yours: true) } else {
                Board.shared.close()
                NSWorkspace.shared.open(URL(fileURLWithPath: file))
            }
        }
    }
    nonisolated static func obsidian(_ path: String) throws -> String {
        var c = URLComponents()
        c.scheme = "obsidian"; c.host = "open"; c.queryItems = [URLQueryItem(name: "path", value: path)]
        guard let u = c.string else { throw URLError(.badURL) }
        return u.replacingOccurrences(of: "+", with: "%2B")
    }

    nonisolated static func apple(_ s: String, now: Date = Date()) -> [Page] {
        Script.rows(s).compactMap { r -> (Double, Page)? in
            guard r.count >= 3, let ago = Double(r[1]) else { return nil }
            var text = r.count > 3 ? r[3] : ""
            // The first line is the title again.
            if text.hasPrefix(r[2]) { text = String(text.dropFirst(r[2].count)) }
            return (ago, Page(id: r[0], title: r[2], text: text.trimmingCharacters(in: .whitespaces), date: Date(timeIntervalSince1970: ((now.timeIntervalSince1970 - ago) / 60).rounded() * 60)))
            // By the second they're from, as the dates are whole minutes.
        }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    nonisolated static func markdown(_ folder: String, todos: Bool) throws -> [Page] {
        let url = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath), keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard FileManager.default.fileExists(atPath: url.path) else { throw Problem(text: "That folder isn't there any more. Choose it again in this widget's options.") }
        let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants])?.prefix(20000).compactMap { $0 as? URL } ?? []
        let newest = all.filter { $0.pathExtension.lowercased() == "md" }.compactMap { u -> (URL, Date)? in
            guard let v = try? u.resourceValues(forKeys: Set(keys)), (v.fileSize ?? 0) < 2_000_000 else { return nil }
            return (u, v.contentModificationDate ?? .distantPast)
        }.sorted { $0.1 > $1.1 }.prefix(todos ? 150 : 14)
        var out: [Page] = []
        for (u, date) in newest {
            guard let text = try? String(contentsOf: u, encoding: .utf8) else { continue }
            let name = u.deletingPathExtension().lastPathComponent
            if todos { out += Self.todos(text).map { Page(id: "\(u.path)#line\($0.line)", title: $0.text, text: name, date: date, isToDo: true) }; if out.count >= 60 { break } } else { out.append(Page(id: u.path, title: name, text: preview(text), date: date)) }
        }
        return out
    }
    nonisolated static func todos(_ text: String) -> [(line: Int, text: String)] {
        text.components(separatedBy: "\n").enumerated().compactMap { i, l in
            let t = l.trimmingCharacters(in: .whitespaces)
            guard let r = t.range(of: #"^[-*+] \[ \] "#, options: .regularExpression) else { return nil }
            let s = plain(String(t[r.upperBound...]))
            return s.isEmpty ? nil : (i, s)
        }
    }
    /// The first words, without the properties on top and the marks.
    nonisolated static func preview(_ text: String) -> String {
        var t = text
        if t.hasPrefix("---\n"), let end = t.range(of: "\n---", range: t.index(t.startIndex, offsetBy: 3)..<t.endIndex) { t = String(t[end.upperBound...]) }
        let lines = t.prefix(1500).components(separatedBy: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " #>-*\t")) }.filter { !$0.isEmpty }
        return String(plain(lines.joined(separator: " ")).prefix(300))
    }
    /// [[links]] and [links](to) as their words.
    nonisolated private static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: #"!?\[\[(?:[^\]|]*\|)?([^\]]*)\]\]"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"!?\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"[*_`]{1,3}"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    override func fill() {
        let now = Date()
        if parts.first == "todos" {
            pages = [("Ask about the window seats", "Trip to Porto"), ("Find the old bicycle pump", "Home"), ("Send Ana the recipe", "Today"), ("Read the last chapter again", "Book club"), ("Paint the balcony door", "Home"), ("Book the dentist", "Today")]
                .enumerated().map { Page(id: "\($0)", title: $1.0, text: $1.1, date: now, isToDo: true) }
        } else {
            pages = [("Trip to Porto", "Train at nine, then the market. Ask about window seats and the river walk.", 12), ("Soup for Sunday", "Two leeks, potatoes, a lemon. Leave the cream for the end.", 190), ("Book club", "Everyone liked the lighthouse. Next time at Tom's.", 1500), ("Ideas for the balcony", "Herbs on the left, the tall grass behind, and a lamp that needs no cable.", 4000), ("Words I keep forgetting", "Susurrus, petrichor, apricity.", 9000)]
                .enumerated().map { Page(id: "\($0)", title: $1.0, text: $1.1, date: now.addingTimeInterval(-60 * Double($1.2))) }
        }
    }
}
