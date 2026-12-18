// The internet widgets, as you see them.
import AppKit
import SwiftUI

extension Catalog {
    private static let city = WidgetOption(id: "city", title: "City", form: .city)
    private static let money: [(value: String, title: String)] = RateFeed.all.map { code in
        let name = Locale(identifier: "en").localizedString(forCurrencyCode: code)
        return (value: code, title: name.map { code + ", " + $0 } ?? code)
    }

    static let webWidgets: [WidgetSpec] = [
        // Weather and sky
        WidgetSpec("hours", "Next 24 hours", "chart.xyaxis.line", .weather, "Temperature as a curve, rain as it falls", size: (5, 2), least: (4, 2), most: (10, 4), keywords: "forecast hourly rain",
                   options: [city], sources: { [$0.feeds.get(HoursFeed.self, $0.options["city"])] }) { HoursTile(feed: $0.feeds.get(HoursFeed.self, $0.options["city"])) },
        WidgetSpec("air", "Air quality", "aqi.medium", .weather, "The air outside, and what's in it", size: (3, 2), least: (3, 2), most: (6, 4), keywords: "pollution aqi uv pm2.5",
                   options: [city], sources: { [$0.feeds.get(AirFeed.self, $0.options["city"])] }) { AirTile(feed: $0.feeds.get(AirFeed.self, $0.options["city"])) },
        WidgetSpec("station", "Space station", "globe.americas.fill", .weather, "Where the International Space Station flies right now", size: (4, 2), least: (4, 2), most: (12, 6), keywords: "iss nasa map",
                   sources: { [$0.feeds.get(StationFeed.self)] }) { StationTile(feed: $0.feeds.get(StationFeed.self)) },
        WidgetSpec("quakes", "Earthquakes", "waveform.path.ecg.rectangle", .weather, "Every strong one of the past day, on a map", size: (4, 2), least: (4, 2), most: (12, 6), keywords: "usgs map",
                   sources: { [$0.feeds.get(QuakeFeed.self)] }) { QuakeTile(feed: $0.feeds.get(QuakeFeed.self)) },
        WidgetSpec("launch", "Rocket launches", "airplane.departure", .weather, "Counting down to the next rocket", size: (3, 3), least: (3, 2), most: (6, 6), keywords: "spacex nasa space",
                   sources: { [$0.feeds.get(LaunchFeed.self)] }) { LaunchTile(feed: $0.feeds.get(LaunchFeed.self)) },
        // Money
        WidgetSpec("crypto", "Crypto", "bitcoinsign.circle.fill", .money, "Prices and the past day, from CoinGecko", size: (3, 3), least: (3, 1), most: (6, 8), scales: false, keywords: "bitcoin ethereum coins",
                   options: [.text("coins", "Coins", "btc, eth, sol", usual: "btc, eth, sol, xrp", note: "Short names or full ones, separated by commas."), .choice("money", "In", [("usd", "Dollars"), ("eur", "Euros"), ("gbp", "Pounds"), ("jpy", "Yen"), ("chf", "Francs"), ("pln", "Złoty")])],
                   sources: { [$0.feeds.get(CoinFeed.self, coinKey($0.options))] }) { CryptoTile(feed: $0.feeds.get(CoinFeed.self, coinKey($0.options)), money: $0.options["money"]) },
        WidgetSpec("rate", "Currency", "eurosign.arrow.circlepath", .money, "A rate, its past weeks, and any amount converted", size: (3, 2), least: (3, 2), most: (6, 4), keywords: "exchange euro dollar convert",
                   options: [.choice("from", "From", money, usual: "EUR"), .choice("to", "To", money, usual: "USD"), .text("amount", "Amount", "1", usual: "1")],
                   sources: { [$0.feeds.get(RateFeed.self, $0.options["from"] + "|" + $0.options["to"])] }) { c in
            RateTile(feed: c.feeds.get(RateFeed.self, c.options["from"] + "|" + c.options["to"]), amount: c.options["amount"], save: { c.change("amount", $0) }, swap: { let (a, b) = (c.options["from"], c.options["to"]); c.change("from", b); c.change("to", a) })
        },
        WidgetSpec("shares", "Shares", "chart.line.uptrend.xyaxis", .money, "Stocks and funds with their past month", size: (3, 3), least: (3, 1), most: (6, 8), scales: false, keywords: "stocks etf apple nasdaq twelve data",
                   options: [.text("symbols", "Symbols", "AAPL, MSFT", usual: "AAPL, MSFT, NVDA", note: "Up to eight, separated by commas.")], services: { _ in [.twelvedata] },
                   sources: { [$0.feeds.get(SharesFeed.self, $0.options.list("symbols").prefix(8).joined(separator: ","))] }) { SharesTile(feed: $0.feeds.get(SharesFeed.self, $0.options.list("symbols").prefix(8).joined(separator: ","))) },
        // News and web
        WidgetSpec("news", "News", "newspaper.fill", .news, "Headlines from a newspaper, Kagi News, or any RSS feed", size: (4, 4), least: (3, 2), most: (8, 10), scales: false, keywords: "rss bbc guardian new york times verge atom blog reddit kagi kite digest",
                   options: [.choice("from", "From", NewsFeed.known), .text("url", "Address", "https://example.com/feed.xml").only("from", "own"),
                             .choice("topic", "Topic", NewsFeed.kagiTopics).only("from", "kagi"),
                             .text("topics", "Topics", "Portugal, Linux, Texas", note: "Up to four, separated by commas. There are about 200: countries, cities, sports and more.").only("topic", "more")],
                   sources: { [$0.feeds.get(NewsFeed.self, NewsFeed.key($0.options))] }) { NewsTile(feed: $0.feeds.get(NewsFeed.self, NewsFeed.key($0.options))) },
        WidgetSpec("hackernews", "Hacker News", "flame.fill", .news, "What programmers talk about today", size: (4, 4), least: (3, 2), most: (8, 10), scales: false, keywords: "hn ycombinator tech",
                   options: [.choice("what", "Show", [("front_page", "Front page"), ("show_hn", "Show HN"), ("ask_hn", "Ask HN")])],
                   sources: { [$0.feeds.get(HackerNewsFeed.self, $0.options["what"])] }) { HackerTile(feed: $0.feeds.get(HackerNewsFeed.self, $0.options["what"])) },
        WidgetSpec("history", "On this day", "book.closed.fill", .news, "What happened on today's date, from Wikipedia", size: (4, 2), least: (3, 2), most: (8, 4), keywords: "wikipedia history",
                   options: [.choice("lang", "Language", [("en", "English"), ("de", "German"), ("fr", "French"), ("es", "Spanish"), ("pt", "Portuguese"), ("ru", "Russian"), ("ar", "Arabic"), ("sv", "Swedish"), ("bs", "Bosnian")])],
                   sources: { [$0.feeds.get(HistoryFeed.self, $0.options["lang"])] }) { HistoryTile(feed: $0.feeds.get(HistoryFeed.self, $0.options["lang"])) },
        WidgetSpec("picture", "Picture of the day", "photo.artframe", .fun, "A new photograph every day, from Wikimedia", size: (4, 3), least: (3, 2), most: (12, 10), shape: .cover, keywords: "wikipedia photo",
                   sources: { [$0.feeds.get(PictureFeed.self)] }) { PictureTile(feed: $0.feeds.get(PictureFeed.self)) },
        WidgetSpec("comic", "xkcd", "face.smiling", .fun, "The newest comic. Hover over it for the second joke", size: (4, 3), least: (3, 2), most: (12, 10), keywords: "comic",
                   sources: { [$0.feeds.get(ComicFeed.self)] }) { ComicTile(feed: $0.feeds.get(ComicFeed.self)) },
        WidgetSpec("pets", "Dogs and cats", "pawprint.fill", .fun, "Another one every minute. Click for the next", size: (3, 3), least: (2, 2), most: (8, 8), shape: .cover, keywords: "dog cat animals cute",
                   options: [.choice("who", "Show", [("both", "Both"), ("dog", "Dogs"), ("cat", "Cats")])], sources: { [$0.feeds.get(PetFeed.self, $0.options["who"])] }) { PetTile(feed: $0.feeds.get(PetFeed.self, $0.options["who"])) },
        WidgetSpec("bluesky", "Bluesky", "cloud.fill", .social, "Someone's followers and newest post", size: (3, 2), least: (3, 2), most: (6, 4), keywords: "social twitter followers",
                   options: [.text("who", "Handle", "name.bsky.social")], sources: { [$0.feeds.get(BlueskyFeed.self, $0.options["who"])] }) { BlueskyTile(feed: $0.feeds.get(BlueskyFeed.self, $0.options["who"])) },
        // Games and sport
        WidgetSpec("scores", "Scores", "sportscourt.fill", .games, "Live matches in the league you follow", size: (4, 3), least: (3, 2), most: (6, 8), scales: false, keywords: "football soccer premier league champions nba nfl nhl espn basketball",
                   options: [.choice("league", "League", ScoresFeed.leagues), .text("team", "Only this team", "All of them")],
                   sources: { [$0.feeds.get(ScoresFeed.self, $0.options["league"])] }) { c in ScoresTile(feed: c.feeds.get(ScoresFeed.self, c.options["league"]), title: ScoresFeed.leagues.first { $0.value == c.options["league"] }?.title ?? "Scores", team: c.options["team"]) },
        WidgetSpec("racing", "Formula 1", "flag.checkered", .games, "The next race, and who leads", size: (4, 3), least: (3, 2), most: (6, 6), keywords: "f1 grand prix racing",
                   sources: { [$0.feeds.get(RacingFeed.self)] }) { RacingTile(feed: $0.feeds.get(RacingFeed.self)) },
        WidgetSpec("chess", "Chess", "crown.fill", .games, "Your ratings on chess.com or Lichess", size: (3, 2), least: (3, 2), most: (6, 4), keywords: "chess.com lichess",
                   options: [.choice("site", "On", [("chesscom", "chess.com"), ("lichess", "Lichess")]), .text("user", "User name")],
                   sources: { [$0.feeds.get(ChessFeed.self, $0.options["site"] + "|" + $0.options["user"])] }) { c in ChessTile(feed: c.feeds.get(ChessFeed.self, c.options["site"] + "|" + c.options["user"]), lichess: c.options["site"] == "lichess") },
        // Code
        WidgetSpec("status", "Is it down?", "checkmark.icloud.fill", .code, "Lights for the services you depend on", size: (3, 3), least: (2, 1), most: (6, 8), scales: false, keywords: "status github claude openai cloudflare discord",
                   options: [.text("sites", "Services", "GitHub, Claude", usual: "GitHub, Claude, Cloudflare, Discord, Figma", note: "These work: " + StatusFeed.known.map(\.name).joined(separator: ", ") + ".")],
                   sources: { [$0.feeds.get(StatusFeed.self, $0.options.list("sites").joined(separator: ","))] }) { StatusTile(feed: $0.feeds.get(StatusFeed.self, $0.options.list("sites").joined(separator: ","))) },
        WidgetSpec("repo", "Repository", "star.fill", .code, "A GitHub repository's stars, forks and issues", size: (3, 2), least: (2, 2), most: (6, 4), keywords: "github stars",
                   options: [.text("repo", "Repository", "owner/name")], sources: { [$0.feeds.get(RepoFeed.self, $0.options["repo"])] }) { RepoTile(feed: $0.feeds.get(RepoFeed.self, $0.options["repo"])) },
        WidgetSpec("npm", "npm downloads", "shippingbox.fill", .code, "A package's downloads, day by day", size: (3, 2), least: (3, 2), most: (6, 4), keywords: "package javascript",
                   options: [.text("package", "Package", "react", usual: "react")], sources: { [$0.feeds.get(PackageFeed.self, $0.options["package"])] }) { PackageTile(feed: $0.feeds.get(PackageFeed.self, $0.options["package"]), name: $0.options["package"]) },
    ]

