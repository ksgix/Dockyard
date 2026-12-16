// YouTube, Twitch, Mastodon, Lemmy, Discord and Stack Overflow. All but Twitch work without an account.
import SwiftUI

extension Catalog {
    static let socialWidgets: [WidgetSpec] = [
        .fed("youtube", "YouTube", "play.rectangle.fill", .social, "The newest videos of the channels you choose", size: (5, 4), least: (3, 2), most: (12, 10), scales: false, keywords: "youtube channel videos subscriptions google",
             options: [.text("channels", "Channels", "@kurzgesagt; @veritasium", usual: "@kurzgesagt", note: "The @names from the channels' addresses, with semicolons between them."), .toggle("long", "Without Shorts", on: true)],
             VideoFeed.self, key: { $0["channels"] }) { f, c in VideoTile(feed: f, long: c.options.on("long")) },
        .fed("twitch", "Twitch", "play.tv.fill", .social, "Who's live now, and for how many", size: (4, 4), least: (3, 2), most: (7, 10), scales: false, keywords: "twitch streams live streamers games",
             options: [.text("who", "Streamers", "lofigirl, esl_csgo", note: "Names with commas between them.")], services: { _ in [.twitch] }, TwitchFeed.self, key: { $0.list("who").joined(separator: ",") }) { f, _ in TwitchTile(feed: f) },
        .fed("mastodon", "Mastodon", "bubble.left.and.text.bubble.right.fill", .social, "Someone's followers and newest post", size: (3, 2), least: (3, 2), most: (6, 4), keywords: "mastodon fediverse social followers pixelfed",
             options: [.text("who", "Address", "@Mastodon@mastodon.social")], BlueskyFeed.self, key: { "mastodon|" + $0["who"] }) { f, _ in BlueskyTile(feed: f) },
        .fed("lemmy", "Lemmy", "text.bubble.fill", .social, "What a community talks about", size: (4, 4), least: (3, 2), most: (8, 10), scales: false, keywords: "lemmy fediverse reddit forum community",
             options: [.text("where", "Community", "technology@lemmy.world", usual: "technology@lemmy.world"), .choice("sort", "Sort", [("Hot", "Hot"), ("Active", "Active"), ("New", "New"), ("TopDay", "Top of the day"), ("TopWeek", "Top of the week")])],
             LemmyFeed.self, key: { $0["where"] + "|" + $0["sort"] }) { f, _ in LemmyTile(feed: f) },
        .fed("discord", "Discord", "person.2.wave.2.fill", .social, "Who's online on a server, and what they play", size: (4, 3), least: (3, 2), most: (8, 8), scales: false, keywords: "discord server online friends voice",
             options: [.text("server", "Server ID", "81384788765712384", note: "Somebody who runs the server has to switch on its widget: Server Settings → Engagement → Enable Server Widget. The ID is there too.")],
             DiscordFeed.self, key: { $0["server"] }) { f, _ in DiscordTile(feed: f) },
        .fed("stackoverflow", "Stack Overflow", "square.stack.3d.up.fill", .social, "Your reputation, and what it did this week", size: (3, 2), least: (2, 2), most: (6, 4), keywords: "stack exchange reputation badges",
             options: [.text("who", "User", "22656", note: "The number in the address of your profile, or the whole address.")], StackFeed.self, key: { $0["who"] }) { f, _ in StackTile(feed: f) },
    ]
}

// MARK: - YouTube

final class VideoFeed: Feed {
    struct Video: Identifiable, Equatable { let id: String, title: String, channel: String, date: Date, short: Bool; var picture: String? { id.count == 11 ? "https://i.ytimg.com/vi/\(id)/mqdefault.jpg" : nil } }
    @Published private(set) var videos: [Video] = []
    override var every: Double { 900 }
    /// A channel's number never changes.
    private static var known: [String: String] = [:]

