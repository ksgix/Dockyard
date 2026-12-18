// Mail, notes, tracked time, flashcards, a thought for the day, and three things that need no app:
// water, breathing and sums.
import SwiftUI

extension Catalog {
    static let deskWidgets: [WidgetSpec] = [
        .fed("mail", "New mail", "envelope.fill", .tasks, "What's new in Apple Mail, from all your accounts", size: (4, 4), least: (3, 2), most: (7, 10), scales: false, keywords: "apple mail gmail outlook icloud email inbox",
             options: [.toggle("new", "Only unread")], MailFeed.self) { f, c in MailTile(feed: f, onlyNew: c.options.on("new")) },
        .fed("notes", "Notes", "note.text", .tasks, "Your newest notes from Apple Notes or Obsidian, or the open to-dos in them", size: (3, 4), least: (3, 2), most: (7, 10), scales: false, keywords: "apple notes obsidian markdown logseq vault to do",
             options: [.choice("from", "From", [("apple", "Apple Notes"), ("folder", "Obsidian, or a folder of Markdown files")]), WidgetOption(id: "folder", title: "Folder", form: .file(folders: true)).only("from", "folder"),
                       .choice("show", "Show", [("notes", "The newest notes"), ("todos", "Open to-dos")]).only("from", "folder")],
             NotesFeed.self, key: { $0["from"] == "folder" ? $0["show"] + "|" + $0["folder"] : "apple" }) { f, _ in NotesTile(feed: f) },
        .fed("toggl", "Tracked time", "stopwatch.fill", .code, "The running timer, and today by project", size: (3, 3), least: (3, 2), most: (6, 6), keywords: "toggl track time tracking work hours",
             services: { _ in [.toggl] }, TogglFeed.self) { f, _ in TogglTile(feed: f) },
        .fed("anki", "Flashcards", "rectangle.on.rectangle.angled", .tasks, "The Anki cards waiting for you today", size: (3, 3), least: (2, 2), most: (6, 6), keywords: "anki cards learning study", AnkiFeed.self) { f, _ in AnkiTile(feed: f) },
        .fed("quote", "A thought", "quote.opening", .fun, "A quote for the day, or your own highlights from Readwise", size: (4, 2), least: (3, 2), most: (10, 6), keywords: "quote readwise highlights kindle",
             options: [.choice("from", "From", [("zen", "Quote of the day"), ("readwise", "Your Readwise highlights")], note: "The quotes of the day come from ZenQuotes.io.")],
             services: { $0["from"] == "readwise" ? [.readwise] : [] }, QuoteFeed.self, key: { $0["from"] }) { f, _ in QuoteTile(feed: f) },
        WidgetSpec("water", "Water", "drop.fill", .health, "Click for every glass, and the tank fills up", size: (2, 3), least: (2, 2), most: (5, 6), keywords: "drink glasses hydration",
                   options: [.choice("goal", "Glasses a day", (4...14).map { ("\($0)", "\($0)") }, usual: "8")]) { c in
            WaterTile(saved: c.options["drunk"], goal: c.options.number("goal") ?? 8) { c.change("drunk", $0) }
        },
        WidgetSpec("breathe", "Breathe", "wind", .health, "Click, and breathe with the circle", size: (3, 3), least: (2, 2), most: (7, 7), keywords: "breathing calm meditation relax",
                   options: [.choice("way", "Rhythm", Breath.ways.map { ($0.id, $0.name) })]) { BreatheTile(way: Breath.way($0.options["way"])) },
        WidgetSpec("calculator", "Calculator", "plus.forwardslash.minus", .mac, "Type a sum, or press the keys", size: (3, 4), least: (2, 1), most: (5, 7), scales: false, keywords: "sums maths calculator") { _ in CalculatorTile() },
    ]
}

// MARK: - Mail and notes