    private static func coinKey(_ o: Options) -> String { o.list("coins").prefix(20).joined(separator: ",") + "|" + o["money"] }
}

// MARK: - Weather and sky

private struct HoursTile: View {
    let feed: HoursFeed
    @Environment(\.unit) private var u

    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: f.city, side: rain(f.hours))
                GeometryReader { g in HoursChart(hours: f.hours, size: g.size) }
            }
        }
        .card()
    }

    private func rain(_ h: [HoursFeed.Hour]) -> String {
        guard let first = h.first(where: { $0.rain > 0.5 }) else { return "Dry" }
        return first.id == 0 ? "Rain now" : "Rain around \(first.name):00"
    }
}

private struct HoursChart: View {
    let hours: [HoursFeed.Hour]
    let size: CGSize
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        let t = hours.map(\.temp), top = (t.max() ?? 1) + 1, bottom = (t.min() ?? 0) - 1
        // Room under the curve for the rain.
        let floor = bottom - (top - bottom) * 0.35
        let w = size.width / CGFloat(max(1, hours.count)), h = size.height - 20 * u
        ZStack(alignment: .topLeading) {
            ForEach(hours) { x in drop(x, w, h) }
            Spark(values: t, color: look.accent ?? Palette.yellow, low: floor, high: top).frame(width: w * CGFloat(max(1, hours.count - 1)), height: h).offset(x: w / 2)
            ForEach(hours.filter { $0.id % 4 == 0 }) { x in mark(x, at: (CGFloat(x.id) + 0.5) * w, y: h * CGFloat((top - x.temp) / (top - floor))) }
        }
    }

    private func drop(_ x: HoursFeed.Hour, _ w: CGFloat, _ h: CGFloat) -> some View {
        DrawnIn(delay: 0.1 + Double(x.id) * 0.03, time: 0.5) { k in
            RoundedRectangle(cornerRadius: 3 * u).fill(LinearGradient(colors: [Palette.blue.opacity(0.75), Palette.blue.opacity(0.15)], startPoint: .top, endPoint: .bottom))
                .frame(width: w * 0.62, height: max(0, h * 0.6 * x.rain * k))
        }
        .frame(width: w, height: h, alignment: .bottom).offset(x: CGFloat(x.id) * w)
    }

    @ViewBuilder private func mark(_ x: HoursFeed.Hour, at c: CGFloat, y: CGFloat) -> some View {
        VStack(spacing: 3 * u) {
            Image(systemName: x.sky.symbol(isDay: x.day)).symbolRenderingMode(.multicolor).font(.system(size: 14 * u))
            Text("\(Int(x.temp.rounded()))°").font(.system(size: 13 * u, weight: .semibold))
        }
        .shadow(color: .black.opacity(0.5), radius: 3 * u)
        .position(x: c, y: y < 44 * u ? y + 26 * u : y - 24 * u)
        Text(x.id == 0 ? "Now" : x.name).font(.system(size: 12 * u)).monospacedDigit().foregroundStyle(.quiet).position(x: c, y: size.height - 7 * u)
    }
}

private struct AirTile: View {
    let feed: AirFeed
    @Environment(\.unit) private var u

