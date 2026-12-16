// Coding time, games and the home: widgets that need an account or a server of your own.
import SwiftUI

extension Catalog {
    static let accountWidgets: [WidgetSpec] = [
        WidgetSpec("wakatime", "Coding time", "keyboard.fill", .code, "Today's hours at the keyboard, by language", size: (3, 3), least: (3, 2), most: (6, 6), keywords: "wakatime programming",
                   services: { _ in [.wakatime] }, sources: { [$0.feeds.get(CodingFeed.self)] }) { CodingTile(feed: $0.feeds.get(CodingFeed.self)) },
        WidgetSpec("steam", "Steam", "gamecontroller.fill", .games, "The games you played in the last two weeks", size: (4, 3), least: (3, 2), most: (8, 6), keywords: "games valve",
                   services: { _ in [.steam] }, sources: { [$0.feeds.get(SteamFeed.self)] }) { SteamTile(feed: $0.feeds.get(SteamFeed.self)) },
        WidgetSpec("home", "Home", "house.fill", .mac, "Lights to switch and sensors to read, from Home Assistant", size: (4, 3), least: (2, 1), most: (8, 8), scales: false, keywords: "home assistant smart lights sensors homekit",
                   options: [.text("things", "Show", "light.desk, sensor.temperature", note: "Entity IDs from Home Assistant, separated by commas. Empty shows your lights, switches and thermometers.")],
                   services: { _ in [.homeassistant] }, sources: { [$0.feeds.get(HomeFeed.self, $0.options.list("things").joined(separator: ","))] }) { HomeTile(feed: $0.feeds.get(HomeFeed.self, $0.options.list("things").joined(separator: ","))) },
    ]
}

// MARK: - WakaTime

final class CodingFeed: Feed {
    struct Part: Identifiable, Equatable { let id: String, seconds: Double }
    @Published private(set) var total = 0.0
    @Published private(set) var languages: [Part] = []
    @Published private(set) var project: String?
    @Published private(set) var week: [Double] = []
    override var every: Double { 300 }

    override func load() async throws {
        let key = try Accounts.shared.need(.wakatime)
        let j = try await Web.signedIn(.wakatime) {
            try await Web.json("https://wakatime.com/api/v1/users/current/summaries", ["range": "last_7_days"], headers: ["Authorization": "Basic " + Data(key.utf8).base64EncodedString()])
        }
        read(j)
    }
    func read(_ j: JSON) {
        let days = j["data"].list, today = days.last ?? JSON(nil)
        week = days.map { $0["grand_total"]["total_seconds"].number ?? 0 }
        total = week.last ?? 0
        languages = today["languages"].list.prefix(6).compactMap { l in l["name"].string.map { Part(id: $0, seconds: l["total_seconds"].number ?? 0) } }
        project = today["projects"][0]["name"].string
    }
    override func fill() {
        total = 4 * 3600 + 32 * 60; project = "widgets"
        languages = [Part(id: "Swift", seconds: 9800), Part(id: "Python", seconds: 3900), Part(id: "Markdown", seconds: 1700), Part(id: "Shell", seconds: 920)]
        week = [3.1, 5.2, 0.8, 0, 4.4, 6.1, 4.5].map { $0 * 3600 }
    }
}