    override func load() async throws {
        let names = titles(key.replacingOccurrences(of: ",", with: ";"))
        guard !names.isEmpty else { throw Problem(text: "Put the @names of channels in this widget's options.") }
        var found: [Video] = []
        for n in names.prefix(12) {
            guard let id = try await Self.channel(n) else { continue }
            found += Self.read(try await Web.data("https://www.youtube.com/feeds/videos.xml", ["channel_id": id]))
        }
        guard !found.isEmpty else { throw Problem(text: "YouTube has no channels with these names.") }
        videos = found.sorted { $0.date > $1.date }
    }
    private static func channel(_ name: String) async throws -> String? {
        if let k = known[name] { return k }
        if let r = name.range(of: #"UC[\w-]{22}"#, options: .regularExpression) { return String(name[r]) }
        let handle = name.components(separatedBy: "youtube.com/").last?.trimmingCharacters(in: CharacterSet(charactersIn: "@/ ")) ?? name
        guard let safe = handle.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "._-"))), !safe.isEmpty else { return nil }
        do {
            // The cookie turns down everything that isn't needed, so there's no page that asks first.
            let d = try await Web.data("https://www.youtube.com/@" + safe, headers: ["Cookie": "SOCS=CAI"])
            let page = String(decoding: d, as: UTF8.self)
            guard let r = page.range(of: #"(?<=channel_id=|"externalId":")UC[\w-]{22}"#, options: .regularExpression) else { return nil }
            known[name] = String(page[r])
            return known[name]
        } catch let e as Web.Status where e.code == 404 { return nil }
    }
    nonisolated static func read(_ d: Data) -> [Video] {
        Tags.read(d, ["entry"]).items.compactMap { _, f in
            guard let id = f["yt:videoId"], id.range(of: #"^[\w-]{11}$"#, options: .regularExpression) != nil, let t = f["title"], let d = f["published"].flatMap(Dates.read) else { return nil }
            return Video(id: id, title: t, channel: f["name"] ?? "", date: d, short: f["link@href"]?.contains("/shorts/") == true)
        }
    }
    override func fill() {
        videos = [("How a lighthouse lens is made", "Slow Workshop", 5), ("Crossing the Alps by night train", "Window Seat", 22), ("Bread from three ingredients", "Small Kitchen", 49), ("Why does rain smell?", "Short Answers", 70), ("Repairing a 1962 radio", "Slow Workshop", 120), ("Four days on a ferry", "Window Seat", 190)]
            .enumerated().map { Video(id: "\($0)", title: $1.0, channel: $1.1, date: Date().addingTimeInterval(-3600 * Double($1.2)), short: false) }
    }
}

private struct VideoTile: View {
    let feed: VideoFeed
    let long: Bool
    @State private var over: String?
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            let all = long ? f.videos.filter { !$0.short } : f.videos
            if all.isEmpty { Nothing(text: "No videos, only Shorts.") } else {
                GeometryReader { g in
                    let gap = 14 * u, under = 46 * u, across = max(1, Int((g.size.width + gap) / (190 * u))), w = (g.size.width - gap * CGFloat(across - 1)) / CGFloat(across)
                    let h = min(w * 9 / 16, g.size.height - under), down = max(1, Int((g.size.height + gap) / (h + under + gap)))
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: gap, alignment: .top), count: across), spacing: gap) {
                        ForEach(all.prefix(across * down)) { v in
                            VStack(alignment: .leading, spacing: 5 * u) {
                                WebPicture(url: v.picture) { LinearGradient(colors: [hue(v.channel), hue(v.channel).mix(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing) }
                                    .scaleEffect(over == v.id ? 1.06 : 1).frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 10 * u, style: .continuous))
                                    .overlay { Image(systemName: "play.circle.fill").font(.system(size: 34 * u)).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.5)).opacity(over == v.id ? 1 : 0).scaleEffect(over == v.id ? 1 : 0.7) }
                                Text(v.title).font(.system(size: 13 * u, weight: .semibold)).lineLimit(1)
                                HStack(spacing: 5 * u) { Text(v.channel).lineLimit(1); Spacer(minLength: 0); Text(Dates.ago(v.date)).monospacedDigit() }.font(.system(size: 11.5 * u)).foregroundStyle(.quiet)
                            }
                            .frame(width: w, height: h + under, alignment: .top).contentShape(Rectangle()).onHover { over = $0 ? v.id : nil }.help(v.title)
                            .onTapGesture { if !f.sample { Apps.open(url: "https://www.youtube.com/watch?v=" + v.id) } }.accessibilityElement(children: .combine).accessibilityAddTraits(.isLink)
                        }
                    }
                    .animation(.spring(duration: 0.3), value: over)
                }
                .clipped()
            }
        }
        .card(16)
    }
}