private struct MailTile: View {
    let feed: MailFeed
    let onlyNew: Bool
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            let letters = onlyNew ? f.letters.filter(\.isNew) : f.letters
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: "Mail", side: f.unread == 0 ? "All read" : "\(f.unread) unread", help: "Open Mail") { Apps.open(Script.mail.ids[0]) }
                if letters.isEmpty { Nothing(text: "No new mail.") } else {
                    Rows(items: letters, height: 50, gap: 4) { m in
                        HStack(spacing: 11 * u) {
                            Face(name: m.from, size: 34).overlay(alignment: .topTrailing) {
                                if m.isNew { Circle().fill(Palette.blue).frame(width: 11 * u, height: 11 * u).overlay(Circle().strokeBorder(.black.opacity(0.45), lineWidth: 1.5 * u)).offset(x: 2 * u, y: -2 * u) }
                            }
                            VStack(alignment: .leading, spacing: 1 * u) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(m.from).font(.system(size: 14 * u, weight: m.isNew ? .bold : .medium)).lineLimit(1)
                                    Spacer(minLength: 4 * u)
                                    Text(Dates.ago(m.date)).font(.system(size: 12 * u)).monospacedDigit().foregroundStyle(.quiet)
                                }
                                Text(m.subject.isEmpty ? "No subject" : m.subject).font(.system(size: 13 * u)).opacity(m.isNew ? 0.95 : 0.65).lineLimit(1)
                            }
                        }
                        .frame(height: 50 * u).opens { Self.open(m) }
                    }
                }
            }
        }
        .card()
    }
    /// The letter itself, by its Message-ID. That comes from whoever sent it, so every sign but letters and digits is spelled out.
    private static func open(_ m: MailFeed.Letter) {
        guard !m.message.isEmpty, let id = "<\(m.message)>".addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { Apps.open(Script.mail.ids[0]); return }
        Apps.open(url: "message://" + id, yours: true)
    }
}

private struct NotesTile: View {
    let feed: NotesFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            let todos = f.pages.contains(where: \.isToDo)
            VStack(alignment: .leading, spacing: 10 * u) {
                if f.isApple { Heading(text: "Notes", help: "Open Notes") { Apps.open(Script.notes.ids[0]) } } else { Heading(text: todos ? "To do" : "Notes", side: todos ? "\(f.pages.count)" : "") }
                if f.pages.isEmpty { Nothing(text: f.key.hasPrefix("todos") ? "Nothing left to do." : "No notes yet.") } else {
                    Rows(items: f.pages, height: todos ? 42 : 62, gap: 4) { p in
                        Group {
                            if p.isToDo {
                                HStack(spacing: 11 * u) {
                                    Circle().strokeBorder(Palette.yellow.opacity(0.8), lineWidth: 1.6 * u).frame(width: 17 * u, height: 17 * u)
                                    VStack(alignment: .leading, spacing: 0) { Text(p.title).font(.system(size: 14 * u)).lineLimit(1); Text(p.text).font(.system(size: 11 * u)).foregroundStyle(.quiet).lineLimit(1) }
                                    Spacer(minLength: 0)
                                }
                                .frame(height: 42 * u)
                            } else {
                                VStack(alignment: .leading, spacing: 2 * u) {
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(p.title).font(.system(size: 14 * u, weight: .semibold)).lineLimit(1)
                                        Spacer(minLength: 4 * u)
                                        Text(Dates.ago(p.date)).font(.system(size: 12 * u)).monospacedDigit().foregroundStyle(.quiet)
                                    }
                                    Text(p.text.isEmpty ? "Nothing else in it" : p.text).font(.system(size: 12.5 * u)).opacity(0.7).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.leading, 10 * u).frame(height: 62 * u, alignment: .top)
                                .overlay(alignment: .leading) { Capsule().fill(Palette.yellow.opacity(0.75)).frame(width: 3 * u).padding(.vertical, 3 * u) }
                            }
                        }
                        .opens { f.open(p) }
                    }
                }
            }
        }
        .card()
    }
}

// MARK: - Toggl Track

final class TogglFeed: Feed {
    struct Project: Identifiable, Equatable { let id: String, color: Color; var seconds: Double }
    struct Running: Equatable { let what: String, project: String, color: Color, since: Date }
    @Published private(set) var running: Running?
    /// Today's finished time. The running timer comes on top.
    @Published private(set) var projects: [Project] = []
    @Published private(set) var week: [Double] = []
    /// Free accounts may ask 30 times an hour.
    override var every: Double { 240 }