private struct CodingTile: View {
    let feed: CodingFeed
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        Fed(feed: feed) { f in
            let sum = max(1, f.languages.map(\.seconds).reduce(0, +))
            VStack(alignment: .leading, spacing: 0) {
                Heading(text: "Coding today", side: f.project ?? "", help: "Open WakaTime") { Apps.open(url: "https://wakatime.com/dashboard") }
                Text("\(Int(f.total) / 3600)h \(Int(f.total) % 3600 / 60)m").font(.numeral(50 * u)).contentTransition(.numericText(value: f.total)).frame(height: 44 * u).padding(.top, 8 * u)
                GeometryReader { g in
                    DrawnIn { t in
                        HStack(spacing: 2 * u) {
                            ForEach(Array(f.languages.enumerated()), id: \.element.id) { i, l in
                                RoundedRectangle(cornerRadius: 3 * u).fill(Palette.all[i % Palette.all.count]).frame(width: max(3 * u, (g.size.width - 12 * u) * l.seconds / sum * t))
                            }
                        }
                    }
                }
                .frame(height: 10 * u).padding(.top, 8 * u)
                FlowRow(gap: 10 * u) {
                    ForEach(Array(f.languages.enumerated()), id: \.element.id) { i, l in
                        HStack(spacing: 5 * u) {
                            Circle().fill(Palette.all[i % Palette.all.count]).frame(width: 7 * u, height: 7 * u)
                            Text(l.id).font(.system(size: 12 * u)).lineLimit(1)
                            Text(Int(l.seconds).durationText).font(.system(size: 12 * u)).foregroundStyle(.quiet).monospacedDigit()
                        }
                    }
                }
                .padding(.top, 9 * u)
                Bars(values: f.week, color: look.accent ?? Palette.teal).padding(.top, 10 * u).help("The last seven days")
            }
        }
        .card()
    }
}

/// Puts things next to each other, and goes on below when the row is full.
struct FlowRow: Layout {
    var gap: CGFloat = 8
    private func places(_ width: CGFloat, _ views: Subviews) -> (spots: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, spots: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + gap * 0.5; row = 0 }
            spots.append(CGPoint(x: x, y: y))
            x += s.width + gap
            row = max(row, s.height)
        }
        return (spots, CGSize(width: width, height: y + row))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width ?? 300, subviews).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, places(b.width, subviews).spots) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
}

// MARK: - Steam

final class SteamFeed: Feed {
    struct Game: Identifiable, Equatable { let id: Int, name: String, lately: Int, ever: Int; var cover: String { "https://cdn.cloudflare.steamstatic.com/steam/apps/\(id)/header.jpg" } }
    @Published private(set) var games: [Game] = []
    @Published private(set) var name = ""
    /// What you're in right now.
    @Published private(set) var playing: String?
    override var every: Double { 300 }

    override func load() async throws {
        let key = try Accounts.shared.need(.steam), user = try Accounts.shared.need(.steam, "user"), base = "https://api.steampowered.com/"
        try await Web.signedIn(.steam) {
            let who = try await Web.json(base + "ISteamUser/GetPlayerSummaries/v2/", ["key": key, "steamids": user])["response"]["players"][0]
            guard who.exists else { throw Problem(text: "Steam doesn't know that Steam ID. It has 17 digits.", account: .steam) }
            name = who["personaname"].string ?? ""
            playing = who["gameextrainfo"].string
            read(try await Web.json(base + "IPlayerService/GetRecentlyPlayedGames/v1/", ["key": key, "steamid": user, "count": "8"]))
        }
    }
    func read(_ j: JSON) {
        games = j["response"]["games"].list.compactMap { g in
            guard let id = g["appid"].int, let name = g["name"].string else { return nil }
            return Game(id: id, name: name, lately: g["playtime_2weeks"].int ?? 0, ever: g["playtime_forever"].int ?? 0)
        }
    }
    override func fill() {
        name = "nightowl"; playing = "Lantern Deep"
        games = [Game(id: 0, name: "Lantern Deep", lately: 742, ever: 5230), Game(id: -1, name: "Orbit Yard", lately: 318, ever: 1404), Game(id: -2, name: "Paper Kingdoms", lately: 95, ever: 12080), Game(id: -3, name: "Slow Rally", lately: 41, ever: 260)]
    }
}