// MARK: - Twitch

final class TwitchFeed: Feed {
    struct Person: Identifiable, Equatable { let id: String, name: String; var face: String?, title = "", game = "", viewers: Int?, since: Date? }
    @Published private(set) var people: [Person] = []
    override var every: Double { 90 }
    private var token: String?, faces: [String: (name: String, face: String?)] = [:]
    override func forget() { super.forget(); token = nil; faces = [:] }

    override func load() async throws {
        let client = try Accounts.shared.need(.twitch, "client"), secret = try Accounts.shared.need(.twitch, "secret")
        let names = key.split(separator: ",").map { $0.lowercased() }.filter { $0.range(of: #"^\w{2,25}$"#, options: .regularExpression) != nil }.prefix(60)
        guard !names.isEmpty else { throw Problem(text: "Put the names of streamers in this widget's options.") }
        if token == nil {
            do {
                token = JSON(try JSONSerialization.jsonObject(with: try await Web.data("https://id.twitch.tv/oauth2/token", headers: ["Content-Type": "application/x-www-form-urlencoded"], method: "POST", body: Web.form(["client_id": client, "client_secret": secret, "grant_type": "client_credentials"]))))["access_token"].string
            } catch let e as Web.Status where e.code == 400 || e.code == 403 { throw Problem.refused(.twitch) }
        }
        let h = ["Client-Id": client, "Authorization": "Bearer " + (token ?? "")], api = "https://api.twitch.tv/helix/"
        do {
            if faces.isEmpty {
                for x in try await Web.json(api + "users?" + names.map { "login=\($0)" }.joined(separator: "&"), headers: h)["data"].list { if let l = x["login"].string { faces[l] = (x["display_name"].string ?? l, x["profile_image_url"].string) } }
                if faces.isEmpty { throw Problem(text: "Twitch knows none of these names.") }
            }
            read(try await Web.json(api + "streams?first=100&" + names.map { "user_login=\($0)" }.joined(separator: "&"), headers: h), names: Array(names))
        } catch let e as Web.Status where e.code == 401 { token = nil; throw e }
    }
    func read(_ j: JSON, names: [String]) {
        let live = Dictionary(j["data"].list.compactMap { s in s["user_login"].string.map { ($0.lowercased(), s) } }, uniquingKeysWith: { a, _ in a })
        people = names.compactMap { n -> Person? in
            let s = live[n]
            guard s != nil || faces[n] != nil else { return nil }
            return Person(id: n, name: faces[n]?.name ?? s?["user_name"].string ?? n, face: faces[n]?.face, title: s?["title"].string ?? "", game: s?["game_name"].string ?? "", viewers: s.map { $0["viewer_count"].int ?? 0 }, since: s?["started_at"].date)
        }.sorted { ($0.viewers ?? -1) > ($1.viewers ?? -1) }
    }
    override func fill() {
        people = [Person(id: "a", name: "NightOwl", title: "Building a lighthouse, day 12", game: "Harbour Sim", viewers: 18420, since: Date().addingTimeInterval(-7800)), Person(id: "b", name: "slowrally", title: "No map, no hurry", game: "Slow Rally", viewers: 912, since: Date().addingTimeInterval(-2400)),
                  Person(id: "c", name: "teo_draws", title: "Ink and coffee", game: "Art", viewers: 141, since: Date().addingTimeInterval(-14000)), Person(id: "d", name: "PixelMara"), Person(id: "e", name: "chess_anna")]
    }
}

private struct TwitchTile: View {
    let feed: TwitchFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            let live = f.people.filter { $0.viewers != nil }.count
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: live == 0 ? "Nobody's live" : "\(live) live", help: "Open Twitch") { Apps.open(url: "https://www.twitch.tv/directory/following") }
                Rows(items: f.people, height: 54, gap: 6) { p in
                    HStack(spacing: 12 * u) {
                        Face(name: p.name, url: p.face, size: 44).saturation(p.viewers == nil ? 0 : 1).opacity(p.viewers == nil ? 0.5 : 1)
                            .background { if p.viewers != nil { PulseRing(color: NSColor(Palette.red)).frame(width: 62 * u, height: 62 * u) } }
                            .overlay { if p.viewers != nil { Circle().strokeBorder(Palette.red, lineWidth: 2 * u).padding(-3 * u) } }
                        VStack(alignment: .leading, spacing: 1 * u) {
                            Text(p.name).font(.system(size: 14.5 * u, weight: .semibold)).lineLimit(1)
                            if p.viewers != nil { Text(p.title).font(.system(size: 12.5 * u)).lineLimit(1).opacity(0.85); Text(p.game).font(.system(size: 11.5 * u)).foregroundStyle(.quiet).lineLimit(1) } else { Text("Offline").font(.system(size: 12.5 * u)).foregroundStyle(.quiet) }
                        }
                        Spacer(minLength: 4 * u)
                        if let v = p.viewers {
                            VStack(alignment: .trailing, spacing: 1 * u) {
                                Label(Double(v).short, systemImage: "eye.fill").font(.system(size: 12.5 * u, weight: .semibold)).foregroundStyle(Palette.red)
                                if let s = p.since { Text(Dates.ago(s)).font(.system(size: 11.5 * u)).foregroundStyle(.quiet) }
                            }
                            .monospacedDigit()
                        }
                    }
                    .padding(.leading, 4 * u).frame(height: 54 * u).opens("https://www.twitch.tv/" + p.id)
                }
            }
        }
        .card()
    }
}

