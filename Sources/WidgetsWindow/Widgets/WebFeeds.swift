// What the internet widgets fetch. None of these needs an account; each says where it's from.
import AppKit
import SwiftUI

// MARK: - Money

/// CoinGecko. The key is the coins, a bar, and the currency.
final class CoinFeed: Feed {
    struct Coin: Identifiable, Equatable { let id: String, symbol: String, name: String, image: String?, price: Double, change: Double, past: [Double] }
    @Published private(set) var coins: [Coin] = []
    override var every: Double { 180 }

    /// People know coins by their short names, CoinGecko by its own ids.
    static let known = ["btc": "bitcoin", "eth": "ethereum", "sol": "solana", "xrp": "ripple", "bnb": "binancecoin", "ada": "cardano", "doge": "dogecoin", "dot": "polkadot", "ltc": "litecoin", "trx": "tron", "link": "chainlink",
                        "avax": "avalanche-2", "ton": "the-open-network", "xlm": "stellar", "xmr": "monero", "shib": "shiba-inu", "bch": "bitcoin-cash", "atom": "cosmos", "uni": "uniswap", "near": "near", "usdt": "tether", "usdc": "usd-coin", "avalanche": "avalanche-2", "bnb coin": "binancecoin", "toncoin": "the-open-network"]
    static func id(_ s: String) -> String { let l = s.lowercased(); return known[l] ?? l.replacingOccurrences(of: " ", with: "-") }

    override func load() async throws {
        let p = key.components(separatedBy: "|"), ids = p[0].components(separatedBy: ",").map(Self.id)
        let r = try await Web.json("https://api.coingecko.com/api/v3/coins/markets", ["vs_currency": p.count > 1 ? p[1] : "usd", "ids": ids.joined(separator: ","), "sparkline": "true", "price_change_percentage": "24h"])
        let found = r.list.compactMap { c -> Coin? in
            guard let id = c["id"].string, let price = c["current_price"].number else { return nil }
            return Coin(id: id, symbol: (c["symbol"].string ?? "").uppercased(), name: c["name"].string ?? id, image: c["image"].string, price: price, change: c["price_change_percentage_24h"].number ?? 0,
                        past: c["sparkline_in_7d"]["price"].list.compactMap(\.number).suffix(24).map { $0 })
        }
        if found.isEmpty { throw Problem(text: "CoinGecko doesn't know these coins. Try their full names, like bitcoin.") }
        coins = ids.compactMap { i in found.first { $0.id == i } }
    }
    override func fill() {
        coins = [("bitcoin", "BTC", "Bitcoin", 96420.0, 2.31, 3.0), ("ethereum", "ETH", "Ethereum", 3518, -1.12, 5), ("solana", "SOL", "Solana", 187.4, 4.75, 2), ("ripple", "XRP", "XRP", 2.31, 0.84, 4)].map { c in
            Coin(id: c.0, symbol: c.1, name: c.2, image: nil, price: c.3, change: c.4, past: wave(24, 100, 0.8, c.5, rise: c.4))
        }
    }
}

/// The European Central Bank's rates, from Frankfurter. The key is "EUR|USD".
final class RateFeed: Feed {
    @Published private(set) var rate = 0.0
    @Published private(set) var past: [Double] = []
    override var every: Double { 3600 }
    var from: String { key.components(separatedBy: "|")[0] }
    var to: String { key.components(separatedBy: "|").last ?? "USD" }
    override func load() async throws {
        if from == to { rate = 1; past = [1, 1]; return }
        do {
            let r = try await Web.json("https://api.frankfurter.dev/v1/\(Dates.day(Date().addingTimeInterval(-45 * 86400)))..", ["base": from, "symbols": to])
            past = r["rates"].fields.sorted { $0.key < $1.key }.compactMap { $0.value[to].number }
        } catch let e as Web.Status where e.code == 404 || e.code == 422 || e.code == 400 { throw Problem(text: "The European Central Bank has no rate for this currency.") }
        guard let last = past.last else { throw Problem(text: "There's no rate for these currencies.") }
        rate = last
    }
    override func fill() { past = wave(32, 1.085, 0.011, 5); rate = past.last ?? 1.09 }
    static let all = ["EUR", "USD", "GBP", "CHF", "JPY", "CAD", "AUD", "NZD", "SEK", "NOK", "DKK", "PLN", "CZK", "HUF", "RON", "TRY", "ILS", "INR", "CNY", "HKD", "SGD", "KRW", "THB", "IDR", "MYR", "PHP", "BRL", "MXN", "ZAR", "ISK"]
}

/// Twelve Data, with your key. One credit for each share, of the 800 a day that are free.
final class SharesFeed: Feed {
    struct Share: Identifiable, Equatable { let id: String, price: Double, change: Double, past: [Double], currency: String }
    @Published private(set) var shares: [Share] = []
    override var every: Double { 1200 }
    override func load() async throws {
        let token = try Accounts.shared.need(.twelvedata), names = key.components(separatedBy: ",").map { $0.uppercased() }
        let r = try await Web.signedIn(.twelvedata) { try await Web.json("https://api.twelvedata.com/time_series", ["symbol": names.joined(separator: ","), "interval": "1day", "outputsize": "30"], headers: ["Authorization": "apikey \(token)"]) }
        shares = try Self.read(r, names)
    }
    static func read(_ r: JSON, _ names: [String]) throws -> [Share] {
        if r["code"].int == 401 { throw Problem.refused(.twelvedata) }
        if r["code"].int == 429 { throw Web.Status(code: 429) }
        let found = names.compactMap { n -> Share? in
            // One share comes by itself, several by name.
            let j = r["values"].exists ? r : r[n], v = j["values"].list.compactMap { $0["close"].number }
            guard let last = v.first else { return nil }
            let before = v.count > 1 ? v[1] : last
            return Share(id: n, price: last, change: before == 0 ? 0 : (last / before - 1) * 100, past: v.reversed(), currency: j["meta"]["currency"].string ?? "USD")
        }
        if found.isEmpty { throw Problem(text: "Twelve Data doesn't know these shares. Use their symbols, like AAPL.") }
        return found
    }
    override func fill() {
        shares = [("AAPL", 268.4, 1.2, 3.0), ("NVDA", 191.7, -2.4, 2), ("VWCE", 142.1, 0.4, 5), ("SAP", 251.9, 0.9, 4)].map { c in
            Share(id: c.0, price: c.1, change: c.2, past: wave(30, 100, 1.6, c.3, rise: c.2 * 3), currency: "USD")
        }
    }
}