    override func load() async throws {
        let token = try Accounts.shared.need(.toggl), c = Calendar.current, today = c.startOfDay(for: Date()), f = ISO8601DateFormatter()
        let q = ["meta": "true", "start_date": f.string(from: c.date(byAdding: .day, value: -6, to: today) ?? today), "end_date": f.string(from: Date().addingTimeInterval(86400))]
        read(try await Web.signedIn(.toggl) { try await Web.json("https://api.track.toggl.com/api/v9/me/time_entries", q, headers: ["Authorization": "Basic " + Data("\(token):api_token".utf8).base64EncodedString()]) })
    }
    func read(_ j: JSON, now: Date = Date()) {
        let c = Calendar.current, today = c.startOfDay(for: now)
        var days = [Double](repeating: 0, count: 7), sums: [String: Project] = [:]
        running = nil
        for e in j.list {
            guard let start = e["start"].date, let seconds = e["duration"].number else { continue }
            let name = e["project_name"].string.flatMap(\.nothing) ?? "No project", color = e["project_color"].string.flatMap { Color(hex: $0) } ?? hue(name)
            if seconds < 0 { running = Running(what: e["description"].string.flatMap(\.nothing) ?? name, project: name, color: color, since: start); continue }
            let back = c.dateComponents([.day], from: c.startOfDay(for: start), to: today).day ?? 99
            if (0..<7).contains(back) { days[6 - back] += seconds }
            if back == 0 { sums[name, default: Project(id: name, color: color, seconds: 0)].seconds += seconds }
        }
        week = days
        projects = sums.values.sorted { $0.seconds > $1.seconds }
    }
    override func fill() {
        running = Running(what: "Sketch the new harbour map", project: "Atlas", color: Palette.orange, since: Date().addingTimeInterval(-2537))
        projects = [Project(id: "Atlas", color: Palette.orange, seconds: 7900), Project(id: "Writing", color: Palette.blue, seconds: 4100), Project(id: "Letters", color: Palette.green, seconds: 1500)]
        week = [5.1, 6.4, 0, 1.2, 7.0, 6.2, 3.75].map { $0 * 3600 }
    }
}

private struct TogglTile: View {
    let feed: TogglFeed
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 0) {
                if let r = f.running {
                    HStack(spacing: 8 * u) {
                        Looping(loop: "blink", speed: 0.7) { Circle().fill(r.color) }.frame(width: 9 * u, height: 9 * u)
                        Text(r.what).font(.system(size: 15 * u, weight: .semibold)).lineLimit(1)
                    }
                    Text(r.since, style: .timer).font(.numeral(50 * u)).lineLimit(1).minimumScaleFactor(0.6).frame(height: 46 * u).padding(.top, 8 * u)
                } else {
                    Heading(text: "Today", help: "Open Toggl Track") { Apps.open(url: "https://track.toggl.com/timer") }
                    Text(Int(f.projects.map(\.seconds).reduce(0, +)).durationText).font(.numeral(50 * u)).lineLimit(1).minimumScaleFactor(0.6).frame(height: 46 * u).padding(.top, 8 * u)
                }
                let most = max(1, f.projects.first?.seconds ?? 1)
                VStack(spacing: 7 * u) {
                    ForEach(f.projects.prefix(3)) { p in
                        HStack(spacing: 9 * u) {
                            Text(p.id).font(.system(size: 12.5 * u)).lineLimit(1).frame(width: 74 * u, alignment: .leading)
                            Meter(part: p.seconds / most, color: p.color, height: 6)
                            Text(Int(p.seconds).durationText).font(.system(size: 12 * u)).monospacedDigit().foregroundStyle(.quiet).frame(width: 52 * u, alignment: .trailing)
                        }
                    }
                }
                .padding(.top, 8 * u)
                Bars(values: f.week, color: look.accent ?? Palette.pink).padding(.top, 11 * u).help("The last seven days")
            }
            .contentShape(Rectangle()).onTapGesture { if !f.sample { Apps.open(url: "https://track.toggl.com/timer") } }
        }
        .card()
    }
}

// MARK: - Anki