    var body: some View {
        Fed(feed: feed) { f in
            let (word, color) = AirFeed.word(f.index), at = min(1, f.index / 120)
            VStack(alignment: .leading, spacing: 0) {
                Heading(text: f.city, side: "UV \(Int(f.uv.rounded()))")
                Spacer(minLength: 4 * u)
                HStack(spacing: 16 * u) {
                    ZStack {
                        Arc(from: 0, to: 1).stroke(AngularGradient(colors: [Palette.teal, Palette.green, Palette.yellow, Palette.orange, Palette.red, Palette.violet], center: .center, startAngle: .degrees(135), endAngle: .degrees(405)), style: StrokeStyle(lineWidth: 8 * u, lineCap: .round))
                        DrawnIn(time: 1.2) { t in
                            GeometryReader { g in
                                let a = (135 + 270 * at * t) * .pi / 180, r = min(g.size.width, g.size.height) / 2
                                Circle().fill(.white).frame(width: 15 * u, height: 15 * u).overlay(Circle().fill(color).padding(3.5 * u)).shadow(radius: 3 * u).position(x: g.size.width / 2 + cos(a) * r, y: g.size.height / 2 + sin(a) * r)
                            }
                        }
                        VStack(spacing: -2 * u) {
                            Text("\(Int(f.index.rounded()))").font(.numeral(42 * u))
                            Text(word).font(.system(size: 12 * u, weight: .medium)).foregroundStyle(color)
                        }
                    }
                    .frame(width: 104 * u, height: 104 * u)
                    VStack(spacing: 7 * u) {
                        ForEach(f.parts, id: \.name) { p in
                            HStack {
                                Text(p.name).foregroundStyle(.quiet)
                                Spacer(minLength: 4 * u)
                                Text("\(Int(p.value.rounded()))").monospacedDigit()
                            }
                        }
                    }
                    .font(.system(size: 13 * u, weight: .medium)).help("Micrograms in a cubic metre")
                }
                Spacer(minLength: 0)
            }
        }
        .card()
    }
}

/// Three quarters of a circle, open at the bottom.
struct Arc: Shape {
    var from: Double, to: Double
    func path(in r: CGRect) -> Path {
        Path { $0.addArc(center: CGPoint(x: r.midX, y: r.midY), radius: min(r.width, r.height) / 2, startAngle: .degrees(135 + 270 * from), endAngle: .degrees(135 + 270 * to), clockwise: false) }
    }
}

private struct StationTile: View {
    let feed: StationFeed
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        Fed(feed: feed) { f in
            let color = look.accent ?? Palette.orange
            ZStack(alignment: .bottomLeading) {
                GeometryReader { g in
                    WorldMap()
                    Track(spots: f.path, size: g.size).stroke(color.opacity(0.55), style: StrokeStyle(lineWidth: 1.6 * u, lineCap: .round, dash: [2 * u, 5 * u]))
                    let p = WorldMap.point(lat: f.here.lat, lon: f.here.lon, in: g.size)
                    ZStack {
                        PulseRing(color: NSColor(color)).frame(width: 52 * u, height: 52 * u)
                        StationShape().fill(.white).frame(width: 30 * u, height: 16 * u).rotationEffect(.degrees(heading(f)))
                    }
                    .position(p).animation(.linear(duration: 10), value: f.here)
                }
                .padding(.horizontal, -8 * u)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 1 * u) {
                        Text("Space station").font(.system(size: 15 * u, weight: .semibold))
                        Text(f.light ? "In sunlight" : "In the earth's shadow").font(.system(size: 12 * u)).foregroundStyle(.quiet)
                    }
                    Spacer()
                    Text("\(Int(f.height.rounded())) km up, \((f.speed / 1000).formatted(.number.precision(.fractionLength(1)))) thousand km/h").font(.system(size: 12 * u)).monospacedDigit().foregroundStyle(.quiet)
                }
                .shadow(color: .black, radius: 4 * u)
            }
        }
        .card(18)
    }

    private func heading(_ f: StationFeed) -> Double {
        guard f.path.count > 1 else { return 0 }
        let a = f.path[0], b = f.path[1]
        return atan2(a.lat - b.lat, max(0.1, b.lon - a.lon)) * 180 / .pi * 0.8
    }
}

private struct Track: Shape {
    let spots: [StationFeed.Spot]
    let size: CGSize
    func path(in r: CGRect) -> Path {
        Path { p in
            var last: CGPoint?
            for s in spots {
                let q = WorldMap.point(lat: s.lat, lon: s.lon, in: size)
                // It leaves on the right and comes back on the left.
                if let l = last, abs(q.x - l.x) < size.width / 2 { p.addLine(to: q) } else { p.move(to: q) }
                last = q
            }
        }
    }
}

/// Two pairs of solar panels on a truss.
private struct StationShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addRect(CGRect(x: r.minX, y: r.midY - r.height * 0.05, width: r.width, height: r.height * 0.1))
            for x in [0.0, 0.17, 0.72, 0.89] { p.addRect(CGRect(x: r.minX + r.width * x, y: r.minY, width: r.width * 0.11, height: r.height)) }
            p.addRoundedRect(in: CGRect(x: r.minX + r.width * 0.42, y: r.minY + r.height * 0.2, width: r.width * 0.16, height: r.height * 0.6), cornerSize: CGSize(width: r.width * 0.05, height: r.width * 0.05))
        }
    }
}

private struct QuakeTile: View {
    let feed: QuakeFeed
    @State private var chosen: QuakeFeed.Quake?
    @Environment(\.unit) private var u

    var body: some View {
        Fed(feed: feed) { f in
            let big = f.quakes.max { $0.size < $1.size }, shown = chosen ?? big
            ZStack(alignment: .bottomLeading) {
                GeometryReader { g in
                    WorldMap()
                    ForEach(f.quakes) { q in
                        let d = CGFloat(pow(2, q.size - 4)) * 13 * u, c = q.size >= 6 ? Palette.red : q.size >= 5 ? Palette.orange : Palette.yellow
                        ZStack {
                            PulseRing(color: NSColor(c), time: 2 + Double(abs(q.id.hashValue % 10)) / 8)
                            Circle().fill(c).frame(width: 5 * u, height: 5 * u)
                        }
                        .frame(width: d, height: d).contentShape(Circle())
                        .onHover { chosen = $0 ? q : nil }
                        .onTapGesture { if !q.link.isEmpty { Apps.open(url: q.link) } }
                        .position(WorldMap.point(lat: q.lat, lon: q.lon, in: g.size))
                    }
                }
                .padding(.horizontal, -8 * u)
                if let q = shown {
                    HStack(alignment: .lastTextBaseline, spacing: 9 * u) {
                        Text(String(format: "%.1f", q.size)).font(.numeral(34 * u)).foregroundStyle(q.size >= 6 ? Palette.red : Palette.orange)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(q.place).font(.system(size: 13 * u, weight: .semibold)).lineLimit(1)
                            Text("\(Dates.ago(q.date)) ago" + (chosen == nil ? ", the strongest of \(f.quakes.count)" : "")).font(.system(size: 12 * u)).foregroundStyle(.quiet)
                        }
                    }
                    .shadow(color: .black, radius: 4 * u)
                } else {
                    Text("No strong earthquakes in the past day").font(.system(size: 13 * u, weight: .medium))
                }
            }
        }
        .card(18)
    }
}