private struct SteamTile: View {
    let feed: SteamFeed
    @Environment(\.unit) private var u

    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: f.playing.map { "Playing \($0)" } ?? f.name, side: Int(f.games.map(\.lately).reduce(0, +) * 60).durationText + " in two weeks", help: "Open Steam") { Apps.open(url: "https://steamcommunity.com/my") }
                if f.games.isEmpty {
                    Text("Nothing played in the last two weeks, or your game details are private.").font(.system(size: 13 * u)).foregroundStyle(.quiet).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    GeometryReader { g in
                        let n = max(1, min(f.games.count, Int((g.size.height + 8 * u) / (48 * u)))), most = Double(f.games.map(\.lately).max() ?? 1)
                        VStack(spacing: 8 * u) {
                            ForEach(Array(f.games.prefix(n).enumerated()), id: \.element.id) { i, x in
                                HStack(spacing: 11 * u) {
                                    WebPicture(url: x.id > 0 ? x.cover : nil) { LinearGradient(colors: [Palette.all[(i * 3 + 4) % Palette.all.count], .black.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing).overlay(Image(systemName: "gamecontroller.fill").opacity(0.6)) }
                                        .frame(width: 84 * u, height: 40 * u).clipShape(RoundedRectangle(cornerRadius: 7 * u, style: .continuous))
                                    VStack(alignment: .leading, spacing: 5 * u) {
                                        HStack {
                                            Text(x.name).font(.system(size: 14 * u, weight: .semibold)).lineLimit(1)
                                            Spacer(minLength: 4 * u)
                                            Text((x.lately * 60).durationText).font(.system(size: 13 * u)).monospacedDigit()
                                        }
                                        Meter(part: Double(x.lately) / max(1, most), color: x.name == f.playing ? Palette.green : Palette.blue, height: 5)
                                    }
                                }
                                .frame(height: 40 * u).help("\(x.ever / 60) hours in all")
                            }
                        }
                    }
                    .clipped()
                }
            }
        }
        .card()
    }
}

// MARK: - Home Assistant

final class HomeFeed: Feed {
    struct Thing: Identifiable, Equatable {
        let id: String, name: String, state: String, unit: String, kind: String
        var isOn: Bool { state == "on" }
        var switches: Bool { ["light", "switch", "input_boolean", "fan", "scene", "script"].contains(id.prefix { $0 != "." }) }
    }
    @Published private(set) var things: [Thing] = []
    override var every: Double { 10 }

    private func base() throws -> (String, [String: String]) {
        var url = try Accounts.shared.need(.homeassistant, "url")
        while url.hasSuffix("/") { url.removeLast() }
        if !url.contains("://") { url = "http://" + url }
        return (url, ["Authorization": "Bearer " + (try Accounts.shared.need(.homeassistant))])
    }

    override func load() async throws {
        let (url, h) = try base()
        read(try await Web.signedIn(.homeassistant) { try await Web.json(url + "/api/states", headers: h) })
    }

    func read(_ j: JSON) {
        let want = key.split(separator: ",").map(String.init)
        let all = j.list.compactMap { s -> Thing? in
            guard let id = s["entity_id"].string, let state = s["state"].string else { return nil }
            let a = s["attributes"]
            return Thing(id: id, name: a["friendly_name"].string ?? id, state: state, unit: a["unit_of_measurement"].string ?? "", kind: a["device_class"].string ?? "")
        }
        let next: [Thing]
        if want.isEmpty {
            let on = all.filter { $0.id.hasPrefix("light.") || $0.id.hasPrefix("switch.") }.filter { $0.state != "unavailable" }
            let read = all.filter { ["temperature", "humidity"].contains($0.kind) && Double($0.state) != nil }
            next = Array(on.prefix(12) + read.prefix(12))
        } else { next = want.compactMap { w in all.first { $0.id == w } } }
        if next != things { withAnimation(.snappy(duration: 0.3)) { things = next } }
    }