final class AnkiFeed: Feed {
    struct Deck: Identifiable, Equatable { let id: String, new: Int, learning: Int, due: Int; var left: Int { new + learning + due } }
    @Published private(set) var decks: [Deck] = []
    @Published private(set) var done = 0
    override var every: Double { 60 }

    private func ask(_ action: String, _ p: [String: Any] = [:]) async throws -> JSON {
        do {
            let r = try await Web.json("http://127.0.0.1:8765", method: "POST", send: ["action": action, "version": 6, "params": p] as [String: Any])
            if let e = r["error"].string { throw Problem(text: "Anki answered: \(e)") }
            return r["result"]
        } catch is URLError {
            throw Problem(text: "Anki has to be open, with its add-on AnkiConnect.", link: "https://ankiweb.net/shared/info/2055492159", button: "Get AnkiConnect")
        }
    }
    override func load() async throws {
        let names = try await ask("deckNames").list.compactMap(\.string).filter { !$0.contains("::") }
        let stats = try await ask("getDeckStats", ["decks": names])
        done = try await ask("getNumCardsReviewedToday").int ?? 0
        decks = Self.read(stats)
    }
    nonisolated static func read(_ j: JSON) -> [Deck] {
        j.fields.values.compactMap { d -> Deck? in
            guard let name = d["name"].string else { return nil }
            return Deck(id: name, new: d["new_count"].int ?? 0, learning: d["learn_count"].int ?? 0, due: d["review_count"].int ?? 0)
        }.filter { $0.left > 0 }.sorted { $0.left > $1.left }
    }
    override func fill() { decks = [Deck(id: "Portuguese", new: 12, learning: 4, due: 38), Deck(id: "Capitals", new: 5, learning: 0, due: 11), Deck(id: "Trees", new: 0, learning: 2, due: 6)]; done = 31 }
}