private struct LaunchTile: View {
    let feed: LaunchFeed
    @Environment(\.unit) private var u
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        Fed(feed: feed) { f in
            if let l = f.launches.first {
                ZStack(alignment: .topTrailing) {
                    Particles(style: "stars", color: .white, speed: 0.6, size: 0.7).padding(-20 * u)
                    Looping(loop: "float", speed: 1.2) {
                        ZStack(alignment: .top) {
                            Particles(style: "sparks", color: NSColor(Palette.orange), speed: 1.6, size: 1.1).frame(width: 26 * u, height: 60 * u).rotationEffect(.degrees(180)).offset(y: 92 * u)
                            RocketShape().fill(LinearGradient(colors: [.white, Color(white: 0.62)], startPoint: .leading, endPoint: .trailing)).frame(width: 36 * u, height: 96 * u)
                            Circle().fill(Palette.blue).frame(width: 11 * u, height: 11 * u).overlay(Circle().stroke(Color(white: 0.4), lineWidth: 2 * u)).offset(y: 30 * u)
                        }
                        .frame(width: 70 * u, height: 170 * u, alignment: .top)
                    }
                    .frame(width: 70 * u, height: 170 * u).rotationEffect(.degrees(12)).offset(x: 4 * u, y: 8 * u)
                    VStack(alignment: .leading, spacing: 4 * u) {
                        Text(l.rocket).font(.system(size: 17 * u, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.trailing, 70 * u)
                        Text(l.payload).font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(2).padding(.trailing, 74 * u)
                        Spacer(minLength: 0)
                        TimelineView(.periodic(from: .now, by: l.sure ? 1 : 60)) { _ in
                            let s = l.date.timeIntervalSinceNow
                            VStack(alignment: .leading, spacing: 0) {
                                let text = l.sure ? Self.clock(s) : l.date.formatted(.dateTime.day().month(.abbreviated)), color = s < 600 && s > 0 && l.sure ? Palette.orange : Color.white
                                ViewThatFits(in: .horizontal) {
                                    RollingText(text: text, value: s, size: 46, color: color)
                                    RollingText(text: text, value: s, size: 32, color: color)
                                }
                                Text(s < 0 ? "Should be flying by now" : l.sure ? l.date.formatted(.dateTime.weekday(.wide).hour().minute()) : "No exact time yet").font(.system(size: 13 * u)).foregroundStyle(.quiet)
                            }
                        }
                        if f.launches.count > 1 { Text("Then \(f.launches[1].rocket), \(f.launches[1].date.formatted(.dateTime.day().month(.abbreviated)))").font(.system(size: 12 * u)).foregroundStyle(.white.opacity(0.5)).lineLimit(1).padding(.top, 6 * u) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .card()
    }

    static func clock(_ s: Double) -> String {
        let n = Int(abs(s)), sign = s < 0 ? "+" : ""
        return n >= 86400 ? "\(sign)\(n / 86400)d \(n / 3600 % 24)h \(n / 60 % 60)m" : String(format: "%@%d:%02d:%02d", sign, n / 3600, n / 60 % 60, n % 60)
    }
}

private struct RocketShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            let w = r.width, h = r.height
            p.move(to: CGPoint(x: w / 2, y: 0))
            p.addCurve(to: CGPoint(x: w * 0.78, y: h * 0.8), control1: CGPoint(x: w * 0.74, y: h * 0.12), control2: CGPoint(x: w * 0.82, y: h * 0.45))
            p.addLine(to: CGPoint(x: w * 0.22, y: h * 0.8))
            p.addCurve(to: CGPoint(x: w / 2, y: 0), control1: CGPoint(x: w * 0.18, y: h * 0.45), control2: CGPoint(x: w * 0.26, y: h * 0.12))
            p.closeSubpath()
            for s in [1.0, -1.0] {
                let x = { (v: CGFloat) in w / 2 + (v - w / 2) * s }
                p.addLines([CGPoint(x: x(w * 0.78), y: h * 0.55), CGPoint(x: x(w), y: h * 0.82), CGPoint(x: x(w), y: h * 0.95), CGPoint(x: x(w * 0.76), y: h * 0.82)])
                p.closeSubpath()
            }
            p.addRect(CGRect(x: w * 0.34, y: h * 0.81, width: w * 0.32, height: h * 0.06))
        }
    }
}

// MARK: - Money

extension Double {
    /// Few digits when it's large, more when it's tiny.
    /// An amount of money someone has: dollars and cents, also when it's very little.
    func sum(_ code: String) -> String {
        formatted(.currency(code: code.uppercased()).presentation(.narrow).precision(.fractionLength(abs(self) >= 10000 ? 0 : 2)))
    }
    /// What one of something costs, with more digits for the cheapest coins.
    func price(_ code: String) -> String {
        formatted(.currency(code: code.uppercased()).presentation(.narrow).precision(.fractionLength(abs(self) >= 10000 ? 0 : abs(self) >= 1 || self == 0 ? 2 : abs(self) >= 0.01 ? 4 : 8)))
    }
}

/// A name, its curve and its price.
struct PriceRow: View {
    let name: String, about: String, price: String, change: Double, past: [Double]
    var image: String?
    @Environment(\.unit) private var u

    var body: some View {
        let color = change >= 0 ? Palette.green : Palette.red
        HStack(spacing: 10 * u) {
            if let image { WebPicture(url: image, fill: false) { Circle().fill(.white.opacity(0.1)) }.frame(width: 26 * u, height: 26 * u).clipShape(Circle()) }
            VStack(alignment: .leading, spacing: 1 * u) {
                Text(name).font(.system(size: 14 * u, weight: .bold)).lineLimit(1)
                if !about.isEmpty { Text(about).font(.system(size: 11 * u)).foregroundStyle(.quiet).lineLimit(1) }
            }
            .frame(width: 62 * u, alignment: .leading)
            Spark(values: past, color: color, width: 1.8).frame(height: 28 * u).frame(maxWidth: .infinity)
            VStack(alignment: .trailing, spacing: 1 * u) {
                Text(price).font(.system(size: 14 * u, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).contentTransition(.numericText())
                Text(change.signedPercent).font(.system(size: 12 * u, weight: .medium)).monospacedDigit().foregroundStyle(color)
            }
            .frame(width: 82 * u, alignment: .trailing)
        }
        .frame(height: 42 * u)
        .accessibilityElement(children: .combine)
    }
}

/// As many rows as fit, spread over the height.
struct Rows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let height: CGFloat
    var gap: CGFloat = 8
    @ViewBuilder let row: (Item) -> Row
    @Environment(\.unit) private var u
    var body: some View {
        GeometryReader { g in
            let n = max(1, Int((g.size.height + gap * u) / ((height + gap) * u)))
            VStack(spacing: gap * u) { ForEach(Array(items.prefix(n))) { row($0) } }.frame(maxWidth: .infinity)
        }
        .clipped()
    }
}

private struct CryptoTile: View {
    let feed: CoinFeed
    let money: String
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            Rows(items: f.coins, height: 42, gap: 10) { c in
                PriceRow(name: c.symbol, about: c.name, price: c.price.price(money), change: c.change, past: c.past, image: c.image)
                    .contentShape(Rectangle()).onTapGesture { Apps.open(url: "https://www.coingecko.com/en/coins/" + c.id) }.help("Open \(c.name) on CoinGecko")
            }
        }
        .card(18)
    }
}

private struct SharesTile: View {
    let feed: SharesFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            Rows(items: f.shares, height: 42, gap: 10) { c in PriceRow(name: c.id, about: "", price: c.price.price(c.currency), change: c.change, past: c.past) }
        }
        .card(18)
    }
}

