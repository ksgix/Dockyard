// Books, films, shows and podcasts.
import SwiftUI

extension Catalog {
    static let mediaWidgets: [WidgetSpec] = [
        .fed("books", "Bookshelf", "books.vertical.fill", .media, "The books you're reading, standing on a shelf", size: (5, 3), least: (3, 2), most: (10, 6), keywords: "reading open library goodreads kindle storygraph",
             options: [.choice("from", "From", [("list", "A list of my own"), ("library", "Open Library")]), .text("books", "Books", "Dune; The Hobbit", note: "Titles with semicolons between them. Add the author if it finds the wrong one.").only("from", "list"),
                       .text("who", "User name", "The name in your Open Library address").only("from", "library"),
                       .choice("shelf", "Shelf", [("currently-reading", "Currently reading"), ("want-to-read", "Want to read"), ("already-read", "Already read")]).only("from", "library")],
             BookFeed.self, key: { $0["from"] == "library" ? "library|\($0["who"])|\($0["shelf"])" : "list|" + $0["books"] }) { f, _ in BookTile(feed: f) },
        .fed("films", "Film diary", "film.fill", .media, "The last films you watched on Letterboxd, with your stars", size: (6, 3), least: (3, 2), most: (12, 6), keywords: "letterboxd movies cinema",
             options: [.text("who", "User name", "Your Letterboxd name")], FilmFeed.self, key: { $0["who"] }) { f, _ in FilmTile(feed: f) },
        .fed("watching", "Continue watching", "play.rectangle.on.rectangle.fill", .media, "What you're in the middle of on Plex or Jellyfin", size: (6, 3), least: (3, 2), most: (12, 6), keywords: "plex jellyfin emby films shows",
             options: [.choice("from", "From", [("plex", "Plex"), ("jellyfin", "Jellyfin")])], services: { [Service(rawValue: $0["from"]) ?? .plex] }, WatchingFeed.self, key: { $0["from"] }) { f, _ in WatchingTile(feed: f) },
        .fed("episodes", "Next episodes", "tv.fill", .media, "How long until your shows go on", size: (4, 4), least: (3, 2), most: (7, 10), scales: false, keywords: "tv series shows tvmaze netflix hbo",
             options: [.text("shows", "Shows", "The Simpsons; Severance", usual: "The Simpsons", note: "Names with semicolons between them. The dates come from TVmaze.")], EpisodeFeed.self, key: { $0["shows"] }) { f, _ in EpisodeTile(feed: f) },
        .fed("podcasts", "Podcasts", "mic.fill", .media, "The newest episodes of your shows", size: (4, 4), least: (3, 2), most: (7, 10), scales: false, keywords: "apple podcasts overcast pocket casts spotify episodes",
             options: [.text("shows", "Shows", "99% Invisible; Radiolab", usual: "99% Invisible", note: "Names with semicolons between them.")], PodcastFeed.self, key: { $0["shows"] }) { f, _ in PodcastTile(feed: f) },
    ]
}