// MARK: - News

struct Story: Identifiable, Equatable {
    let id: String, title: String
    var link = "", source = ""
    var date: Date?
    var points: Int?, comments: Int?
    var talk: String?
    var emoji: String?, picture: String?
    /// The first paragraph, in short.
    var about = ""
}

final class HackerNewsFeed: Feed {
    @Published private(set) var stories: [Story] = []
    override var every: Double { 300 }
    override func load() async throws {
        let r = try await Web.json("https://hn.algolia.com/api/v1/search", ["tags": key.isEmpty ? "front_page" : key, "hitsPerPage": "30"])
        stories = r["hits"].list.compactMap { h in
            guard let id = h["objectID"].string, let t = h["title"].string else { return nil }
            let talk = "https://news.ycombinator.com/item?id=\(id)", url = h["url"].string ?? talk
            return Story(id: id, title: t, link: url, source: URL(string: url)?.host()?.replacingOccurrences(of: "www.", with: "") ?? "", date: h["created_at"].date, points: h["points"].int, comments: h["num_comments"].int, talk: talk)
        }
        .sorted { ($0.points ?? 0) > ($1.points ?? 0) }
    }
    override func fill() {
        stories = [("A tiny language that compiles to music", 612, 184), ("Why old maps put east at the top", 441, 97), ("Show HN: I built a clock out of 24 clocks", 388, 130), ("The quiet engineering of elevators", 276, 88), ("Postgres is enough", 240, 211),
                   ("How birds cross oceans without sleep", 198, 45), ("A field guide to sidewalk stamps", 151, 22), ("Reading 100 books on a 20-year-old e-reader", 120, 61)]
            .enumerated().map { Story(id: "\($0)", title: $1.0, source: "example.com", date: Date().addingTimeInterval(-3600 * Double($0 + 2)), points: $1.1, comments: $1.2) }
    }
}

/// Any RSS or Atom feed, or Kagi News.
final class NewsFeed: Feed {
    @Published private(set) var stories: [Story] = []
    @Published private(set) var title = ""
    /// The topics by their names.
    @Published private(set) var about = ""
    fileprivate var files: [String] = []
    /// Kagi News comes out once a day.
    override var every: Double { topics == nil ? 600 : 3600 }
    static let known: [(value: String, title: String)] = [
        ("https://feeds.bbci.co.uk/news/world/rss.xml", "BBC News"), ("https://www.theguardian.com/international/rss", "The Guardian"), ("https://rss.nytimes.com/services/xml/rss/nyt/HomePage.xml", "The New York Times"), ("https://rss.dw.com/rdf/rss-en-all", "Deutsche Welle"),
        ("https://www.theverge.com/rss/index.xml", "The Verge"), ("https://feeds.arstechnica.com/arstechnica/index", "Ars Technica"), ("https://feeds.macrumors.com/MacRumors-All", "MacRumors"), ("kagi", "Kagi News"), ("own", "Another address")]

    static func key(_ o: Options) -> String {
        switch o["from"] {
        case "own": o["url"]
        case "kagi": "kagi|" + (o["topic"] == "more" ? o.list("topics").prefix(4).joined(separator: ",") : o["topic"])
        default: o["from"]
        }
    }

    override func load() async throws {
        if let topics { try await kagi(topics); return }
        guard !key.isEmpty else { throw Problem(text: "Put the address of an RSS feed in this widget's options.") }
        let d = try await Web.data(key.contains("://") ? key : "https://" + key)
        let p = FeedReader.read(d)
        guard !p.stories.isEmpty else { throw Problem(text: "There's no RSS feed at this address.") }
        title = p.title
        stories = p.stories
    }
    override func fill() {
        if topics != nil {
            title = "Kagi News"
            about = (topics ?? []).joined(separator: ", ")
            stories = [("🚂", "Night trains return to the Alps after thirty years", "Rail", 41), ("🐋", "Scientists count the whales from space", "Wildlife", 28), ("🌾", "Bakers find the grain their grandparents used", "Food", 17), ("🌬️", "The village that runs on its own wind", "Energy", 33), ("🏛️", "A museum opens its drawers to the public", "Culture", 22),
                       ("🎾", "Rain forces tennis final into a third day", "Sport", 36), ("🔭", "A new telescope sends its first pictures home", "Space", 52), ("🚲", "The city that gave its ring road to bicycles", "Cities", 19), ("🧊", "Old ice tells of a warmer spring", "Climate", 24), ("🎻", "A lost quartet is heard again", "Music", 12)]
                .enumerated().map { Story(id: "\($0)", title: $1.1, source: $1.2, points: $1.3, emoji: $1.0) }
            return
        }
        title = "The Morning Post"
        stories = ["Night trains return to the Alps after thirty years", "A museum opens its drawers to the public", "Rain forces tennis final into a third day", "The village that runs on its own wind", "Scientists count the whales from space", "Bakers find the grain their grandparents used", "City turns a car park into a meadow"]
            .enumerated().map { Story(id: "\($0)", title: $1, source: "", date: Date().addingTimeInterval(-2400 * Double($0 + 1))) }
    }
}

// Kagi News: a digest of what many papers write, once a day. Free to use with its name on it, not for business (CC BY-NC).
extension NewsFeed {
    /// The topics asked for, when it's Kagi News.
    var topics: [String]? { key.hasPrefix("kagi|") ? key.dropFirst(5).components(separatedBy: ",").filter { !$0.isEmpty } : nil }
    /// Where its title leads.
    var page: String? { topics == nil ? nil : "https://news.kagi.com/" + (files.first ?? "") }

    static let kagiTopics: [(value: String, title: String)] = ["World", "USA", "Europe", "Asia", "Africa", "Business", "Economy", "Technology", "AI", "Science", "Space", "Medicine", "Climate Change", "Cybersecurity", "Apple", "Gaming", "Entertainment", "Movies", "Music", "Sports", "Soccer", "Formula 1"]
        .map { ($0, $0) } + [("more", "Others…")]