private struct RateTile: View {
    @ObservedObject var feed: RateFeed
    let amount: String
    let save: (String) -> Void, swap: () -> Void
    @State private var text = ""
    @State private var turned = 0.0
    @FocusState private var writing: Bool
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        let n = Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0, color = look.accent ?? Palette.green
        Fed(feed: feed) { f in
            ZStack(alignment: .bottom) {
                Spark(values: f.past, color: color, dot: true).frame(height: 52 * u).padding(.horizontal, -20 * u).padding(.trailing, 14 * u).opacity(0.9)
                VStack(alignment: .leading, spacing: 4 * u) {
                    HStack(spacing: 8 * u) {
                        TextField("1", text: $text).textFieldStyle(.plain).focused($writing).font(.system(size: 17 * u, weight: .medium)).fixedSize().frame(minWidth: 16 * u, alignment: .leading)
                            .onExitCommand { if writing { writing = false } else { Board.shared.close() } }.onSubmit { writing = false }.help("Type an amount")
                        Text(f.from).font(.system(size: 17 * u, weight: .semibold)).foregroundStyle(.quiet)
                        Spacer()
                        Button { withAnimation(.spring(duration: 0.4)) { turned += 180 }; swap() } label: { Image(systemName: "arrow.up.arrow.down").font(.system(size: 14 * u, weight: .semibold)).rotationEffect(.degrees(turned)).frame(width: 30 * u, height: 30 * u).background(.white.opacity(0.14), in: Circle()) }
                            .buttonStyle(PressScale()).help("Swap them").accessibilityLabel("Swap the currencies")
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 7 * u) {
                        Text((n * f.rate).formatted(.number.precision(.fractionLength(n * f.rate >= 1000 ? 0 : n * f.rate >= 20 ? 2 : 4)))).font(.numeral(48 * u)).contentTransition(.numericText(value: n * f.rate)).animation(.snappy, value: n * f.rate).lineLimit(1).minimumScaleFactor(0.5)
                        Text(f.to).font(.system(size: 17 * u, weight: .semibold)).foregroundStyle(.quiet)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .onAppear { text = amount }
        .onChange(of: amount) { if !writing { text = amount } }
        .onChange(of: text) { if writing { save(text) } }
        .card()
    }
}

// MARK: - News

struct StoryRow: View {
    let story: Story
    let side: String
    var number: Int?
    var color = Color.white
    @State private var hover = false
    @Environment(\.unit) private var u

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10 * u) {
            if let number { Text("\(number)").font(.numeral(22 * u)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(color).frame(width: 36 * u, alignment: .trailing) }
            if let e = story.emoji { Text(e).font(.system(size: 17 * u)).frame(width: 26 * u).offset(y: 2 * u) }
            VStack(alignment: .leading, spacing: 2 * u) {
                Text(story.title).font(.system(size: 14 * u, weight: .medium)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if !side.isEmpty { Text(side).font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .frame(height: 50 * u, alignment: .topLeading)
        .padding(.horizontal, 8 * u).padding(.vertical, 4 * u).background(.white.opacity(hover ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 10 * u)).padding(.horizontal, -8 * u)
        .contentShape(Rectangle()).onHover { hover = $0 }
        .onTapGesture { if story.link.hasPrefix("http") { Apps.open(url: story.link) } }
        .contextMenu { if let t = story.talk { Button("Open the discussion") { Apps.open(url: t) } } }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isLink)
    }
}

private struct NewsTile: View {
    let feed: NewsFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            if f.topics != nil { Digest(feed: f) } else { paper(f) }
        }
        .card()
    }

    private func paper(_ f: NewsFeed) -> some View {
        VStack(alignment: .leading, spacing: 10 * u) {
            Text(f.title.isEmpty ? "News" : f.title).font(.system(size: 22 * u, weight: .bold, design: .serif)).lineLimit(1)
            Rectangle().fill(.white.opacity(0.25)).frame(height: 1)
            Rows(items: f.stories, height: 58, gap: 0) { s in StoryRow(story: s, side: s.date.map { Dates.ago($0) == "now" ? "Just now" : Dates.ago($0) + " ago" } ?? "") }
        }
    }
}

/// Kagi News: one story with its picture, the next ones under it or beside it. Every little while they move up by one.
private struct Digest: View {
    @ObservedObject var feed: NewsFeed
    @State private var at = 0
    @State private var over = false
    @Environment(\.unit) private var u
    @Environment(\.sample) private var sample
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * u) {
            HStack(alignment: .firstTextBaseline, spacing: 10 * u) {
                Text(feed.title).font(.system(size: 22 * u, weight: .bold, design: .serif)).lineLimit(1).fixedSize()
                    .contentShape(Rectangle()).onTapGesture { open(feed.page) }.help("Open Kagi News")
                Spacer(minLength: 0)
                Text(feed.about).font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(1)
            }
            GeometryReader { g in
                let w = g.size.width, h = g.size.height, beside = w > 1.6 * h && w > 500 * u && h > 120 * u
                if beside {
                    HStack(spacing: 18 * u) {
                        lead(w * 0.46, h)
                        rows(Int((h + 4 * u) / (58 * u)), from: 1, in: h)
                    }
                } else if h > 215 * u {
                    let n = max(1, Int((h - 10 * u - max(150 * u, min(w * 0.5, h * 0.5))) / (58 * u)))
                    VStack(spacing: 10 * u) {
                        lead(w, h - 10 * u - CGFloat(n) * 58 * u)
                        rows(n, from: 1, in: CGFloat(n) * 58 * u)
                    }
                } else { rows(max(1, Int(h / (58 * u))), from: 0, in: h) }
            }
            .clipped()
        }
        .onHover { over = $0 }
        .task(id: feed.stories.first?.id) {
            guard !sample else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(12))
                // Not while someone's reading, or about to click.
                if !Task.isCancelled, !over, feed.stories.count > 1 { withAnimation(calm ? .easeInOut(duration: 0.6) : .smooth(duration: 0.9)) { at += 1 } }
            }
        }
    }

    /// `n` of the stories after the one on top, starting over at the end.
    private func some(_ n: Int, from: Int) -> [Story] {
        let all = feed.stories
        return all.isEmpty ? [] : (0..<max(0, min(n, all.count - from))).map { all[(at + from + $0) % all.count] }
    }

    private func rows(_ n: Int, from: Int, in h: CGFloat) -> some View {
        VStack(spacing: n > 1 ? min(24 * u, max(0, h - CGFloat(n) * 58 * u) / CGFloat(n - 1)) : 0) {
            ForEach(some(n, from: from)) { s in
                StoryRow(story: s, side: side(s)).transition(calm ? .opacity : .asymmetric(insertion: .offset(y: 58 * u).combined(with: .opacity), removal: .offset(y: -58 * u).combined(with: .opacity)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func lead(_ w: CGFloat, _ h: CGFloat) -> some View {
        ZStack {
            ForEach(some(1, from: 0)) { s in
                Lead(story: s, side: side(s), size: CGSize(width: w, height: h)).transition(.opacity)
                    .onTapGesture { open(s.link) }
            }
        }
        .frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 14 * u, style: .continuous))
    }

    private func side(_ s: Story) -> String { [s.source, s.points.map { $0 == 1 ? "1 source" : "\($0) sources" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ") }
    private func open(_ url: String?) { if let url, url.hasPrefix("http"), !sample, !Demo.isOn { Apps.open(url: url) } }
}

/// The picture fills the box, and the headline stands on its dark end.
private struct Lead: View {
    let story: Story
    let side: String
    let size: CGSize
    @State private var hover = false
    @Environment(\.unit) private var u

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Looping(loop: "drift", speed: 0.8) {
                WebPicture(url: story.picture, most: 1000) {
                    let c = hue(story.title)
                    LinearGradient(colors: [c.mix(0.2), c.mix(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay(alignment: .topTrailing) { Text(story.emoji ?? "").font(.system(size: min(size.height * 0.42, 90 * u))).padding(size.height * 0.08) }
                }
                // From the top: that's where the faces are.
                .frame(width: size.width, height: size.height, alignment: .top).clipped()
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.05), location: 0.15), .init(color: .black.opacity(0.82), location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4 * u) {
                Text(story.title).font(.system(size: 18 * u, weight: .semibold)).lineLimit(3).minimumScaleFactor(0.8)
                if !side.isEmpty { Text(side).font(.system(size: 12 * u)).opacity(0.75).lineLimit(1) }
            }
            .shadow(color: .black.opacity(0.5), radius: 4 * u).padding(14 * u)
        }
        .frame(width: size.width, height: size.height).brightness(hover ? 0.06 : 0)
        .contentShape(Rectangle()).onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
        .help(story.about).accessibilityElement(children: .combine).accessibilityAddTraits(.isLink)
    }
}

private struct HackerTile: View {
    let feed: HackerNewsFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                HStack(spacing: 9 * u) {
                    Text("Y").font(.system(size: 15 * u, weight: .heavy)).frame(width: 24 * u, height: 24 * u).background(Color(red: 1, green: 0.4, blue: 0), in: RoundedRectangle(cornerRadius: 5 * u))
                    TileTitle(text: "Hacker News", help: "Open Hacker News") { Apps.open(url: "https://news.ycombinator.com") }
                }
                Rows(items: f.stories, height: 58, gap: 0) { s in
                    StoryRow(story: s, side: [s.source, s.comments.map { "\($0) comments" }].compactMap { $0 }.joined(separator: ", "), number: s.points, color: Color(red: 1, green: 0.56, blue: 0.25))
                }
            }
        }
        .card()
    }
}

private struct HistoryTile: View {
    let feed: HistoryFeed
    @State private var at = 0
    @Environment(\.unit) private var u

    var body: some View {
        Fed(feed: feed) { f in
            let e = f.events[min(f.events.count - 1, max(0, at % max(1, f.events.count)))], ago = Calendar.current.component(.year, from: Date()) - e.year
            HStack(alignment: .top, spacing: 16 * u) {
                VStack(alignment: .leading, spacing: 6 * u) {
                    HStack(alignment: .lastTextBaseline, spacing: 9 * u) {
                        Text(e.year < 0 ? "\(-e.year) BC" : String(e.year)).font(.numeral(54 * u)).contentTransition(.numericText(value: Double(e.year))).frame(height: 42 * u)
                        Text("\(ago) years ago").font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(1)
                    }
                    Text(e.text).font(.system(size: 15 * u, design: .serif)).lineLimit(5).minimumScaleFactor(0.8).id(e.id).transition(.push(from: .bottom).combined(with: .opacity))
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                if let i = e.image {
                    WebPicture(url: i) { RoundedRectangle(cornerRadius: 12 * u).fill(.white.opacity(0.08)) }.frame(width: 120 * u).frame(maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 12 * u, style: .continuous))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy(duration: 0.5)) { at += 1 } }
            .contextMenu { if let l = e.link { Button("Read about it") { Apps.open(url: l) } } }
            .help("Click for the next one")
            .task(id: f.events.count) {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(20))
                    if !Task.isCancelled { withAnimation(.snappy(duration: 0.6)) { at += 1 } }
                }
            }
        }
        .card()
    }
}