// MARK: - Lemmy

final class LemmyFeed: Feed {
    @Published private(set) var stories: [Story] = []
    @Published private(set) var title = ""
    override var every: Double { 300 }
    override func load() async throws {
        let p = key.components(separatedBy: "|"), parts = p[0].trimmingCharacters(in: CharacterSet(charactersIn: "!@ ")).components(separatedBy: "@")
        guard parts.count == 2, parts[0].range(of: #"^\w+$"#, options: .regularExpression) != nil, parts[1].range(of: #"^[\w.-]+\.\w+$"#, options: .regularExpression) != nil else { throw Problem(text: "Write the community like technology@lemmy.world in this widget's options.") }
        do {
            stories = Self.read(try await Web.json("https://\(parts[1])/api/v3/post/list", ["community_name": parts[0], "sort": p.count > 1 ? p[1] : "Hot", "limit": "20"]))
            title = parts[0]
        } catch let e as Web.Status where e.code == 404 || e.code == 400 { throw Problem(text: "There's no community called \(parts[0]) at \(parts[1]).") }
    }
    nonisolated static func read(_ j: JSON) -> [Story] {
        j["posts"].list.compactMap { x in
            let p = x["post"]
            guard let id = p["id"].string, let t = p["name"].string, p["nsfw"].bool != true else { return nil }
            let talk = p["ap_id"].string
            return Story(id: id, title: t, link: p["url"].string ?? talk ?? "", source: p["url"].string.flatMap { URL(string: $0)?.host() }?.replacingOccurrences(of: "www.", with: "") ?? "", date: p["published"].date, points: x["counts"]["score"].int ?? 0, comments: x["counts"]["comments"].int ?? 0, talk: talk)
        }
    }
    override func fill() {
        title = "slowtravel"
        stories = [("Three weeks by train, and what I'd pack again", 842, 96), ("The quietest ferry crossing in Europe", 511, 73), ("Show your window seat", 377, 214), ("A map of every night train this winter", 290, 41), ("Is a folding bike worth the trouble?", 144, 132), ("Small museums that are worth a detour", 98, 37)]
            .enumerated().map { Story(id: "\($0)", title: $1.0, source: "", date: Date().addingTimeInterval(-5000 * Double($0 + 1)), points: $1.1, comments: $1.2) }
    }
}

private struct LemmyTile: View {
    let feed: LemmyFeed
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: f.title)
                if f.stories.isEmpty { Nothing(text: "Nothing here yet.") } else {
                    Rows(items: f.stories, height: 58, gap: 0) { s in
                        StoryRow(story: s, side: ["\(s.comments ?? 0) comments", s.source].filter { !$0.isEmpty }.joined(separator: ", "), number: s.points, color: look.accent ?? Palette.green)
                    }
                }
            }
        }
        .card()
    }
}