/// "Dune; The Hobbit" → ["Dune", "The Hobbit"]. Titles have commas in them.
func titles(_ s: String) -> [String] { s.split(whereSeparator: { ";\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

// MARK: - Books

final class BookFeed: Feed {
    struct Book: Identifiable, Equatable { let id: String, title: String, author: String; var cover: String? }
    @Published private(set) var books: [Book] = []
    @Published private(set) var count = 0
    override var every: Double { 6 * 3600 }
    private static let site = "https://openlibrary.org"

    override func load() async throws {
        let p = key.components(separatedBy: "|")
        if p[0] == "library" {
            guard p.count > 2, !p[1].isEmpty else { throw Problem(text: "Put your Open Library name in this widget's options.") }
            let who = p[1].addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            do {
                let j = try await Web.json("\(Self.site)/people/\(who)/books/\(p[2]).json", ["limit": "24"])
                count = j["numFound"].int ?? 0
                books = Self.read(j)
            } catch let e as Web.Status where e.code == 404 || e.code == 403 { throw Problem(text: "Open Library has no public reading log called \(p[1]).") }
            return
        }
        let names = titles(String(key.dropFirst(5)))
        guard !names.isEmpty else { throw Problem(text: "Put the books you're reading in this widget's options.") }
        var found: [Book] = []
        for (i, n) in names.prefix(16).enumerated() {
            let b = try await Web.json(Self.site + "/search.json", ["q": n, "limit": "1", "fields": "title,author_name,cover_i,key"])["docs"][0]
            found.append(Book(id: b["key"].string.map { "\(i)\($0)" } ?? "\(i)", title: b["title"].string ?? n, author: b["author_name"][0].string ?? "", cover: Self.cover(b["cover_i"])))
        }
        books = found
        count = found.count
    }
    nonisolated static func cover(_ j: JSON) -> String? { j.int.flatMap { $0 > 0 ? "https://covers.openlibrary.org/b/id/\($0)-M.jpg" : nil } }
    nonisolated static func read(_ j: JSON) -> [Book] {
        j["reading_log_entries"].list.compactMap { e in
            let w = e["work"]
            guard let id = w["key"].string, let t = w["title"].string else { return nil }
            return Book(id: id, title: t, author: w["author_names"][0].string ?? "", cover: cover(w["cover_id"]))
        }
    }
    func open(_ b: Book) -> String { Self.site + (b.id.firstIndex(of: "/").map { String(b.id[$0...]) } ?? "") }
    override func fill() {
        books = [("The Lighthouse Year", "Ines Marlow"), ("Notes on Walking", "Teo Brandt"), ("Salt", "R. Okafor"), ("A Field Guide to Rain", "Mika Sato"), ("Night Trains", "Lena Voss"), ("The Small Orchard", "J. Duarte")].enumerated().map { Book(id: "\($0)", title: $1.0, author: $1.1) }
        count = 6
    }
}

private struct BookTile: View {
    let feed: BookFeed
    @State private var over: String?
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            if f.books.isEmpty { Nothing(text: "This shelf is empty.") } else {
                VStack(spacing: 0) {
                    GeometryReader { g in
                        let gap = 11 * u, few = CGFloat(min(f.books.count, 4)), h = min(g.size.height - 6 * u, (g.size.width - gap * (few - 1)) / few / 0.66), w = h * 0.66, n = max(1, min(f.books.count, Int((g.size.width + gap + 1) / (w + gap))))
                        HStack(alignment: .bottom, spacing: gap) {
                            ForEach(Array(f.books.prefix(n).enumerated()), id: \.element.id) { i, b in
                                DrawnIn(delay: 0.1 + 0.07 * Double(i), time: 0.6) { t in
                                    Poster(title: b.title, url: b.cover).frame(width: w, height: h * (0.93 + 0.07 * Double((i * 5 + 2) % 3) / 2))
                                        .rotationEffect(.degrees(i == n - 1 && n > 2 && over != b.id ? -5 : 0), anchor: .bottomLeading)
                                        .offset(y: (over == b.id ? -7 * u : 0) + (1 - t) * 30 * u).opacity(t)
                                }
                                .onHover { over = $0 ? b.id : nil }.onTapGesture { if !f.sample { Apps.open(url: f.open(b)) } }
                            }
                        }
                        .animation(.spring(duration: 0.35, bounce: 0.3), value: over).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                    // The board they stand on.
                    RoundedRectangle(cornerRadius: 2 * u).fill(LinearGradient(colors: [Color(red: 0.72, green: 0.5, blue: 0.32), Color(red: 0.46, green: 0.29, blue: 0.17)], startPoint: .top, endPoint: .bottom)).frame(height: 9 * u)
                        .shadow(color: .black.opacity(0.45), radius: 5 * u, y: 5 * u).padding(.horizontal, -6 * u)
                    let b = f.books.first { $0.id == over } ?? f.books[0]
                    HStack(alignment: .firstTextBaseline, spacing: 7 * u) {
                        Text(b.title).font(.system(size: 14 * u, weight: .semibold)).lineLimit(1)
                        Text(b.author).font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 12 * u)
                }
            }
        }
        .card(18)
    }
}

// MARK: - Letterboxd

final class FilmFeed: Feed {
    struct Film: Identifiable, Equatable { let id: String, title: String, year: String, stars: Double?, liked: Bool, again: Bool, date: Date?; var poster: String?, link = "" }
    @Published private(set) var films: [Film] = []
    override var every: Double { 1800 }
    override func load() async throws {
        let who = key.replacingOccurrences(of: "https://letterboxd.com/", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/@ "))
        guard !who.isEmpty else { throw Problem(text: "Put your Letterboxd name in this widget's options.") }
        guard who.range(of: #"^\w+$"#, options: .regularExpression) != nil else { throw Problem(text: "That isn't a Letterboxd name. It has only letters, digits and _.") }
        do { films = Self.read(try await Web.data("https://letterboxd.com/\(who)/rss/")) } catch let e as Web.Status where e.code == 404 { throw Problem(text: "Letterboxd has no one called \(who).") }
    }
    nonisolated static func read(_ d: Data) -> [Film] {
        Tags.read(d, ["item"]).items.compactMap { _, f in
            // Lists are in the same feed. Only films have a title of their own.
            guard let title = f["letterboxd:filmTitle"], let id = f["guid"] else { return nil }
            let about = f["description"] ?? "", src = about.range(of: #"(?<=src=")[^"]+"#, options: .regularExpression).map { String(about[$0]) }
            return Film(id: id, title: title, year: f["letterboxd:filmYear"] ?? "", stars: f["letterboxd:memberRating"].flatMap(Double.init), liked: f["letterboxd:memberLike"] == "Yes", again: f["letterboxd:rewatch"] == "Yes",
                        date: f["letterboxd:watchedDate"].flatMap(Dates.read), poster: src, link: f["link"] ?? "")
        }
    }
    override func fill() {
        films = [("The Lighthouse Year", 4.5, true), ("Slow Rally", 3, false), ("Paper Kingdoms", 4, false), ("Night Trains", 5, true), ("Orchard", 3.5, false), ("The Last Ferry", 2.5, false), ("Salt", 4, true)]
            .enumerated().map { Film(id: "\($0)", title: $1.0, year: "\(2026 - $0)", stars: $1.1, liked: $1.2, again: $0 == 3, date: Date().addingTimeInterval(-86400 * Double($0 * 3 + 1))) }
    }
}

/// Posters next to each other, with a line of something under each.
private struct PosterRow<Item: Identifiable, Under: View>: View {
    let items: [Item]
    let title: (Item) -> String, picture: (Item) -> String?, open: (Item) -> Void
    @ViewBuilder let under: (Item) -> Under
    @State private var over: Item.ID?
    @Environment(\.unit) private var u
    var body: some View {
        GeometryReader { g in
            let gap = 11 * u, full = (g.size.height - 24 * u) * 0.667, n = max(1, min(items.count, Int(((g.size.width + gap) / (full + gap)).rounded()))), w = min(full, (g.size.width - gap * CGFloat(n - 1)) / CGFloat(n)), h = w / 0.667
            HStack(alignment: .top, spacing: gap) {
                ForEach(Array(items.prefix(n).enumerated()), id: \.element.id) { i, x in
                    DrawnIn(delay: 0.08 + 0.06 * Double(i), time: 0.5) { t in
                        VStack(spacing: 7 * u) {
                            Poster(title: title(x), url: picture(x)).frame(width: w, height: h).scaleEffect(over == x.id ? 1.04 : 1)
                            under(x).frame(width: w, height: 17 * u)
                        }
                        .opacity(t).offset(y: (1 - t) * 14 * u)
                    }
                    .onHover { over = $0 ? x.id : nil }.onTapGesture { open(x) }
                }
            }
            .animation(.spring(duration: 0.3), value: over).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct FilmTile: View {
    let feed: FilmFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 11 * u) {
                Heading(text: "Film diary", side: f.films.first?.date.map { $0.formatted(.relative(presentation: .named)) } ?? "", help: "Open Letterboxd") { Apps.open(url: "https://letterboxd.com/" + f.key) }
                if f.films.isEmpty { Nothing(text: "No films in this diary yet.") } else {
                    PosterRow(items: f.films, title: \.title, picture: \.poster, open: { if !f.sample { Apps.open(url: $0.link) } }) { x in
                        HStack(spacing: 2 * u) {
                            if let s = x.stars {
                                ForEach(0..<Int(s), id: \.self) { _ in Image(systemName: "star.fill") }
                                if s != s.rounded(.down) { Image(systemName: "star.leadinghalf.filled") }
                            }
                            if x.liked { Image(systemName: "heart.fill").foregroundStyle(Palette.orange) }
                        }
                        .font(.system(size: 9.5 * u)).foregroundStyle(Palette.green).minimumScaleFactor(0.6).accessibilityElement(children: .ignore).accessibilityLabel(x.stars.map { "\($0.formatted()) stars" } ?? "Not rated")
                    }
                }
            }
        }
        .card(18)
    }
}

// MARK: - Plex and Jellyfin

final class WatchingFeed: Feed {
    struct Show: Identifiable, Equatable { let id: String, title: String, episode: String, part: Double, left: Int; var poster: String?, link = "" }
    @Published private(set) var shows: [Show] = []
    override var every: Double { 120 }
    private var user: String?
    override func forget() { super.forget(); user = nil }

    override func load() async throws {
        let s: Service = key == "jellyfin" ? .jellyfin : .plex, base = Web.site(try Accounts.shared.need(s, "url"), plain: true), token = try Accounts.shared.need(s)
        Pictures.home.insert(base + "/")
        do {
            try await Web.signedIn(s) {
                if s == .plex {
                    shows = Self.plex(try await Web.json(base + "/library/onDeck", headers: ["Accept": "application/json", "X-Plex-Token": token]), base, token)
                    return
                }
                let h = ["Authorization": "MediaBrowser Token=\"\(token)\""]
                if user == nil {
                    let name = try Accounts.shared.need(.jellyfin, "user")
                    user = try await Web.json(base + "/Users", headers: h).list.first { $0["Name"].string?.lowercased() == name.lowercased() }?["Id"].string
                    if user == nil { throw Problem(text: "Jellyfin has no user called \(name).", account: .jellyfin) }
                }
                let id = user ?? "", q = ["limit": "12", "mediaTypes": "Video"]
                let j: JSON
                // Before version 10.9 it had another address.
                do { j = try await Web.json(base + "/UserItems/Resume", q.merging(["userId": id]) { a, _ in a }, headers: h) } catch let e as Web.Status where e.code == 404 || e.code == 400 { j = try await Web.json(base + "/Users/\(id)/Items/Resume", q, headers: h) }
                shows = Self.jellyfin(j, base)
            }
        } catch is URLError where !loaded { throw Problem(text: "\(s.title) doesn't answer at \(base).", account: s) }
    }
    nonisolated static func plex(_ j: JSON, _ base: String, _ token: String) -> [Show] {
        j["MediaContainer"]["Metadata"].list.compactMap { m in
            guard let id = m["ratingKey"].string, let t = m["title"].string else { return nil }
            let long = m["duration"].number ?? 0, at = m["viewOffset"].number ?? 0, series = m["grandparentTitle"].string
            return Show(id: id, title: series ?? t, episode: number(m["parentIndex"].int, m["index"].int, series == nil ? nil : t), part: long > 0 ? at / long : 0, left: Int((long - at) / 60000),
                        poster: (m["grandparentThumb"].string ?? m["thumb"].string).map { base + $0 + "?X-Plex-Token=" + token }, link: base + "/web")
        }
    }
    nonisolated static func jellyfin(_ j: JSON, _ base: String) -> [Show] {
        j["Items"].list.compactMap { m in
            guard let id = m["Id"].string, let t = m["Name"].string else { return nil }
            let part = (m["UserData"]["PlayedPercentage"].number ?? 0) / 100, long = (m["RunTimeTicks"].number ?? 0) / 600_000_000, series = m["SeriesName"].string
            return Show(id: id, title: series ?? t, episode: number(m["ParentIndexNumber"].int, m["IndexNumber"].int, series == nil ? nil : t), part: part, left: Int(long * (1 - part)),
                        poster: "\(base)/Items/\(m["SeriesId"].string ?? id)/Images/Primary?fillHeight=500&quality=85", link: "\(base)/web/#/details?id=\(id)")
        }
    }
    /// "S2 E4, The long night"
    nonisolated private static func number(_ s: Int?, _ e: Int?, _ title: String?) -> String {
        guard let title else { return "" }
        if let s, let e { return "S\(s) E\(e), \(title)" }
        return title
    }
    override func fill() {
        shows = [("The Last Ferry", "S2 E4, Low water", 0.62, 21), ("Night Trains", "", 0.31, 78), ("Harbour Lights", "S1 E7, The visitor", 0, 48), ("Paper Kingdoms", "", 0.85, 17), ("Small Orchard", "S3 E1, Frost", 0.1, 39), ("Salt", "", 0.5, 55)]
            .enumerated().map { Show(id: "\($0)", title: $1.0, episode: $1.1, part: $1.2, left: $1.3) }
    }
}

private struct WatchingTile: View {
    let feed: WatchingFeed
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 11 * u) {
                Heading(text: "Continue watching", side: f.shows.first.map { $0.episode.isEmpty ? "\($0.left) min left" : $0.episode } ?? "")
                if f.shows.isEmpty { Nothing(text: "Nothing started. Everything's watched to the end.") } else {
                    PosterRow(items: f.shows, title: \.title, picture: \.poster, open: { if !f.sample { Apps.open(url: $0.link) } }) { s in
                        Meter(part: s.part, color: look.accent ?? Palette.yellow, height: 5).accessibilityLabel("\(Int(s.part * 100)) percent watched")
                    }
                }
            }
        }
        .card(18)
    }
}

// MARK: - Shows and podcasts

final class EpisodeFeed: Feed {
    struct Show: Identifiable, Equatable { let id: String, name: String, next: Date?, episode: String, ended: Bool; var poster: String?, link = "" }
    @Published private(set) var shows: [Show] = []
    override var every: Double { 3 * 3600 }
    override func load() async throws {
        let names = titles(key)
        guard !names.isEmpty else { throw Problem(text: "Put the names of shows in this widget's options.") }
        var found: [Show] = []
        for n in names.prefix(14) {
            do { if let s = Self.read(try await Web.json("https://api.tvmaze.com/singlesearch/shows?embed%5B%5D=nextepisode&embed%5B%5D=previousepisode", ["q": n])) { found.append(s) } } catch let e as Web.Status where e.code == 404 { continue }
        }
        guard !found.isEmpty else { throw Problem(text: "TVmaze knows none of these shows.") }
        shows = Self.sorted(found)
    }
    nonisolated static func sorted(_ s: [Show]) -> [Show] { s.sorted { ($0.next ?? .distantFuture, $0.ended ? 1 : 0) < ($1.next ?? .distantFuture, $1.ended ? 1 : 0) } }
    nonisolated static func read(_ j: JSON) -> Show? {
        guard let id = j["id"].string, let name = j["name"].string else { return nil }
        let next = j["_embedded"]["nextepisode"], e = next.exists ? next : j["_embedded"]["previousepisode"]
        let number = [e["season"].int.map { "S\($0)" }, e["number"].int.map { "E\($0)" }].compactMap { $0 }.joined(separator: " "), t = e["name"].string ?? ""
        return Show(id: id, name: name, next: next["airstamp"].date ?? next["airdate"].date, episode: [number, t].filter { !$0.isEmpty }.joined(separator: ", "), ended: j["status"].string == "Ended", poster: j["image"]["medium"].string, link: j["url"].string ?? "")
    }
    override func fill() {
        let now = Date()
        shows = [Show(id: "0", name: "Harbour Lights", next: now.addingTimeInterval(7 * 3600), episode: "S1 E8, The storm", ended: false), Show(id: "1", name: "The Last Ferry", next: now.addingTimeInterval(4.2 * 86400), episode: "S2 E5, Islands", ended: false),
                 Show(id: "2", name: "Small Orchard", next: now.addingTimeInterval(23 * 86400), episode: "S4 E1", ended: false), Show(id: "3", name: "Slow Rally", next: nil, episode: "S3 E10, Finish", ended: false), Show(id: "4", name: "Salt", next: nil, episode: "S1 E6, Home", ended: true)]
    }
}

private struct EpisodeTile: View {
    let feed: EpisodeFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: "Next episodes")
                Rows(items: f.shows, height: 60, gap: 7) { s in
                    HStack(spacing: 12 * u) {
                        Poster(title: s.name, url: s.poster).frame(width: 41 * u, height: 58 * u)
                        VStack(alignment: .leading, spacing: 2 * u) {
                            Text(s.name).font(.system(size: 15 * u, weight: .semibold)).lineLimit(1)
                            Text(s.next == nil ? (s.ended ? "It's over" : "No date yet") : s.episode).font(.system(size: 12.5 * u)).foregroundStyle(.quiet).lineLimit(2)
                        }
                        Spacer(minLength: 4 * u)
                        if let d = s.next { Until(date: d) }
                    }
                    .frame(height: 60 * u).opens(s.link)
                }
            }
        }
        .card()
    }

    private struct Until: View {
        let date: Date
        @Environment(\.unit) private var u
        var body: some View {
            let s = date.timeIntervalSinceNow, c = Calendar.current, days = c.dateComponents([.day], from: c.startOfDay(for: Date()), to: c.startOfDay(for: date)).day ?? 0
            let (n, word): (String, String) = days <= 0 ? (s < 0 ? "Now" : date.formatted(date: .omitted, time: .shortened), s < 0 ? "it's out" : "today") : ("\(days)", days == 1 ? "day" : "days")
            VStack(alignment: .trailing, spacing: -1 * u) {
                Text(n).font(.numeral((days > 0 ? 32 : 20) * u)).lineLimit(1).foregroundStyle(days <= 1 ? Palette.yellow : .white)
                Text(word).font(.system(size: 11 * u)).foregroundStyle(.quiet)
            }
            .fixedSize()
        }
    }
}