/// A picture from edge to edge, with its words at the bottom.
private struct Framed<Over: View>: View {
    let url: String?
    let sample: Bool
    @ViewBuilder let over: Over
    @Environment(\.unit) private var u
    @Environment(\.edge) private var edge
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottomLeading) {
                Looping(loop: "drift", speed: 0.8) {
                    WebPicture(url: url) {
                        if sample { LinearGradient(colors: [Color(red: 0.96, green: 0.65, blue: 0.4), Color(red: 0.45, green: 0.35, blue: 0.6), Color(red: 0.13, green: 0.16, blue: 0.3)], startPoint: .top, endPoint: .bottom) } else { Rectangle().fill(.black.opacity(0.36)) }
                    }
                    .frame(width: g.size.width, height: g.size.height).clipped()
                }
                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                over.padding(18 * u)
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 26 * edge, style: .continuous))
        }
        .foregroundStyle(.white)
    }
}

private struct PictureTile: View {
    @ObservedObject var feed: PictureFeed
    @Environment(\.unit) private var u
    var body: some View {
        if feed.loaded || feed.sample { picture } else { Late(feed: feed) { picture } }
    }
    private var picture: some View {
        Framed(url: feed.image, sample: feed.sample) {
            VStack(alignment: .leading, spacing: 3 * u) {
                Text(feed.caption).font(.system(size: 14 * u, weight: .semibold)).lineLimit(2)
                Text(feed.credit).font(.system(size: 11 * u)).opacity(0.75).lineLimit(1)
            }
        }
        .onTapGesture { if let p = feed.page { Apps.open(url: p) } }
        .help("Open it on Wikimedia Commons")
    }
}

/// Waits for a feed on glass, then shows something without a card of its own.
private struct Late<F: Feed, V: View>: View {
    @ObservedObject var feed: F
    @ViewBuilder let then: V
    var body: some View { if feed.loaded { then } else { Fed(feed: feed) { _ in EmptyView() }.card() } }
}

private struct PetTile: View {
    @ObservedObject var feed: PetFeed
    @Environment(\.unit) private var u
    var body: some View {
        Late(feed: feed) {
            Framed(url: feed.image, sample: feed.sample) { EmptyView() }
                .overlay { if feed.sample { Image(systemName: "pawprint.fill").font(.system(size: 70 * u)).foregroundStyle(.white.opacity(0.85)) } }
                .onTapGesture { feed.reload() }
                .help("Click for another one")
        }
    }
}

private struct ComicTile: View {
    let feed: ComicFeed
    @State private var over = false
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: f.title, help: "Open xkcd.com") { Apps.open(url: "https://xkcd.com") }
                ZStack {
                    WebPicture(url: f.image, fill: false, ink: true) { if f.sample { Strip() } else { Waiting() } }.opacity(over ? 0.15 : 1)
                    if over { Text(f.joke).font(.system(size: 14 * u)).multilineTextAlignment(.center).minimumScaleFactor(0.6).padding(8 * u).transition(.opacity) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                .onHover { h in withAnimation(.easeOut(duration: 0.25)) { over = h } }
            }
        }
        .card(18)
    }
}

/// Two people made of sticks, where the newest comic will be.
private struct Strip: View {
    var body: some View {
        Canvas { c, size in
            let k = min(size.width / 200, size.height / 110)
            c.translateBy(x: (size.width - 200 * k) / 2, y: (size.height - 110 * k) / 2)
            c.scaleBy(x: k, y: k)
            var p = Path()
            p.addRect(CGRect(x: 1, y: 1, width: 198, height: 108))
            for (x, way) in [(60.0, 1.0), (140.0, -1.0)] {
                p.addEllipse(in: CGRect(x: x - 9, y: 42, width: 18, height: 18))
                p.move(to: CGPoint(x: x, y: 60)); p.addLine(to: CGPoint(x: x, y: 84))
                p.move(to: CGPoint(x: x - 9, y: 102)); p.addLine(to: CGPoint(x: x, y: 84)); p.addLine(to: CGPoint(x: x + 9, y: 102))
                p.move(to: CGPoint(x: x - 10 * way, y: 78)); p.addLine(to: CGPoint(x: x, y: 66)); p.addLine(to: CGPoint(x: x + 14 * way, y: 62))
            }
            for (y, w) in [(16.0, 70.0), (24.0, 48.0)] { p.move(to: CGPoint(x: 24, y: y)); p.addLine(to: CGPoint(x: 24 + w, y: y)) }
            p.move(to: CGPoint(x: 128, y: 28)); p.addLine(to: CGPoint(x: 172, y: 28))
            p.move(to: CGPoint(x: 56, y: 31)); p.addLine(to: CGPoint(x: 59, y: 38))
            p.move(to: CGPoint(x: 146, y: 33)); p.addLine(to: CGPoint(x: 142, y: 39))
            c.stroke(p, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }
}

struct BlueskyTile: View {
    let feed: BlueskyFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 9 * u) {
                HStack(spacing: 11 * u) {
                    WebPicture(url: f.image) { Circle().fill(LinearGradient(colors: [Palette.blue, Palette.teal], startPoint: .top, endPoint: .bottom)).overlay(Text(f.name.prefix(1)).font(.system(size: 20 * u, weight: .bold))) }.frame(width: 44 * u, height: 44 * u).clipShape(Circle())
                    VStack(alignment: .leading, spacing: 0) {
                        Text(f.name).font(.system(size: 15 * u, weight: .semibold)).lineLimit(1)
                        Text("@" + f.handle).font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1)
                    }
                    Spacer(minLength: 4 * u)
                    VStack(alignment: .trailing, spacing: -2 * u) {
                        Text(Double(f.followers).short).font(.numeral(32 * u)).contentTransition(.numericText(value: Double(f.followers))).animation(.snappy, value: f.followers)
                        Text("followers").font(.system(size: 11 * u)).foregroundStyle(.quiet)
                    }
                }
                if let p = f.last {
                    Text(p.text).font(.system(size: 13 * u)).lineLimit(3).opacity(0.9)
                    Spacer(minLength: 0)
                    HStack(spacing: 14 * u) {
                        Label(Double(p.likes).short, systemImage: "heart.fill").foregroundStyle(Palette.pink)
                        Label(Double(p.reposts).short, systemImage: "arrow.2.squarepath").foregroundStyle(Palette.green)
                        Label(Double(p.replies).short, systemImage: "bubble.fill").foregroundStyle(.quiet)
                    }
                    .font(.system(size: 12 * u, weight: .medium))
                }
            }
            .contentShape(Rectangle()).onTapGesture { if !f.sample { Apps.open(url: f.page) } }
        }
        .card(18)
    }
}