private struct AnkiTile: View {
    let feed: AnkiFeed
    @Environment(\.unit) private var u
    @Environment(\.hover) private var hover
    var body: some View {
        Fed(feed: feed) { f in
            let left = f.decks.map(\.left).reduce(0, +), fan = hover.moves ? 1.0 : 0.45
            VStack(spacing: 12 * u) {
                ZStack {
                    ForEach(Array(f.decks.prefix(3).enumerated().reversed()), id: \.element.id) { i, d in
                        card(d.id, "\(d.left)", hue(d.id)).rotationEffect(.degrees(Double(i) * 9 * fan), anchor: .bottomLeading).offset(x: CGFloat(i) * 12 * u * fan)
                    }
                    if f.decks.isEmpty { card("Done for today", "✓", Palette.green) }
                }
                .animation(.spring(duration: 0.45, bounce: 0.35), value: fan).frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    Text(left == 0 ? "No cards left" : "\(left) cards left").font(.system(size: 14 * u, weight: .semibold))
                    Spacer(minLength: 4 * u)
                    Text("\(f.done) done").font(.system(size: 13 * u)).foregroundStyle(.quiet)
                }
                .monospacedDigit().lineLimit(1)
            }
            .contentShape(Rectangle()).onTapGesture { if !f.sample { Apps.open("net.ankiweb.dtop") } }
        }
        .card(18)
    }
    private func card(_ name: String, _ number: String, _ c: Color) -> some View {
        GeometryReader { g in
            let h = min(g.size.height * 0.94, g.size.width * 0.92), w = h * 0.74
            VStack(alignment: .leading, spacing: 0) {
                Text(number).font(.numeral(h * 0.36)).lineLimit(1).minimumScaleFactor(0.5).frame(height: h * 0.34)
                Spacer(minLength: 0)
                Text(name).font(.system(size: max(8, h * 0.1), weight: .semibold)).lineLimit(name.contains(" ") ? 2 : 1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(Color(white: 0.12)).padding(h * 0.1).frame(width: w, height: h, alignment: .topLeading)
            .background { RoundedRectangle(cornerRadius: h * 0.09, style: .continuous).fill(.white).overlay(RoundedRectangle(cornerRadius: h * 0.09, style: .continuous).fill(LinearGradient(colors: [c.opacity(0.25), c.opacity(0.7)], startPoint: .top, endPoint: .bottom))).shadow(color: .black.opacity(0.3), radius: 5 * u, y: 3 * u) }
            .position(x: g.size.width * 0.42, y: g.size.height / 2)
        }
    }
}

// MARK: - A thought

final class QuoteFeed: Feed {
    struct Quote: Equatable { let text: String, by: String; var from = "", image: String? }
    @Published private(set) var quotes: [Quote] = []
    override var every: Double { 3 * 3600 }

    override func load() async throws {
        if key == "readwise" {
            let token = try Accounts.shared.need(.readwise)
            quotes = Self.readwise(try await Web.signedIn(.readwise) { try await Web.json("https://readwise.io/api/v2/review/", headers: ["Authorization": "Token " + token]) })
            if quotes.isEmpty { throw Problem(text: "Readwise has no highlights to show yet.") }
        } else { quotes = Self.zen(try await Web.json("https://zenquotes.io/api/today")) }
        if quotes.isEmpty { throw URLError(.cannotParseResponse) }
    }
    nonisolated static func readwise(_ j: JSON) -> [Quote] {
        j["highlights"].list.compactMap { h in h["text"].string.flatMap(\.nothing).map { Quote(text: FeedReader.plain($0), by: h["author"].string ?? "", from: h["title"].string ?? "", image: h["image_url"].string) } }
    }
    nonisolated static func zen(_ j: JSON) -> [Quote] {
        // When asked too often it answers with a note about itself.
        j.list.compactMap { q in q["q"].string.flatMap { t in q["a"].string == "zenquotes.io" ? nil : Quote(text: t.trimmingCharacters(in: .whitespaces), by: q["a"].string ?? "") } }
    }
    override func fill() {
        quotes = key == "readwise" ? [Quote(text: "A map is a promise that somebody came back.", by: "Ines Marlow", from: "The Harbour Almanac"), Quote(text: "Slow is a speed too.", by: "Teo Brandt", from: "Notes on Walking")]
            : [Quote(text: "Leave the lamp on. Somebody is always on the way.", by: "Ines Marlow")]
    }
}

private struct QuoteTile: View {
    let feed: QuoteFeed
    @State private var at = 0
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    var body: some View {
        Fed(feed: feed) { f in
            if let q = f.quotes.isEmpty ? nil : f.quotes[at % f.quotes.count] {
                VStack(alignment: .leading, spacing: 8 * u) {
                    Text(q.text).font(.system(size: 22 * u, weight: .medium, design: .serif)).lineSpacing(3 * u).minimumScaleFactor(0.45).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    Text(q.from.isEmpty ? q.by : q.by.isEmpty ? q.from : "\(q.by), \(q.from)").font(.system(size: 13 * u)).foregroundStyle(look.accent ?? Palette.yellow).lineLimit(1)
                }
                .id(at).transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10 * u)), removal: .opacity))
                .background(alignment: .topTrailing) { Image(systemName: "quote.opening").font(.system(size: 90 * u, weight: .black)).opacity(0.06).offset(x: 8 * u, y: -8 * u) }
                .contentShape(Rectangle()).onTapGesture { if f.quotes.count > 1 { withAnimation(.smooth(duration: 0.5)) { at += 1 } } }.help(f.quotes.count > 1 ? "Click for the next one" : "")
            }
        }
        .card(22)
    }
}

// MARK: - Water

struct WaterTile: View {
    let saved: String, goal: Double
    let save: (String) -> Void
    @Environment(\.unit) private var u
    @Environment(\.sample) private var sample

    /// "2026-12-16 5": yesterday's glasses don't count today.
    static func glasses(_ saved: String, today: String = Dates.day(Date())) -> Int { saved.hasPrefix(today + " ") ? min(99, max(0, Int(saved.dropFirst(today.count + 1)) ?? 0)) : 0 }