final class PodcastFeed: Feed {
    struct Episode: Identifiable, Equatable { let id: String, show: String, title: String, date: Date, minutes: Int; var picture: String?, link = "" }
    @Published private(set) var episodes: [Episode] = []
    override var every: Double { 1800 }
    private var known: [String: String] = [:]
    override func load() async throws {
        let names = titles(key)
        guard !names.isEmpty else { throw Problem(text: "Put the names of podcasts in this widget's options.") }
        var found: [Episode] = []
        for n in names.prefix(8) {
            if known[n] == nil { known[n] = try await Web.json("https://itunes.apple.com/search", ["term": n, "entity": "podcast", "limit": "1"])["results"][0]["collectionId"].string }
            guard let id = known[n] else { continue }
            found += Self.read(try await Web.json("https://itunes.apple.com/lookup", ["id": id, "entity": "podcastEpisode", "limit": names.count == 1 ? "8" : "3"]))
        }
        guard !found.isEmpty else { throw Problem(text: "Apple Podcasts knows none of these shows.") }
        episodes = found.sorted { $0.date > $1.date }
    }
    nonisolated static func read(_ j: JSON) -> [Episode] {
        j["results"].list.compactMap { e in
            guard e["kind"].string == "podcast-episode", let id = e["trackId"].string, let t = e["trackName"].string, let d = e["releaseDate"].date else { return nil }
            return Episode(id: id, show: e["collectionName"].string ?? "", title: t, date: d, minutes: Int((e["trackTimeMillis"].number ?? 0) / 60000), picture: e["artworkUrl160"].string ?? e["artworkUrl600"].string, link: e["trackViewUrl"].string ?? "")
        }
    }
    override func fill() {
        episodes = [("Field Notes", "Why bridges hum", 3, 34), ("Night Desk", "The baker who never sleeps", 20, 51), ("Small Histories", "A short story of buttons", 46, 28), ("Field Notes", "The sound of snow", 170, 31), ("Night Desk", "Last train, first light", 190, 47)]
            .enumerated().map { Episode(id: "\($0)", show: $1.0, title: $1.1, date: Date().addingTimeInterval(-3600 * Double($1.2)), minutes: $1.3) }
    }
}

private struct PodcastTile: View {
    let feed: PodcastFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: "New episodes")
                Rows(items: f.episodes, height: 56, gap: 7) { e in
                    HStack(spacing: 12 * u) {
                        Face(name: e.show, url: e.picture, size: 50, square: true)
                        VStack(alignment: .leading, spacing: 1 * u) {
                            Text(e.title).font(.system(size: 14 * u, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Text(e.minutes > 0 ? "\(e.show), \(e.minutes) min" : e.show).font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1)
                        }
                        Spacer(minLength: 4 * u)
                        Text(Dates.ago(e.date)).font(.system(size: 12.5 * u)).monospacedDigit().foregroundStyle(.quiet)
                    }
                    .frame(height: 56 * u).opens(e.link)
                }
            }
        }
        .card()
    }
}