// MARK: - Games and sport

private struct ScoresTile: View {
    let feed: ScoresFeed
    let title: String, team: String
    @Environment(\.unit) private var u

    var body: some View {
        Fed(feed: feed) { f in
            let t = team.trimmingCharacters(in: .whitespaces).lowercased()
            let games = t.isEmpty ? f.games : f.games.filter { [$0.home.name, $0.home.short, $0.away.name, $0.away.short].contains { $0.lowercased().contains(t) } }
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: title)
                if games.isEmpty { Text("No matches right now").font(.system(size: 14 * u)).foregroundStyle(.quiet).frame(maxWidth: .infinity, maxHeight: .infinity) } else {
                    Rows(items: games, height: 50, gap: 8) { GameRow(game: $0) }
                }
            }
        }
        .card(18)
    }
}

private struct GameRow: View {
    let game: ScoresFeed.Game
    @Environment(\.unit) private var u
    var body: some View {
        let live = game.state == "in"
        HStack(spacing: 4 * u) {
            side(game.home, right: false)
            VStack(spacing: 1 * u) {
                if game.state == "pre" { Text(game.date.formatted(date: .omitted, time: .shortened)).font(.system(size: 14 * u, weight: .semibold)).monospacedDigit() } else {
                    Text("\(game.home.score) : \(game.away.score)").font(.numeral(28 * u)).contentTransition(.numericText()).animation(.snappy, value: game.home.score + game.away.score).frame(height: 24 * u)
                }
                HStack(spacing: 4 * u) {
                    if live { Looping(loop: "blink", speed: 1) { Circle().fill(Palette.red) }.frame(width: 6 * u, height: 6 * u) }
                    Text(game.state == "pre" ? (Calendar.current.isDateInToday(game.date) ? "Today" : game.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) : game.detail).lineLimit(1)
                }
                .font(.system(size: 11 * u, weight: .medium)).foregroundStyle(live ? Palette.red : .quiet)
            }
            .frame(width: 84 * u)
            side(game.away, right: true)
        }
        .padding(.horizontal, 8 * u).frame(height: 50 * u)
        .background(LinearGradient(colors: [game.home.color.opacity(0.4), .clear, game.away.color.opacity(0.4)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 13 * u, style: .continuous))
        .contentShape(Rectangle()).onTapGesture { if let l = game.link { Apps.open(url: l) } }
        .accessibilityElement(children: .combine)
    }

    private func side(_ s: ScoresFeed.Side, right: Bool) -> some View {
        HStack(spacing: 6 * u) {
            if right { name(s); Spacer(minLength: 0) }
            WebPicture(url: s.logo, fill: false) { Circle().fill(s.color).overlay(Text(s.short.prefix(1)).font(.system(size: 13 * u, weight: .bold))) }.frame(width: 28 * u, height: 28 * u)
            if !right { Spacer(minLength: 0); name(s) }
        }
        .environment(\.layoutDirection, .leftToRight).frame(maxWidth: .infinity)
    }
    /// The three letters from the scoreboard when the whole name has no room.
    private func name(_ s: ScoresFeed.Side) -> some View {
        ViewThatFits(in: .horizontal) {
            Text(s.name).fixedSize()
            Text(s.short).fixedSize()
        }
        .font(.system(size: 13 * u, weight: s.won ? .bold : .medium)).lineLimit(1)
    }
}

private struct RacingTile: View {
    let feed: RacingFeed
    @Environment(\.unit) private var u

    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 10 * u) {
                if let n = f.next {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2 * u) {
                            Text(n.name).font(.system(size: 17 * u, weight: .bold)).italic().lineLimit(1).minimumScaleFactor(0.7)
                            Text(n.track).font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1)
                        }
                        Spacer(minLength: 6 * u)
                        TimelineView(.everyMinute) { _ in
                            let h = Int(n.date.timeIntervalSinceNow / 3600)
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(h < 0 ? "Now" : h < 48 ? "\(h)h" : "\(h / 24)d").font(.numeral(34 * u)).foregroundStyle(Palette.red).frame(height: 27 * u)
                                Text(n.date.formatted(.dateTime.weekday(.abbreviated).hour().minute())).font(.system(size: 11 * u)).foregroundStyle(.quiet)
                            }
                        }
                    }
                } else if let d = f.drivers.first {
                    HStack(spacing: 10 * u) {
                        Looping(loop: "swing", speed: 0.8) { Image(systemName: "trophy.fill").font(.system(size: 26 * u)).foregroundStyle(Palette.yellow) }.frame(width: 36 * u, height: 36 * u)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(d.name) won \(f.season)").font(.system(size: 17 * u, weight: .bold)).italic().lineLimit(1)
                            Text("The next season's first race isn't set yet").font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1)
                        }
                    }
                }
                GeometryReader { g in
                    let n = max(1, Int(g.size.height / (25 * u))), most = max(1, f.drivers.first?.points ?? 1)
                    VStack(spacing: 5 * u) {
                        ForEach(Array(f.drivers.prefix(n).enumerated()), id: \.element.id) { i, d in
                            HStack(spacing: 8 * u) {
                                Text("\(i + 1)").font(.numeral(17 * u)).foregroundStyle(.quiet).frame(width: 14 * u)
                                Text(d.name).font(.system(size: 13 * u, weight: .semibold)).lineLimit(1).frame(width: 96 * u, alignment: .leading)
                                // Each car leaves the line at once and gets as far as its points.
                                GeometryReader { r in
                                    DrawnIn(delay: 0.1 * Double(i), time: 1) { t in
                                        Capsule().fill(LinearGradient(colors: [RacingFeed.color(d.team).opacity(0.15), RacingFeed.color(d.team)], startPoint: .leading, endPoint: .trailing)).frame(width: max(6 * u, r.size.width * d.points / most * t), height: 7 * u).frame(maxHeight: .infinity)
                                    }
                                }
                                Text("\(Int(d.points))").font(.system(size: 13 * u)).monospacedDigit().frame(width: 30 * u, alignment: .trailing)
                            }
                            .frame(height: 20 * u).help(d.team)
                        }
                    }
                }
                .clipped()
            }
        }
        .card(18)
    }
}