    fileprivate func kagi(_ wanted: [String]) async throws {
        guard !wanted.isEmpty else { throw Problem(text: "Write the topics you want in this widget's options, such as Portugal or Linux.") }
        var found: [String] = [], called: [String] = []
        if wanted.allSatisfy({ w in Self.kagiTopics.contains { $0.value == w } }) { found = wanted.map(Self.file); called = wanted } else {
            // Someone may still be typing. Then this one is let go before it asks for anything.
            try await Task.sleep(for: .seconds(0.8))
            let all = try await Web.json("https://news.kagi.com/kite.json")["categories"].list.compactMap { c in c["name"].string.flatMap { n in c["file"].string.map { (name: n, file: $0.replacingOccurrences(of: ".json", with: "")) } } }
            for w in wanted {
                guard let f = Self.topic(w, all) else { throw Problem(text: "Kagi News has no topic called \(w).", link: "https://news.kagi.com", button: "See its topics") }
                // "USA | Texas" is Texas here.
                if !found.contains(f.file) { found.append(f.file); called.append((f.name.components(separatedBy: "|").last ?? "").trimmingCharacters(in: .whitespaces)) }
            }
        }
        let files = found
        // Which issue it is, for the addresses of its stories. The news can do without it.
        async let issue = try? Web.json("https://news.kagi.com/api/batches/latest")
        let parts = try await withThrowingTaskGroup(of: (Int, JSON).self) { g in
            for (i, f) in files.enumerated() { g.addTask { (i, try await Web.json("https://news.kagi.com/\(Self.path(f)).json")) } }
            return try await g.reduce(into: [Int: JSON]()) { $0[$1.0] = $1.1 }
        }
        let latest = await issue ?? JSON(nil), lists = files.indices.map { Self.stories(parts[$0] ?? JSON(nil), files[$0], issue: latest) }
        // One of each in turn. A story can be in two topics.
        var mixed: [Story] = [], seen: Set<String> = []
        for n in 0..<(lists.map(\.count).max() ?? 0) { for l in lists where l.indices.contains(n) && seen.insert(l[n].title).inserted { mixed.append(l[n]) } }
        guard !mixed.isEmpty else { throw Problem(text: "There's nothing in this topic today.") }
        self.files = files.map(Self.path)
        about = called.joined(separator: ", ")
        title = "Kagi News"
        if stories != mixed { stories = Array(mixed.prefix(24)) }
    }

    /// "World" is in world.json.
    nonisolated static func file(_ name: String) -> String { name == "Technology" ? "tech" : name.lowercased().replacingOccurrences(of: " ", with: "_") }
    nonisolated static func path(_ file: String) -> String { file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/;?#%"))) ?? "" }

    /// The topic someone means by "texas", which is called "USA | Texas".
    nonisolated static func topic(_ said: String, _ all: [(name: String, file: String)]) -> (name: String, file: String)? {
        func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces) }
        let w = plain(said)
        guard !w.isEmpty else { return nil }
        return (all.first { plain($0.name) == w } ?? all.first { plain($0.name.components(separatedBy: "|").last ?? "") == w } ?? all.first { plain($0.name).hasPrefix(w) } ?? (w.count > 2 ? all.first { plain($0.name).contains(w) } : nil))
    }

    nonisolated static func stories(_ j: JSON, _ file: String, issue: JSON) -> [Story] {
        let home = "https://news.kagi.com/" + path(file)
        // /world/2026121711/…: the day, which issue of that day, and the story's number. Only when this topic is from that issue.
        let made = j["timestamp"].number ?? 0, out = issue["createdAt"].date?.timeIntervalSince1970 ?? 0, name = (issue["dateSlug"].string ?? "").filter(\.isNumber)
        let base = abs(out - made) < 72_000 && name.count > 8 ? home + "/" + name : nil
        return j["clusters"].list.compactMap { c in
            guard let t = c["title"].string, !t.isEmpty else { return nil }
            let n = c["cluster_number"].int
            let picture = [c["primary_image"]["url"].string, c["secondary_image"]["url"].string].compactMap { $0 }.first { $0.hasPrefix("https://") }
            return Story(id: file + "/" + t, title: t, link: base.flatMap { b in n.map { "\(b)\($0)/story" } } ?? home, source: c["category"].string ?? "", points: c["unique_domains"].int ?? c["domains"].list.count,
                         emoji: c["emoji"].string.flatMap { $0.isEmpty || $0.count > 2 ? nil : $0 }, picture: picture, about: lead(c["short_summary"].string ?? ""))
        }
    }

    /// The first paragraph, without its footnotes: "said [bbc.co.uk#1][dw.com#2]."
    nonisolated static func lead(_ s: String) -> String {
        let p = s.components(separatedBy: "\n").first { !$0.isEmpty } ?? ""
        return p.replacingOccurrences(of: #"\s*\[[^\[\]]*#\d+\]"#, with: "", options: .regularExpression)
    }
}

final class FeedReader: NSObject, XMLParserDelegate {
    private var title = "", stories: [Story] = [], path: [String] = [], text = "", inside = false
    private var now: (title: String, link: String, date: Date?) = ("", "", nil)

    static func read(_ d: Data) -> (title: String, stories: [Story]) {
        let r = FeedReader(), p = XMLParser(data: d)
        p.shouldResolveExternalEntities = false
        p.delegate = r
        p.parse()
        return (r.title, r.stories)
    }