// MARK: - Discord

final class DiscordFeed: Feed {
    struct Member: Identifiable, Equatable { let id: String, name: String, face: String?, status: String, game: String?, voice: Bool }
    @Published private(set) var name = ""
    @Published private(set) var online = 0
    @Published private(set) var members: [Member] = []
    override var every: Double { 60 }
    override func load() async throws {
        let id = key.trimmingCharacters(in: .whitespaces)
        guard id.range(of: #"^\d{15,21}$"#, options: .regularExpression) != nil else { throw Problem(text: "Put the ID of a Discord server in this widget's options.") }
        do { read(try await Web.json("https://discord.com/api/guilds/\(id)/widget.json")) } catch let e as Web.Status where e.code == 403 || e.code == 404 { throw Problem(text: "This server doesn't share who's online. Whoever runs it can switch on the server widget in its settings, under Engagement.") }
    }
    func read(_ j: JSON) {
        name = j["name"].string ?? "Discord"
        online = j["presence_count"].int ?? 0
        members = j["members"].list.compactMap { m in
            guard let id = m["id"].string, let n = m["username"].string else { return nil }
            return Member(id: id + n, name: n, face: m["avatar_url"].string, status: m["status"].string ?? "online", game: m["game"]["name"].string, voice: m["channel_id"].exists)
        }.sorted { ($0.voice ? 0 : 1, $0.game == nil ? 1 : 0) < ($1.voice ? 0 : 1, $1.game == nil ? 1 : 0) }
    }
    override func fill() {
        name = "The Night Desk"; online = 34
        members = [("Mara", "online", "Harbour Sim", true), ("teo", "idle", nil, true), ("Ines", "online", "Slow Rally", false), ("okafor", "dnd", nil, false), ("Lena V", "online", nil, false), ("bo", "idle", nil, false), ("Juno", "online", nil, false), ("sato", "online", nil, false), ("Anna", "dnd", nil, false), ("rui", "idle", nil, false)]
            .map { Member(id: $0.0, name: $0.0, face: nil, status: $0.1, game: $0.2, voice: $0.3) }
    }
}

private struct DiscordTile: View {
    let feed: DiscordFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 12 * u) {
                Heading(text: f.name, side: "\(f.online) online")
                GeometryReader { g in
                    let gap = 10 * u, across = max(1, Int((g.size.width + gap) / (66 * u))), w = (g.size.width - gap * CGFloat(across - 1)) / CGFloat(across), down = max(1, Int((g.size.height + gap) / (74 * u)))
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: gap), count: across), spacing: gap) {
                        ForEach(f.members.prefix(across * down)) { m in
                            VStack(spacing: 4 * u) {
                                Face(name: m.name, url: m.face, size: 42)
                                    .overlay(alignment: .bottomTrailing) { Circle().fill(m.status == "online" ? Palette.green : m.status == "idle" ? Palette.yellow : Palette.red).frame(width: 12 * u, height: 12 * u).overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 2 * u)) }
                                    .overlay(alignment: .topTrailing) { if m.voice { Image(systemName: "speaker.wave.2.fill").font(.system(size: 9 * u)).padding(4 * u).background(Palette.green.mix(0.3), in: Circle()).offset(x: 5 * u, y: -3 * u) } }
                                Text(m.name).font(.system(size: 11 * u)).lineLimit(1).opacity(0.85)
                            }
                            .frame(width: w, height: 64 * u).help(m.game.map { "\(m.name) plays \($0)" } ?? m.name).accessibilityElement(children: .combine)
                        }
                    }
                }
                .clipped()
            }
        }
        .card()
    }
}