private struct ChessTile: View {
    let feed: ChessFeed
    let lichess: Bool
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            VStack(alignment: .leading, spacing: 0) {
                Heading(text: f.name, side: lichess ? "Lichess" : "chess.com", help: "Open the profile") { Apps.open(url: lichess ? "https://lichess.org/@/\(f.name)" : "https://www.chess.com/member/\(f.name)") }
                Spacer(minLength: 0)
                HStack(spacing: 8 * u) {
                    ForEach(f.forms) { x in
                        VStack(spacing: 5 * u) {
                            Image(systemName: x.id == "bullet" ? "bolt.fill" : x.id == "blitz" ? "flame.fill" : "timer").font(.system(size: 17 * u)).foregroundStyle(x.id == "bullet" ? Palette.yellow : x.id == "blitz" ? Palette.orange : Palette.green).frame(height: 20 * u)
                            Text(String(x.rating)).font(.numeral(38 * u)).contentTransition(.numericText(value: Double(x.rating))).frame(height: 30 * u)
                            if x.won + x.lost > 0 {
                                // Won, drawn and lost, as one bar.
                                GeometryReader { g in
                                    DrawnIn { t in
                                        HStack(spacing: 1 * u) {
                                            Rectangle().fill(.white).frame(width: g.size.width * CGFloat(x.won) / CGFloat(x.games) * t)
                                            Rectangle().fill(Color(white: 0.6)).frame(width: g.size.width * CGFloat(x.drawn) / CGFloat(x.games) * t)
                                            Rectangle().fill(Color(white: 0.15))
                                        }
                                    }
                                }
                                .frame(height: 6 * u).clipShape(Capsule()).help("\(x.won) won, \(x.drawn) drawn, \(x.lost) lost")
                                Text(x.best.map { "Best \($0)" } ?? "").font(.system(size: 11 * u)).foregroundStyle(.quiet)
                            } else {
                                let c = x.change ?? 0
                                Text(c == 0 ? "±0" : c > 0 ? "▲ \(c)" : "▼ \(-c)").font(.system(size: 13 * u, weight: .semibold)).foregroundStyle(c >= 0 ? Palette.green : Palette.red).help("Over the last twelve games")
                                Text("\(x.games) games").font(.system(size: 11 * u)).foregroundStyle(.quiet)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .card(18)
    }
}

// MARK: - Code

private struct StatusTile: View {
    let feed: StatusFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            let bad = f.sites.filter { $0.level != "none" && $0.level != "unknown" && $0.level != "maintenance" }
            ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 12 * u) {
                Heading(text: bad.isEmpty ? "All fine" : bad.count == 1 ? "\(bad[0].name) has trouble" : "\(bad.count) have trouble")
                Rows(items: f.sites.sorted { ($0.level == "none" ? 1 : 0) < ($1.level == "none" ? 1 : 0) }, height: 30, gap: 6) { s in
                    let c = s.level == "none" ? Palette.green : s.level == "minor" ? Palette.yellow : s.level == "unknown" || s.level == "maintenance" ? Color.gray : Palette.red
                    HStack(spacing: 11 * u) {
                        ZStack {
                            if s.level != "none", s.level != "unknown" { PulseRing(color: NSColor(c), time: 1.6).frame(width: 26 * u, height: 26 * u) }
                            Circle().fill(c).frame(width: 10 * u, height: 10 * u).shadow(color: c.opacity(0.9), radius: 5 * u)
                        }
                        .frame(width: 18 * u, height: 26 * u)
                        Text(s.name).font(.system(size: 14 * u, weight: .medium))
                        Spacer(minLength: 4 * u)
                        if s.level != "none" { Text(s.text).font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1) }
                    }
                    .frame(height: 30 * u).contentShape(Rectangle()).onTapGesture { if !s.link.isEmpty { Apps.open(url: s.link) } }
                    .accessibilityElement(children: .combine).accessibilityValue(s.text)
                }
                .frame(minHeight: 30 * u)
            }
            HStack(spacing: 10 * u) {
                Circle().fill(bad.isEmpty ? Palette.green : Palette.yellow).frame(width: 10 * u, height: 10 * u).shadow(color: (bad.isEmpty ? Palette.green : Palette.yellow).opacity(0.9), radius: 5 * u)
                Text(bad.isEmpty ? "All fine" : bad.map(\.name).joined(separator: ", ")).font(.system(size: 15 * u, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .card(18)
    }
}

private struct RepoTile: View {
    let feed: RepoFeed
    @State private var shown = 0
    @Environment(\.unit) private var u
    @Environment(\.edge) private var edge
    var body: some View {
        Fed(feed: feed) { f in
            ZStack {
                VStack(alignment: .leading, spacing: 4 * u) {
                    TileTitle(text: f.name, help: "Open it on GitHub") { if !f.sample { Apps.open(url: "https://github.com/" + f.name) } }.lineLimit(1).minimumScaleFactor(0.7)
                    Text(f.about).font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(2)
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 8 * u) {
                        Image(systemName: "star.fill").font(.system(size: 22 * u)).foregroundStyle(Palette.yellow)
                        Text(shown.formatted()).font(.numeral(46 * u)).contentTransition(.numericText(value: Double(shown))).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    HStack(spacing: 14 * u) {
                        Label(Double(f.forks).short, systemImage: "tuningfork")
                        Label(Double(f.issues).short, systemImage: "smallcircle.filled.circle")
                        Text(f.language)
                    }
                    .font(.system(size: 12 * u, weight: .medium)).foregroundStyle(.quiet).lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .padding(20 * u)
            .background(alignment: .topTrailing) {
                Looping(loop: "spin", speed: 0.18) { Corners(points: Corners.star).fill(Palette.yellow.opacity(0.16)) }.frame(width: 150 * u, height: 150 * u).offset(x: 46 * u, y: -46 * u)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26 * edge, style: .continuous))
            .onAppear { shown = f.sample ? f.stars : max(0, f.stars - min(40, f.stars / 10 + 1)); withAnimation(.snappy(duration: 1.2).delay(0.3)) { shown = f.stars } }
            .onChange(of: f.stars) { withAnimation(.snappy) { shown = f.stars } }
        }
        .card(0)
    }
}

private struct PackageTile: View {
    let feed: PackageFeed
    let name: String
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    var body: some View {
        Fed(feed: feed) { f in
            let week = f.days.suffix(7).reduce(0, +), before = f.days.dropLast(7).suffix(7).reduce(0, +), color = look.accent ?? Palette.red
            VStack(alignment: .leading, spacing: 6 * u) {
                Heading(text: name, side: "npm", help: "Open it on npm") { Apps.open(url: "https://www.npmjs.com/package/" + name) }
                HStack(alignment: .firstTextBaseline, spacing: 8 * u) {
                    Text(week.short).font(.numeral(40 * u)).frame(height: 32 * u)
                    Text("this week").font(.system(size: 13 * u)).foregroundStyle(.quiet)
                    Spacer()
                    if before > 0 { let c = (week / before - 1) * 100; Text(c.signedPercent).font(.system(size: 13 * u, weight: .semibold)).foregroundStyle(c >= 0 ? Palette.green : Palette.red) }
                }
                Bars(values: f.days, color: color)
            }
        }
        .card()
    }
}

/// Bars that grow one after another.
struct Bars: View {
    let values: [Double]
    let color: Color
    /// Which ones stand out. The last one, unless told otherwise.
    var strong: ((Int) -> Bool)?
    @Environment(\.unit) private var u
    var body: some View {
        GeometryReader { g in
            let most = max(values.max() ?? 1, 0.0001), gap = min(4 * u, g.size.width / CGFloat(max(1, values.count)) * 0.25)
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    DrawnIn(delay: 0.1 + 0.6 * Double(i) / Double(max(1, values.count)), time: 0.5) { t in
                        RoundedRectangle(cornerRadius: 2.5 * u).fill(color.opacity((strong?(i) ?? (i == values.count - 1)) ? 1 : 0.55)).frame(height: max(2 * u, g.size.height * v / most * t)).frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
        }
    }
}