    var body: some View {
        let n = saved.isEmpty && (sample || Demo.isOn) ? 5 : Self.glasses(saved), done = Double(n) >= goal
        ZStack(alignment: .topLeading) {
            // Never quite to the top, so there's always room for the next drop to fall.
            WaterTank(level: min(1, Double(n) / goal) * 0.84 + 0.03, color: NSColor(done ? Palette.teal : Palette.blue).blended(withFraction: 0.25, of: .black) ?? .blue, leaks: !sample)
            VStack(alignment: .leading, spacing: 0) {
                Text(done ? "Enough for today" : "Water").font(.system(size: 14 * u, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Text("\(n)").font(.numeral(62 * u)).contentTransition(.numericText(value: Double(n))).frame(height: 50 * u)
                Text("of \(Int(goal)) glasses").font(.system(size: 13 * u)).opacity(0.85).padding(.top, 5 * u)
            }
            .padding(18 * u).shadow(color: .black.opacity(0.35), radius: 4 * u).allowsHitTesting(false)
        }
        .foregroundStyle(.white).contentShape(Rectangle()).onTapGesture { put(n + 1) }
        .contextMenu { Button("One glass less") { put(n - 1) }.disabled(n == 0); Button("Start again") { put(0) }.disabled(n == 0) }
        .help("Click to add a glass").accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { put(n + 1) }
        .glass()
    }
    private func put(_ n: Int) { withAnimation(.snappy) { save("\(Dates.day(Date())) \(max(0, n))") } }
}

// MARK: - Breathing

struct Breath: Identifiable {
    struct Step { let word: String, seconds: Double, size: CGFloat }
    let id: String, name: String, steps: [Step]
    static let ways = [
        Breath(id: "calm", name: "Calm: in 4, out 6", steps: [Step(word: "Breathe in", seconds: 4, size: 1), Step(word: "Breathe out", seconds: 6, size: 0.42)]),
        Breath(id: "box", name: "Box: in 4, hold 4, out 4, hold 4", steps: [Step(word: "Breathe in", seconds: 4, size: 1), Step(word: "Hold", seconds: 4, size: 1), Step(word: "Breathe out", seconds: 4, size: 0.42), Step(word: "Hold", seconds: 4, size: 0.42)]),
        Breath(id: "sleep", name: "For sleep: in 4, hold 7, out 8", steps: [Step(word: "Breathe in", seconds: 4, size: 1), Step(word: "Hold", seconds: 7, size: 1), Step(word: "Breathe out", seconds: 8, size: 0.42)]),
    ]
    static func way(_ id: String) -> Breath { ways.first { $0.id == id } ?? ways[0] }
}

private struct BreatheTile: View {
    let way: Breath
    @State private var step: Int?
    @State private var size: CGFloat = 0.6
    @State private var rounds = 0
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        let c = look.accent ?? Palette.teal
        GeometryReader { g in
            let d = min(g.size.width, g.size.height)
            ZStack {
                // Six petals that open with the breath. They only move while you breathe with them.
                ForEach(0..<6, id: \.self) { i in
                    Circle().fill(LinearGradient(colors: [c.opacity(0.42), Palette.violet.opacity(0.28)], startPoint: .top, endPoint: .bottom)).frame(width: d * 0.46)
                        .offset(y: -d * 0.2 * size).rotationEffect(.degrees(Double(i) * 60 + Double(size) * 50))
                }
                .scaleEffect(0.5 + size * 0.5)
                VStack(spacing: 2 * u) {
                    Text(step.map { way.steps[$0].word } ?? "Breathe").font(.system(size: 17 * u, weight: .semibold)).contentTransition(.opacity)
                    Text(step == nil ? "Click to start" : rounds == 0 ? "Click to stop" : "\(rounds) breaths").font(.system(size: 12 * u)).opacity(0.75)
                }
                .shadow(color: .black.opacity(0.5), radius: 5 * u)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle()).onTapGesture { step = step == nil ? 0 : nil; rounds = 0 }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .task(id: step == nil) {
            guard step != nil else { withAnimation(.easeInOut(duration: 1.2)) { size = 0.6 }; return }
            while !Task.isCancelled, let i = step {
                let s = way.steps[i % way.steps.count]
                withAnimation(.easeInOut(duration: s.seconds)) { size = s.size }
                do { try await Task.sleep(for: .seconds(s.seconds)) } catch { return }
                guard step != nil else { return }
                if i + 1 == way.steps.count { rounds += 1 }
                withAnimation(.easeInOut(duration: 0.4)) { step = (i + 1) % way.steps.count }
            }
        }
        .card(14)
    }
}

// MARK: - Sums

/// Keeps what you typed while the window is closed.
@MainActor
final class Sums: ObservableObject {
    static let shared = Sums()
    @Published var text = ""
    @Published private(set) var past: [(id: Int, sum: String, result: String)] = []

    /// "12,5 × 3" → 37.5. "20% of 80" isn't a sum here; "80 × 20 ÷ 100" is.
    nonisolated static func work(_ s: String) -> Double? {
        var t = s.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/").replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: ":", with: "/")
        // A comma between digits is a decimal one, unless it separates a function's values.
        if !t.contains(where: \.isLetter) { t = t.replacingOccurrences(of: ",", with: ".") }
        guard t.count < 200, t.contains(where: \.isNumber), let f = try? Formula.read(t), case .number(let n) = f.value({ _ in .none }), n.isFinite else { return nil }
        return n
    }
    nonisolated static func write(_ n: Double) -> String {
        abs(n) >= 1e15 || (n != 0 && abs(n) < 1e-6) ? String(format: "%.6g", n) : n.formatted(.number.precision(.fractionLength(0...8)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }
    func enter() {
        guard let r = Self.work(text) else { return }
        let w = Self.write(r)
        if w != text { past.insert(((past.first?.id ?? 0) + 1, text, w), at: 0) }
        if past.count > 20 { past.removeLast() }
        text = w
    }
    func press(_ k: String) {
        switch k {
        case "C": text = ""
        case "=": enter()
        case "⌫": text = String(text.dropLast())
        default: text += k
        }
    }
}

private struct CalculatorTile: View {
    @ObservedObject private var sums = Sums.shared
    @FocusState private var focused: Bool
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    private static let keys = [["C", "(", ")", "÷"], ["7", "8", "9", "×"], ["4", "5", "6", "−"], ["1", "2", "3", "+"], ["0", ".", "⌫", "="]]

    var body: some View {
        let result = Sums.work(sums.text)
        GeometryReader { g in
            let keys = g.size.height > 190 * u
            VStack(spacing: 10 * u) {
                VStack(alignment: .trailing, spacing: 2 * u) {
                    if keys, let p = sums.past.first { Text("\(p.sum) = \(p.result)").font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1) }
                    TextField("Sum", text: $sums.text, prompt: Text("0").foregroundStyle(.white.opacity(0.45))).textFieldStyle(.plain).multilineTextAlignment(.trailing)
                        .font(.numeral(34 * u)).focused($focused).onSubmit { sums.enter() }
                        .onExitCommand { if sums.text.isEmpty { Board.shared.close() } else { sums.text = "" } }
                    Text(result.map { "= " + Sums.write($0) } ?? " ").font(.system(size: 15 * u, weight: .medium)).monospacedDigit().foregroundStyle(look.accent ?? Palette.orange).lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: keys ? nil : .infinity, alignment: .trailing).contentShape(Rectangle()).onTapGesture { focused = true }
                if keys {
                    Grid(horizontalSpacing: 7 * u, verticalSpacing: 7 * u) {
                        ForEach(Self.keys, id: \.self) { row in
                            GridRow {
                                ForEach(row, id: \.self) { k in
                                    let sign = "÷×−+=".contains(k)
                                    Button { sums.press(k) } label: {
                                        Text(k).font(.system(size: 18 * u, weight: sign ? .semibold : .regular, design: .rounded)).frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .background(sign ? AnyShapeStyle((look.accent ?? Palette.orange).opacity(k == "=" ? 0.95 : 0.6)) : AnyShapeStyle(.white.opacity("C()⌫".contains(k) ? 0.16 : 0.09)), in: RoundedRectangle(cornerRadius: 11 * u, style: .continuous))
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(PressScale()).accessibilityLabel(["C": "Clear", "⌫": "Delete", "÷": "Divide", "×": "Times", "−": "Minus", "+": "Plus", "=": "Equals"][k] ?? k)
                                }
                            }
                        }
                    }
                }
            }
        }
        .card(16)
    }
}