    func parser(_ parser: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        if e == "item" || e == "entry" { inside = true; now = ("", "", nil) }
        if inside, e == "link", let h = a["href"], now.link.isEmpty || a["rel"] == "alternate" { now.link = h }
        path.append(e)
        text = ""
    }
    func parser(_ parser: XMLParser, foundCharacters s: String) { if text.count < 4000 { text += s } }
    func parser(_ parser: XMLParser, foundCDATA d: Data) { if text.count < 4000 { text += String(decoding: d, as: UTF8.self) } }
    func parser(_ parser: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        path.removeLast(path.isEmpty ? 0 : 1)
        let t = Self.plain(text), parent = path.last ?? ""
        if inside, parent == "item" || parent == "entry" {
            switch e {
            case "title": now.title = t
            case "link": if !t.isEmpty { now.link = t }
            case "pubDate", "published", "dc:date", "updated": if now.date == nil { now.date = Dates.read(t) }
            default: break
            }
        } else if !inside, e == "title", title.isEmpty, parent == "channel" || parent == "feed" { title = t }
        if e == "item" || e == "entry" {
            inside = false
            if !now.title.isEmpty, stories.count < 60 { stories.append(Story(id: "\(stories.count)" + now.link, title: now.title, link: now.link, date: now.date)) }
        }
        text = ""
    }