// MARK: - Stack Overflow

final class StackFeed: Feed {
    @Published private(set) var name = ""
    @Published private(set) var points = 0
    @Published private(set) var week = 0
    @Published private(set) var badges = (gold: 0, silver: 0, bronze: 0)
    @Published private(set) var link = ""
    override var every: Double { 1800 }
    override func load() async throws {
        guard let r = key.range(of: #"\d+"#, options: .regularExpression) else { throw Problem(text: "Put the number from your Stack Overflow profile's address in this widget's options.") }
        let j = try await Web.json("https://api.stackexchange.com/2.3/users/\(key[r])", ["site": "stackoverflow"])
        guard j["items"][0].exists else { throw Problem(text: "Stack Overflow has no user with that number.") }
        read(j)
    }
    func read(_ j: JSON) {
        let x = j["items"][0], b = x["badge_counts"]
        name = FeedReader.plain(x["display_name"].string ?? ""); points = x["reputation"].int ?? 0; week = x["reputation_change_week"].int ?? 0; link = x["link"].string ?? ""
        badges = (b["gold"].int ?? 0, b["silver"].int ?? 0, b["bronze"].int ?? 0)
    }
    override func fill() { name = "Mika Sato"; points = 24817; week = 135; badges = (9, 61, 148) }
}

private struct StackTile: View {
    let feed: StackFeed
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 0) {
                // Sheets that fly onto the stack.
                HStack(alignment: .top) {
                    Text(f.name).font(.system(size: 15 * u, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4 * u)
                    VStack(spacing: 3 * u) {
                        ForEach(0..<5, id: \.self) { i in
                            DrawnIn(delay: 0.5 - 0.09 * Double(i), time: 0.45) { t in RoundedRectangle(cornerRadius: 1.5 * u).fill((look.accent ?? Palette.orange).opacity(1 - Double(i) * 0.13)).frame(width: 30 * u, height: 4.5 * u).rotationEffect(.degrees(Double(4 - i) * 7 * (2 - t)), anchor: .leading).offset(y: (1 - t) * -18 * u).opacity(t) }
                        }
                    }
                    .frame(width: 40 * u, height: 40 * u).accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 9 * u) {
                    Text(f.points.formatted()).font(.numeral(42 * u)).lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText(value: Double(f.points)))
                    if f.week != 0 { Text(f.week.formatted(.number.sign(strategy: .always()))).font(.system(size: 14 * u, weight: .semibold)).foregroundStyle(f.week > 0 ? Palette.green : Palette.red).help("This week") }
                }
                HStack(spacing: 13 * u) {
                    ForEach([(f.badges.gold, Palette.yellow), (f.badges.silver, Color(white: 0.75)), (f.badges.bronze, Color(red: 0.8, green: 0.55, blue: 0.36))], id: \.1) { n, c in
                        HStack(spacing: 5 * u) { Circle().fill(c).frame(width: 8 * u, height: 8 * u); Text(n.formatted()).font(.system(size: 13 * u)).monospacedDigit() }
                    }
                }
                .padding(.top, 6 * u)
            }
            .contentShape(Rectangle()).onTapGesture { if !f.sample { Apps.open(url: f.link) } }
        }
        .card(18)
    }
}