    func press(_ t: Thing) {
        let kind = String(t.id.prefix { $0 != "." }), once = ["scene", "script"].contains(kind)
        if !once, let i = things.firstIndex(of: t) { withAnimation(.snappy(duration: 0.25)) { things[i] = Thing(id: t.id, name: t.name, state: t.isOn ? "off" : "on", unit: t.unit, kind: t.kind) } }
        guard !sample else { return }
        Task {
            if let (url, h) = try? base() { _ = try? await Web.json(url + "/api/services/\(kind)/\(once ? "turn_on" : "toggle")", headers: h, method: "POST", send: ["entity_id": t.id]) }
            try? await Task.sleep(for: .seconds(1))
            reload()
        }
    }

    override func fill() {
        things = [Thing(id: "light.desk", name: "Desk lamp", state: "on", unit: "", kind: ""), Thing(id: "light.sofa", name: "Sofa", state: "off", unit: "", kind: ""), Thing(id: "light.kitchen", name: "Kitchen", state: "on", unit: "", kind: ""),
                  Thing(id: "switch.coffee", name: "Coffee machine", state: "off", unit: "", kind: ""), Thing(id: "sensor.in", name: "Living room", state: "21.4", unit: "°C", kind: "temperature"), Thing(id: "sensor.hum", name: "Humidity", state: "46", unit: "%", kind: "humidity")]
    }
}

private struct HomeTile: View {
    let feed: HomeFeed
    @Environment(\.unit) private var u

    var body: some View {
        Fed(feed: feed) { f in
            if f.things.isEmpty { Text("Nothing with these names in Home Assistant.").font(.system(size: 13 * u)).foregroundStyle(.quiet).frame(maxWidth: .infinity, maxHeight: .infinity) } else {
                GeometryReader { g in
                    let gap = 10 * u, across = max(1, Int((g.size.width + gap) / (128 * u))), w = (g.size.width - gap * CGFloat(across - 1)) / CGFloat(across)
                    let down = max(1, Int((g.size.height + gap) / (86 * u))), h = (g.size.height - gap * CGFloat(down - 1)) / CGFloat(down)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: gap), count: across), spacing: gap) {
                        ForEach(f.things.prefix(across * down)) { t in
                            if t.switches { Button { f.press(t) } label: { Face(thing: t).frame(height: h) }.buttonStyle(PressScale()) } else { Face(thing: t).frame(height: h) }
                        }
                    }
                }
            }
        }
        .card(12)
    }

    private struct Face: View {
        let thing: HomeFeed.Thing
        @Environment(\.unit) private var u
        var body: some View {
            let kind = thing.id.prefix { $0 != "." }, glow = kind == "light" ? Palette.yellow : Palette.green
            VStack(alignment: .leading, spacing: 1 * u) {
                if thing.switches {
                    Image(systemName: kind == "light" ? (thing.isOn ? "lightbulb.fill" : "lightbulb") : kind == "fan" ? "fan.fill" : kind == "scene" ? "sparkles" : "power").font(.system(size: 19 * u)).foregroundStyle(thing.isOn ? glow : .quiet)
                        .shadow(color: thing.isOn ? glow.opacity(0.9) : .clear, radius: 9 * u).contentTransition(.symbolEffect(.replace))
                } else {
                    Text(thing.state.capitalized + (thing.unit.isEmpty ? "" : thing.unit.hasPrefix("°") ? "°" : " " + thing.unit)).font(.numeral(28 * u)).lineLimit(1).minimumScaleFactor(0.5).frame(height: 22 * u)
                }
                Spacer(minLength: 0)
                Text(thing.name).font(.system(size: 13 * u, weight: .semibold)).lineLimit(1)
                Text(thing.switches ? (["scene", "script"].contains(String(kind)) ? "Start" : thing.isOn ? "On" : "Off") : thing.kind.capitalized).font(.system(size: 11 * u)).foregroundStyle(.quiet)
            }
            .padding(.horizontal, 11 * u).padding(.vertical, 7 * u).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 15 * u, style: .continuous).fill(thing.isOn ? glow.opacity(0.2) : .white.opacity(0.08)))
            .contentShape(Rectangle())
        }
    }
}