    /// Without tags, and with &amp; as it should be read.
    static func plain(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&#39;", "'"), ("&#039;", "'"), ("&#8217;", "’"), ("&#8216;", "‘"), ("&#8220;", "“"), ("&#8221;", "”"), ("&#8211;", "–"), ("&#8212;", "—"), ("&#8230;", "…"), ("&quot;", "\""), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] { t = t.replacingOccurrences(of: a, with: b) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Wikipedia: what happened on this day.
final class HistoryFeed: Feed {
    struct Event: Identifiable, Equatable { let id: Int, year: Int, text: String, image: String?, link: String? }
    @Published private(set) var events: [Event] = []
    private var day = ""
    override var every: Double { 3600 }
    override func load() async throws {
        let today = Dates.day(Date())
        guard day != today || events.isEmpty else { return }
        let p = today.components(separatedBy: "-")
        let lang = key.isEmpty ? "en" : key
        let r = try await Web.json("https://api.wikimedia.org/feed/v1/wikipedia/\(lang)/onthisday/selected/\(p[1])/\(p[2])")
        let all = r["selected"].list.enumerated().compactMap { i, e -> Event? in
            guard let y = e["year"].int, let t = e["text"].string else { return nil }
            let pages = e["pages"].list
            return Event(id: i, year: y, text: FeedReader.plain(t), image: pages.compactMap { $0["thumbnail"]["source"].string }.first, link: pages.first?["content_urls"]["desktop"]["page"].string)
        }
        guard !all.isEmpty else { throw Problem(text: "Wikipedia has nothing for today in this language.") }
        events = all
        day = today
    }
    override func fill() { events = [Event(id: 0, year: 1903, text: "The Wright brothers make the first powered flight, near Kitty Hawk.", image: nil, link: nil), Event(id: 1, year: 1770, text: "Ludwig van Beethoven is baptised in Bonn.", image: nil, link: nil)] }
}

/// Wikimedia's picture of the day, with who took it.
final class PictureFeed: Feed {
    @Published private(set) var image: String?
    @Published private(set) var caption = ""
    @Published private(set) var credit = ""
    @Published private(set) var page: String?
    override var every: Double { 3600 }
    override func load() async throws {
        let r = try await Web.json("https://api.wikimedia.org/feed/v1/wikipedia/en/featured/\(Dates.day(Date()).replacingOccurrences(of: "-", with: "/"))")["image"]
        guard let i = r["thumbnail"]["source"].string ?? r["image"]["source"].string else { throw Problem(text: "There's no picture for today yet.") }
        image = i
        caption = r["description"]["text"].string ?? ""
        credit = [r["artist"]["text"].string, r["license"]["type"].string].compactMap { $0 }.joined(separator: ", ")
        page = r["file_page"].string
    }
    override func fill() { caption = "Evening light over the valley"; credit = "A photographer, CC BY 4.0" }
}

final class ComicFeed: Feed {
    @Published private(set) var title = ""
    @Published private(set) var image: String?
    @Published private(set) var joke = ""
    override var every: Double { 3600 }
    override func load() async throws {
        let r = try await Web.json("https://xkcd.com/info.0.json")
        title = r["safe_title"].string ?? "xkcd"
        joke = r["alt"].string ?? ""
        image = r["img"].string
    }
    override func fill() { title = "xkcd"; joke = "The newest comic appears here." }
}

final class PetFeed: Feed {
    @Published private(set) var image: String?
    override var every: Double { 60 }
    override func load() async throws {
        let cat = key == "cat" || key == "both" && Bool.random()
        image = cat ? try await Web.json("https://api.thecatapi.com/v1/images/search")[0]["url"].string : try await Web.json("https://dog.ceo/api/breeds/image/random")["message"].string
    }
}

// MARK: - Sky and earth

final class AirFeed: Feed {
    @Published private(set) var city = ""
    @Published private(set) var index = 0.0
    @Published private(set) var parts: [(name: String, value: Double)] = []
    @Published private(set) var hours: [Double] = []
    @Published private(set) var uv = 0.0
    override var every: Double { 1800 }
    override func load() async throws {
        let c = try await Here.find(key)
        let r = try await Web.json("https://air-quality-api.open-meteo.com/v1/air-quality", ["latitude": "\(c.lat)", "longitude": "\(c.lon)", "current": "european_aqi,pm2_5,pm10,ozone,nitrogen_dioxide,uv_index", "hourly": "european_aqi", "forecast_days": "1", "timezone": "auto"])
        guard let i = r["current"]["european_aqi"].number else { throw Problem(text: "There's no air data for this place.") }
        city = c.name
        index = i
        uv = r["current"]["uv_index"].number ?? 0
        parts = [("PM2.5", "pm2_5"), ("PM10", "pm10"), ("O₃", "ozone"), ("NO₂", "nitrogen_dioxide")].compactMap { n, k in r["current"][k].number.map { (name: n, value: $0) } }
        hours = r["hourly"]["european_aqi"].list.compactMap(\.number)
    }
    override func fill() { city = "Lisbon"; index = 32; uv = 4; parts = [("PM2.5", 7), ("PM10", 14), ("O₃", 62), ("NO₂", 11)]; hours = wave(24, 32, 10, 4) }
    /// Open-Meteo's scale for the European index.
    static func word(_ i: Double) -> (String, Color) {
        i < 20 ? ("Good", Palette.teal) : i < 40 ? ("Fair", Palette.green) : i < 60 ? ("Moderate", Palette.yellow) : i < 80 ? ("Poor", Palette.orange) : i < 100 ? ("Very poor", Palette.red) : ("Extremely poor", Palette.violet)
    }
}

final class HoursFeed: Feed {
    struct Hour: Identifiable, Equatable { let id: Int, name: String, temp: Double, rain: Double, sky: Sky, day: Bool }
    @Published private(set) var city = ""
    @Published private(set) var hours: [Hour] = []
    override var every: Double { 1200 }
    override func load() async throws {
        let c = try await Here.find(key)
        let r = try await Web.json("https://api.open-meteo.com/v1/forecast", ["latitude": "\(c.lat)", "longitude": "\(c.lon)", "hourly": "temperature_2m,precipitation_probability,weather_code,is_day", "forecast_hours": "24", "timezone": "auto",
                                                                             "temperature_unit": ConfigStore.shared.config.useFahrenheit ? "fahrenheit" : "celsius"])["hourly"]
        hours = r["time"].list.enumerated().compactMap { i, t in
            guard let temp = r["temperature_2m"][i].number, let h = t.string?.suffix(5).prefix(2) else { return nil }
            return Hour(id: i, name: String(h), temp: temp, rain: (r["precipitation_probability"][i].number ?? 0) / 100, sky: Sky(code: r["weather_code"][i].int ?? 0), day: r["is_day"][i].int != 0)
        }
        city = c.name
        if hours.isEmpty { throw Problem(text: "There's no forecast for this place.") }
    }
    override func fill() {
        city = "Lisbon"
        let temps = wave(24, 18, 4, 4.2)
        hours = (0..<24).map { (i: Int) -> Hour in
            let rain = max(0, 0.75 * sin(Double(i - 9) / 3.4)), sky: Sky = i < 8 ? .partly : i < 16 ? .rain : .clear
            return Hour(id: i, name: String(format: "%02d", (i + 9) % 24), temp: temps[i], rain: rain, sky: sky, day: i < 11 || i > 21)
        }
    }
}

/// Where the International Space Station is, and will be.
final class StationFeed: Feed {
    struct Spot: Equatable { let lat: Double, lon: Double, at: Double }
    @Published private(set) var here = Spot(lat: 0, lon: 0, at: 0)
    @Published private(set) var speed = 0.0
    @Published private(set) var height = 0.0
    @Published private(set) var light = true
    @Published private(set) var path: [Spot] = []
    private var lastPath = 0.0
    override var every: Double { 10 }
    private static let address = "https://api.wheretheiss.at/v1/satellites/25544"

    override func load() async throws {
        let r = try await Web.json(Self.address), now = Date().timeIntervalSince1970
        guard let lat = r["latitude"].number, let lon = r["longitude"].number else { throw Problem(text: "The station's position isn't available right now.") }
        here = Spot(lat: lat, lon: lon, at: now)
        speed = r["velocity"].number ?? 0
        height = r["altitude"].number ?? 0
        light = r["visibility"].string != "eclipsed"
        // Half a turn around the earth ahead, at most once in 5 minutes.
        if now - lastPath > 300 {
            lastPath = now
            var all: [Spot] = []
            for part in 0..<3 {
                let times = (0..<10).map { Int(now) + (part * 10 + $0) * 110 }
                all += (try? await Web.json(Self.address + "/positions", ["timestamps": times.map(String.init).joined(separator: ",")]))?.list.compactMap { p in p["latitude"].number.flatMap { a in p["longitude"].number.map { Spot(lat: a, lon: $0, at: p["timestamp"].number ?? 0) } } } ?? []
            }
            if all.count > 10 { path = all }
        }
    }
    override func fill() {
        path = (0..<30).map { (i: Int) -> Spot in let a = Double(i) / 30 * 2 * Double.pi + 0.4; return Spot(lat: 51 * sin(a), lon: Double(i) * 8 - 60, at: 0) }
        here = path[0]; speed = 27600; height = 418
    }
}

/// USGS: every earthquake above 4.5 in the past day.
final class QuakeFeed: Feed {
    struct Quake: Identifiable, Equatable { let id: String, size: Double, place: String, date: Date, lat: Double, lon: Double, link: String }
    @Published private(set) var quakes: [Quake] = []
    override var every: Double { 300 }
    override func load() async throws {
        quakes = try await Web.json("https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/4.5_day.geojson")["features"].list.compactMap { f in
            let p = f["properties"], c = f["geometry"]["coordinates"]
            guard let id = f["id"].string, let m = p["mag"].number, let t = p["time"].number, let lon = c[0].number, let lat = c[1].number else { return nil }
            return Quake(id: id, size: m, place: p["place"].string ?? "", date: Date(timeIntervalSince1970: t / 1000), lat: lat, lon: lon, link: p["url"].string ?? "")
        }
        .sorted { $0.date > $1.date }
    }
    override func fill() {
        quakes = [(6.1, "112 km S of Hihifo, Tonga", -16.9, -173.8, 2.0), (4.8, "60 km E of Miyako, Japan", 39.6, 142.7, 5), (5.2, "Northern Mid-Atlantic Ridge", 31, -41, 9), (4.6, "40 km W of Coquimbo, Chile", -30, -71.8, 14), (4.9, "Java, Indonesia", -8.1, 110, 19)]
            .map { Quake(id: $0.1, size: $0.0, place: $0.1, date: Date().addingTimeInterval(-$0.4 * 3600), lat: $0.2, lon: $0.3, link: "") }
    }
}

/// The Launch Library: the next rockets. It allows 15 questions an hour.
final class LaunchFeed: Feed {
    struct Launch: Identifiable, Equatable { let id: String, rocket: String, payload: String, date: Date, status: String, sure: Bool }
    @Published private(set) var launches: [Launch] = []
    override var every: Double { 1800 }
    override func load() async throws {
        let all = try await Web.json("https://ll.thespacedevs.com/2.3.0/launches/upcoming/", ["limit": "8", "mode": "list"])["results"].list.compactMap { l -> Launch? in
            guard let id = l["id"].string, let d = l["net"].date else { return nil }
            let n = (l["name"].string ?? "").components(separatedBy: " | ")
            return Launch(id: id, rocket: n[0], payload: n.count > 1 ? n[1] : "", date: d, status: l["status"]["name"].string ?? "", sure: ["SEC", "MIN", "HR"].contains(l["net_precision"]["abbrev"].string ?? ""))
        }
        launches = all.filter { $0.date > Date().addingTimeInterval(-1200) }.sorted { $0.date < $1.date }
        if launches.isEmpty { throw Problem(text: "No launches are planned right now.") }
    }
    override func fill() {
        launches = [("Falcon 9 Block 5", "Starlink Group 12-9", 4.6), ("Ariane 64", "Weather satellite", 49), ("Electron", "Two small satellites", 98), ("Vulcan", "Cargo to the station", 170)]
            .map { Launch(id: $0.0, rocket: $0.0, payload: $0.1, date: Date().addingTimeInterval($0.2 * 3600), status: "Go for Launch", sure: true) }
    }
}

// MARK: - Games and sport

/// Jolpica's Formula 1 results.
final class RacingFeed: Feed {
    struct Race: Equatable { let name: String, track: String, country: String, date: Date, round: Int }
    struct Driver: Identifiable, Equatable { let id: String, name: String, team: String, points: Double }
    @Published private(set) var next: Race?
    @Published private(set) var drivers: [Driver] = []
    @Published private(set) var season = ""
    override var every: Double { 3600 }
    private static let api = "https://api.jolpi.ca/ergast/f1/"

    static func race(_ r: JSON) -> Race? {
        guard let n = r["raceName"].string, let d = r["date"].string, let date = Dates.read(d + "T" + (r["time"].string ?? "12:00:00Z")) else { return nil }
        return Race(name: n, track: r["Circuit"]["circuitName"].string ?? "", country: r["Circuit"]["Location"]["country"].string ?? "", date: date, round: r["round"].int ?? 0)
    }
    override func load() async throws {
        let n = try await Web.json(Self.api + "current/next.json"), s = try await Web.json(Self.api + "current/driverStandings.json")["MRData"]["StandingsTable"]["StandingsLists"][0]
        next = Self.race(n["MRData"]["RaceTable"]["Races"][0])
        season = s["season"].string ?? ""
        drivers = s["DriverStandings"].list.compactMap { d in
            guard let id = d["Driver"]["driverId"].string else { return nil }
            return Driver(id: id, name: [d["Driver"]["givenName"].string?.prefix(1).description.appending("."), d["Driver"]["familyName"].string].compactMap { $0 }.joined(separator: " "), team: d["Constructors"].list.last?["name"].string ?? "", points: d["points"].number ?? 0)
        }
        if drivers.isEmpty, next == nil { throw Problem(text: "The season's results aren't out yet.") }
    }
    override func fill() {
        season = "2026"
        next = Race(name: "Monaco Grand Prix", track: "Circuit de Monaco", country: "Monaco", date: Date().addingTimeInterval(3.4 * 86400), round: 8)
        drivers = [("A. Rossi", "Ferrari", 188), ("L. Meyer", "McLaren", 171), ("J. Silva", "Mercedes", 154), ("K. Tanaka", "Red Bull", 131), ("P. Novak", "Williams", 96), ("E. Laurent", "Alpine", 72)].map { Driver(id: $0.0, name: $0.0, team: $0.1, points: $0.2) }
    }
    static func color(_ team: String) -> Color {
        let t = team.lowercased()
        for (k, c) in [("ferrari", "#E8002D"), ("mclaren", "#FF8000"), ("mercedes", "#27F4D2"), ("red bull", "#3671C6"), ("williams", "#64C4FF"), ("alpine", "#FF87BC"), ("aston", "#229971"), ("haas", "#B6BABD"), ("rb", "#6692FF"), ("audi", "#00E701"), ("sauber", "#52E252"), ("cadillac", "#C9B037")] where t.contains(k) { return Color(hex: c) ?? .white }
        return .white
    }
}

/// chess.com or Lichess. The key is "lichess|name".
final class ChessFeed: Feed {
    struct Form: Identifiable, Equatable { let id: String, rating: Int, best: Int?, won: Int, drawn: Int, lost: Int, games: Int, change: Int? }
    @Published private(set) var forms: [Form] = []
    @Published private(set) var name = ""
    override var every: Double { 900 }
    override func load() async throws {
        let p = key.components(separatedBy: "|"), user = p.count > 1 ? p[1].trimmingCharacters(in: .whitespaces) : "", site = p[0]
        guard !user.isEmpty, let safe = user.lowercased().addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) else { throw Problem(text: "Put your user name in this widget's options.") }
        do {
            let r = try await Web.json(site == "lichess" ? "https://lichess.org/api/user/\(safe)" : "https://api.chess.com/pub/player/\(safe)/stats")
            forms = ["bullet", "blitz", "rapid"].compactMap { f in
                if site == "lichess" {
                    let j = r["perfs"][f]
                    guard let n = j["rating"].int, let g = j["games"].int, g > 0 else { return nil }
                    return Form(id: f, rating: n, best: nil, won: 0, drawn: 0, lost: 0, games: g, change: j["prog"].int)
                }
                let j = r["chess_" + f]
                guard let n = j["last"]["rating"].int else { return nil }
                let w = j["record"]["win"].int ?? 0, d = j["record"]["draw"].int ?? 0, l = j["record"]["loss"].int ?? 0
                return Form(id: f, rating: n, best: j["best"]["rating"].int, won: w, drawn: d, lost: l, games: w + d + l, change: nil)
            }
            name = r["username"].string ?? user
        } catch let e as Web.Status where e.code == 404 { throw Problem(text: "There's no player called \(user).") }
        if forms.isEmpty { throw Problem(text: "\(user) hasn't played any rated games.") }
    }
    override func fill() { name = "knightrider"; forms = [Form(id: "bullet", rating: 1284, best: 1390, won: 412, drawn: 31, lost: 398, games: 841, change: 12), Form(id: "blitz", rating: 1462, best: 1511, won: 905, drawn: 88, lost: 861, games: 1854, change: -8), Form(id: "rapid", rating: 1630, best: 1655, won: 310, drawn: 42, lost: 255, games: 607, change: 21)] }
}

/// ESPN's scoreboards.
final class ScoresFeed: Feed {
    struct Side: Equatable { let name: String, short: String, logo: String?, score: String, won: Bool, color: Color }
    struct Game: Identifiable, Equatable { let id: String, home: Side, away: Side, state: String, detail: String, date: Date, link: String? }
    @Published private(set) var games: [Game] = []
    @Published private(set) var league = ""
    override var every: Double { games.contains { $0.state == "in" } ? 30 : 600 }
    static let leagues: [(value: String, title: String)] = [
        ("soccer/eng.1", "Premier League"), ("soccer/uefa.champions", "Champions League"), ("soccer/esp.1", "La Liga"), ("soccer/ger.1", "Bundesliga"), ("soccer/ita.1", "Serie A"), ("soccer/fra.1", "Ligue 1"), ("soccer/usa.1", "MLS"), ("soccer/fifa.world", "World Cup"),
        ("basketball/nba", "NBA"), ("basketball/wnba", "WNBA"), ("football/nfl", "NFL"), ("hockey/nhl", "NHL"), ("baseball/mlb", "MLB")]
    override func load() async throws {
        let r = try await Web.json("https://site.api.espn.com/apis/site/v2/sports/\(key.isEmpty ? "soccer/eng.1" : key)/scoreboard")
        league = r["leagues"][0]["abbreviation"].string ?? ""
        games = r["events"].list.compactMap { e in
            let c = e["competitions"][0]["competitors"].list
            func side(_ s: String) -> Side? {
                guard let t = c.first(where: { $0["homeAway"].string == s }) else { return nil }
                let j = t["team"]
                return Side(name: j["shortDisplayName"].string ?? j["displayName"].string ?? "", short: j["abbreviation"].string ?? "", logo: j["logo"].string?.replacingOccurrences(of: "http://", with: "https://"), score: t["score"].string ?? "", won: t["winner"].bool ?? false, color: j["color"].string.flatMap { Color(hex: "#" + $0) } ?? .gray)
            }
            guard let id = e["id"].string, let h = side("home"), let a = side("away"), let d = e["date"].date else { return nil }
            let s = e["status"]["type"]
            return Game(id: id, home: h, away: a, state: s["state"].string ?? "pre", detail: s["shortDetail"].string ?? "", date: d, link: e["links"][0]["href"].string)
        }
        .sorted { ($0.state == "in" ? 0 : 1, $0.date) < ($1.state == "in" ? 0 : 1, $1.date) }
    }
    override func fill() {
        func s(_ n: String, _ p: String, _ c: String, _ won: Bool = false) -> Side { Side(name: n, short: String(n.prefix(3)).uppercased(), logo: nil, score: p, won: won, color: Color(hex: c) ?? .gray) }
        games = [Game(id: "1", home: s("Harbour", "2", "#2A6FDB"), away: s("Northgate", "1", "#D94141"), state: "in", detail: "67'", date: Date(), link: nil), Game(id: "2", home: s("Riverside", "0", "#2FA36B"), away: s("Old Town", "3", "#8A4FD3", true), state: "post", detail: "FT", date: Date(), link: nil),
                 Game(id: "3", home: s("Eastfield", "", "#E08A1E"), away: s("Lakeview", "", "#20A4B8"), state: "pre", detail: "", date: Date().addingTimeInterval(7200), link: nil), Game(id: "4", home: s("Kingsway", "", "#C23B7A"), away: s("Westhill", "", "#556070"), state: "pre", detail: "", date: Date().addingTimeInterval(90000), link: nil)]
    }
}

// MARK: - Code and web

final class StatusFeed: Feed {
    struct Site: Identifiable, Equatable { let id: String, name: String, level: String, text: String, link: String }
    @Published private(set) var sites: [Site] = []
    override var every: Double { 180 }
    static let known: [(id: String, name: String, host: String)] = [
        ("github", "GitHub", "www.githubstatus.com"), ("claude", "Claude", "status.claude.com"), ("openai", "OpenAI", "status.openai.com"), ("cloudflare", "Cloudflare", "www.cloudflarestatus.com"), ("discord", "Discord", "discordstatus.com"), ("reddit", "Reddit", "www.redditstatus.com"),
        ("figma", "Figma", "status.figma.com"), ("notion", "Notion", "www.notion-status.com"), ("linear", "Linear", "linearstatus.com"), ("vercel", "Vercel", "www.vercel-status.com"), ("netlify", "Netlify", "www.netlifystatus.com"), ("npm", "npm", "status.npmjs.org"),
        ("zoom", "Zoom", "www.zoomstatus.com"), ("dropbox", "Dropbox", "status.dropbox.com"), ("stripe", "Stripe", "www.stripestatus.com"), ("atlassian", "Atlassian", "status.atlassian.com"), ("digitalocean", "DigitalOcean", "status.digitalocean.com"), ("twilio", "Twilio", "status.twilio.com")]

    override func load() async throws {
        let wanted = key.components(separatedBy: ",").map { $0.lowercased() }.compactMap { k in Self.known.first { $0.id == k || $0.name.lowercased() == k } }
        guard !wanted.isEmpty else { throw Problem(text: "Choose services in this widget's options.") }
        let found = await withTaskGroup(of: (Int, Site?).self) { group in
            for (i, w) in wanted.enumerated() {
                group.addTask {
                    let s = (try? await Web.json("https://\(w.host)/api/v2/status.json"))?["status"]
                    return (i, Site(id: w.id, name: w.name, level: s?["indicator"].string ?? "unknown", text: s?["description"].string ?? "No answer", link: "https://" + w.host))
                }
            }
            return await group.reduce(into: [(Int, Site?)]()) { $0.append($1) }
        }
        let all = found.sorted { $0.0 < $1.0 }.compactMap(\.1)
        if all.allSatisfy({ $0.level == "unknown" }) { throw URLError(.notConnectedToInternet) }
        sites = all
    }
    override func fill() { sites = [("GitHub", "none", "All Systems Operational"), ("Claude", "none", "All Systems Operational"), ("Cloudflare", "minor", "Minor Service Outage"), ("Discord", "none", "All Systems Operational"), ("Figma", "none", "All Systems Operational")].map { Site(id: $0.0, name: $0.0, level: $0.1, text: $0.2, link: "") } }
}

/// A repository on GitHub.
final class RepoFeed: Feed {
    @Published private(set) var name = ""
    @Published private(set) var about = ""
    @Published private(set) var stars = 0
    @Published private(set) var forks = 0
    @Published private(set) var issues = 0
    @Published private(set) var language = ""
    override var every: Double { 900 }
    override func load() async throws {
        let path = key.replacingOccurrences(of: "https://github.com/", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard path.range(of: #"^[\w.-]+/[\w.-]+$"#, options: .regularExpression) != nil else { throw Problem(text: "Put a repository in this widget's options, like apple/swift.") }
        do {
            let r = try await Web.json("https://api.github.com/repos/" + path)
            name = r["full_name"].string ?? path
            about = r["description"].string ?? ""
            stars = r["stargazers_count"].int ?? 0
            forks = r["forks_count"].int ?? 0
            issues = r["open_issues_count"].int ?? 0
            language = r["language"].string ?? ""
        } catch let e as Web.Status where e.code == 404 { throw Problem(text: "GitHub has no public repository called \(path).") }
    }
    override func fill() { name = "octocat/hello-world"; about = "My first repository on GitHub"; stars = 2841; forks = 317; issues = 12; language = "Swift" }
}

final class PackageFeed: Feed {
    @Published private(set) var days: [Double] = []
    override var every: Double { 7200 }
    override func load() async throws {
        let n = key.trimmingCharacters(in: .whitespaces)
        guard n.range(of: #"^(@[\w.-]+/)?[\w.-]+$"#, options: .regularExpression) != nil else { throw Problem(text: "Put a package in this widget's options, like react.") }
        do { days = try await Web.json("https://api.npmjs.org/downloads/range/last-month/" + n)["downloads"].list.compactMap { $0["downloads"].number } } catch let e as Web.Status where e.code == 404 { throw Problem(text: "npm has no package called \(n).") }
        // The newest days aren't counted at once.
        while days.last == 0 { days.removeLast() }
        if days.isEmpty { throw Problem(text: "npm has no numbers for this package yet.") }
    }
    override func fill() { days = wave(30, 28000, 900, 1).enumerated().map { $0 % 7 < 5 ? $1 : $1 * 0.6 } }
}

final class BlueskyFeed: Feed {
    @Published private(set) var name = ""
    @Published private(set) var handle = ""
    @Published private(set) var image: String?
    @Published private(set) var followers = 0
    @Published private(set) var posts = 0
    @Published private(set) var last: (text: String, likes: Int, reposts: Int, replies: Int)?
    override var every: Double { 300 }
    override func load() async throws {
        if key.hasPrefix("mastodon|") { return try await mastodon(String(key.dropFirst(9))) }
        var who = key.trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
        guard !who.isEmpty else { throw Problem(text: "Put a Bluesky handle in this widget's options.") }
        if !who.contains("."), !who.hasPrefix("did:") { who += ".bsky.social" }
        let api = "https://public.api.bsky.app/xrpc/app.bsky."
        do {
            let r = try await Web.json(api + "actor.getProfile", ["actor": who])
            handle = r["handle"].string ?? who
            name = r["displayName"].string.flatMap { $0.isEmpty ? nil : $0 } ?? handle
            image = r["avatar"].string
            followers = r["followersCount"].int ?? 0
            posts = r["postsCount"].int ?? 0
            page = "https://bsky.app/profile/" + handle
        } catch let e as Web.Status where e.code == 400 { throw Problem(text: "Bluesky has no one called \(who).") }
        let f = try? await Web.json(api + "feed.getAuthorFeed", ["actor": who, "limit": "5", "filter": "posts_no_replies"])
        last = f?["feed"].list.first { !$0["reason"].exists }.map { p in (p["post"]["record"]["text"].string ?? "", p["post"]["likeCount"].int ?? 0, p["post"]["repostCount"].int ?? 0, p["post"]["replyCount"].int ?? 0) }
    }
    private func mastodon(_ address: String) async throws {
        // @name@server, or https://server/@name
        var p = address.replacingOccurrences(of: "https://", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "@/ ")).components(separatedBy: "@")
        if p.count == 2, address.contains("/@") { p = [p[1], p[0].trimmingCharacters(in: CharacterSet(charactersIn: "/"))] }
        guard p.count == 2, p[1].range(of: #"^[\w.-]+\.\w+$"#, options: .regularExpression) != nil else { throw Problem(text: "Write the address like @name@mastodon.social in this widget's options.") }
        let api = "https://\(p[1])/api/v1/accounts/"
        do { read(try await Web.json(api + "lookup", ["acct": p[0]]), server: p[1]) } catch let e as Web.Status where e.code == 404 { throw Problem(text: "\(p[1]) has no one called \(p[0]).") }
        guard let id = number, id.allSatisfy(\.isNumber) else { return }
        // Some servers show posts only to members.
        if let s = (try? await Web.json(api + id + "/statuses", ["limit": "1", "exclude_replies": "true", "exclude_reblogs": "true"]))?[0], s.exists {
            last = (FeedReader.plain((s["content"].string ?? "").replacingOccurrences(of: "</p><p>", with: " ")), s["favourites_count"].int ?? 0, s["reblogs_count"].int ?? 0, s["replies_count"].int ?? 0)
        }
    }
    private(set) var page = "", number: String?
    func read(_ r: JSON, server: String) {
        number = r["id"].string
        handle = (r["username"].string ?? "") + "@" + server
        name = r["display_name"].string.flatMap(\.nothing) ?? handle
        image = r["avatar_static"].string ?? r["avatar"].string
        followers = r["followers_count"].int ?? 0
        posts = r["statuses_count"].int ?? 0
        page = r["url"].string ?? ""
    }
    override func fill() { name = "Night Owl Books"; handle = key.hasPrefix("mastodon|") ? "nightowl@example.social" : "nightowl.example"; followers = 18420; posts = 964; last = ("We stay open until the last reader leaves. Tonight: soup and short stories.", 312, 48, 21) }
}
