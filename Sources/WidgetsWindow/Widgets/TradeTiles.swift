// Accounts at brokers and exchanges, candles, the market as a map, and its mood. They only show:
// nothing here buys or sells.
import SwiftUI

extension Catalog {
    static let tradeWidgets: [WidgetSpec] = [
        .fed("portfolio", "Portfolio", "chart.pie.fill", .money, "What your account is worth, and what's in it. It only reads", size: (4, 4), least: (3, 2), most: (7, 9), readable: 1,
             keywords: "trading broker trading212 interactive brokers ibkr capital.com cfd forex alpaca coinbase kraken binance bybit stocks etf crypto shares",
             options: [.choice("from", "Account", Broker.allCases.map { ($0.rawValue, $0.service.title) }),
                       .choice("side", "Which one", [("live", "Live"), ("demo", "Demo")], note: "Also on the widget: click Live or Demo.").only("from", Broker.capital.rawValue),
                       .toggle("hide", "Hide the amounts")],
             services: { [Broker(rawValue: $0["from"])?.service ?? .trading212] }, PortfolioFeed.self, key: Self.portfolioKey) { f, c in
                 PortfolioTile(feed: f, hide: c.options.on("hide"), side: f.broker == .capital ? c.options["side"] : nil) { c.change("side", $0) }
             },
        .fed("candles", "Candles", "chart.bar.xaxis", .money, "A live candle chart of any coin", size: (5, 3), least: (3, 2), most: (12, 8), keywords: "trading candlestick chart bitcoin ethereum crypto price live",
             options: [.text("coin", "Coin", "BTC", usual: "BTC"), .choice("money", "Priced in", ["USD", "EUR", "GBP"].map { ($0, $0) }), .choice("step", "Each candle", [("60", "1 minute"), ("300", "5 minutes"), ("900", "15 minutes"), ("3600", "1 hour"), ("21600", "6 hours"), ("86400", "1 day")], usual: "3600")],
             CandleFeed.self, key: { $0["coin"].uppercased().trimmingCharacters(in: .whitespaces) + "-" + $0["money"] + "|" + $0["step"] }) { f, _ in CandleTile(feed: f) },
        .fed("marketmap", "Market map", "square.grid.3x1.below.line.grid.1x2.fill", .money, "The largest coins by size, green or red by their day", size: (5, 4), least: (3, 2), most: (12, 9), keywords: "crypto heatmap trading treemap coins",
             MapFeed.self) { f, _ in MapTile(feed: f) },
        .fed("mood", "Fear and greed", "gauge.with.needle.fill", .money, "How the crypto market feels, and the month before", size: (3, 3), least: (2, 2), most: (6, 6), keywords: "crypto bitcoin index sentiment trading",
             MoodFeed.self) { f, _ in MoodTile(feed: f) },
    ]

    /// One feed for each account: Capital.com's live and demo accounts are read apart.
    static func portfolioKey(_ o: Options) -> String { o["from"] + (o["from"] == Broker.capital.rawValue && o["side"] == "demo" ? "|demo" : "") }
}

// MARK: - Portfolio

private struct PortfolioTile: View {
    let feed: PortfolioFeed
    let hide: Bool
    /// "live" or "demo", for an account that has both.
    var side: String?
    var pick: (String) -> Void = { _ in }
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            let a = f.account, change = a.change ?? 0, c = abs(change) < 0.005 ? Color.quiet : change > 0 ? Palette.green : Palette.red
            GeometryReader { g in
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 8 * u) {
                        Heading(text: f.broker.service.title, side: a.date?.formatted(.dateTime.day().month()) ?? "", help: "Open \(f.broker.service.title)") { Apps.open(url: f.broker.page) }
                        if let side { Sides(side: side, pick: pick) }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 9 * u) {
                        if !hide { Text(a.total.sum(a.money)).font(.numeral(46 * u)).lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText(value: a.total)).animation(.snappy, value: a.total) }
                        if let p = a.percent { Text(p.signedPercent).font(hide ? .numeral(46 * u) : .system(size: 15 * u, weight: .semibold)).monospacedDigit().foregroundStyle(c) }
                    }
                    .frame(height: 44 * u).padding(.top, 8 * u)
                    if let d = a.change { Text((hide ? "" : (abs(d) < 0.005 ? "" : d > 0 ? "+" : "−") + abs(d).sum(a.money) + " ") + a.span).font(.system(size: 12.5 * u)).foregroundStyle(.quiet).lineLimit(1).padding(.top, 2 * u) }
                    // The curve comes after the first thing you hold, where there's room for both.
                    if a.past.count > 2, g.size.height > 200 * u { Spark(values: a.past, color: c, dot: true).frame(height: 42 * u).padding(.top, 9 * u) }
                    Shares(holdings: a.holdings, cash: a.cash).frame(height: 9 * u).padding(.top, 11 * u)
                    if a.holdings.isEmpty { Nothing(text: "Only cash here.") } else {
                        Rows(items: a.holdings, height: 34, gap: 4) { h in
                            HStack(spacing: 9 * u) {
                                Circle().fill(Shares.color(a.holdings.firstIndex(of: h) ?? 0)).frame(width: 8 * u, height: 8 * u)
                                Text(h.name).font(.system(size: 13.5 * u, weight: .bold)).lineLimit(1).fixedSize()
                                if g.size.width > 300 * u { Text(h.about).font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1) }
                                Spacer(minLength: 4 * u)
                                Text(hide ? (a.total > 0 ? (h.value / a.total).formatted(.percent.precision(.fractionLength(0))) : "") : h.value.sum(a.money)).font(.system(size: 13 * u)).monospacedDigit().lineLimit(1).fixedSize()
                                if let x = h.change { Text(x.signedPercent).font(.system(size: 12.5 * u, weight: .medium)).monospacedDigit().foregroundStyle(x >= 0 ? Palette.green : Palette.red).frame(width: 56 * u, alignment: .trailing) }
                            }
                            .frame(height: 34 * u)
                        }
                        .padding(.top, 7 * u)
                    }
                }
            }
        }
        .card()
    }

    /// Live or demo. Demo is orange, so it's never taken for real money.
    private struct Sides: View {
        let side: String, pick: (String) -> Void
        @Environment(\.unit) private var u
        @Environment(\.sample) private var sample
        @Namespace private var room
        @State private var hover: String?
        var body: some View {
            HStack(spacing: 0) {
                ForEach([("live", "Live"), ("demo", "Demo")], id: \.0) { v, t in
                    let on = side == v
                    Text(t).font(.system(size: 11.5 * u, weight: .semibold))
                        .foregroundStyle(.white.opacity(on ? 1 : hover == v ? 0.8 : 0.5))
                        .padding(.horizontal, 9 * u).padding(.vertical, 4 * u)
                        .background {
                            if on { Capsule().fill(v == "demo" ? Palette.orange.opacity(0.6) : .white.opacity(0.2)).matchedGeometryEffect(id: "on", in: room) }
                        }
                        .contentShape(Capsule())
                        .onHover { hover = $0 ? v : (hover == v ? nil : hover) }
                        .onTapGesture { if !sample, !on { withAnimation(.snappy(duration: 0.3)) { pick(v) } } }
                }
            }
            .padding(2 * u).background(.white.opacity(0.08), in: Capsule())
            .fixedSize()
            .help("Show the live or the demo account")
            .accessibilityElement(children: .ignore).accessibilityLabel("Account").accessibilityValue(side == "demo" ? "Demo" : "Live")
            .accessibilityAddTraits(.isButton).accessibilityAction { if !sample { pick(side == "demo" ? "live" : "demo") } }
        }
    }

    /// How the account is split, as one bar.
    private struct Shares: View {
        let holdings: [Holding], cash: Double
        @Environment(\.unit) private var u
        static func color(_ i: Int) -> Color { Palette.all[i % Palette.all.count] }
        var body: some View {
            let parts = holdings.prefix(12).enumerated().map { ($0.offset, max(0, $0.element.value)) }, sum = max(0.01, parts.map(\.1).reduce(0, +) + max(0, cash))
            GeometryReader { g in
                DrawnIn { t in
                    HStack(spacing: 1.5 * u) {
                        ForEach(parts, id: \.0) { i, v in Rectangle().fill(Self.color(i)).frame(width: max(1, (g.size.width - 18 * u) * v / sum * t)) }
                        Rectangle().fill(.white.opacity(0.22)).frame(maxWidth: .infinity).help("Cash")
                    }
                }
            }
            .clipShape(Capsule()).accessibilityHidden(true)
        }
    }
}

// MARK: - Candles

final class CandleFeed: Feed {
    struct Candle: Identifiable, Equatable { let id: Int, low: Double, high: Double, open: Double, close: Double; var up: Bool { close >= open } }
    @Published private(set) var candles: [Candle] = []
    var pair: String { key.components(separatedBy: "|")[0] }
    var money: String { pair.components(separatedBy: "-").last ?? "USD" }
    override var every: Double { 10 }
    override func load() async throws {
        guard pair.range(of: #"^[A-Z0-9]{2,12}-[A-Z]{3}$"#, options: .regularExpression) != nil else { throw Problem(text: "Put a coin like BTC in this widget's options.") }
        do {
            let next = Self.read(try await Web.json("https://api.exchange.coinbase.com/products/\(pair)/candles", ["granularity": key.components(separatedBy: "|").last ?? "3600"]))
            if next != candles { candles = next }
        } catch let e as Web.Status where e.code == 404 || e.code == 400 { throw Problem(text: "Coinbase has no market for \(pair.replacingOccurrences(of: "-", with: " in ")).") }
    }
    /// Newest first in the answer: time, low, high, open, close, volume.
    nonisolated static func read(_ j: JSON) -> [Candle] {
        j.list.prefix(120).compactMap { c in
            guard let t = c[0].int, let l = c[1].number, let h = c[2].number, let o = c[3].number, let x = c[4].number, h >= l else { return nil }
            return Candle(id: t, low: l, high: h, open: o, close: x)
        }.reversed()
    }
    override func fill() {
        let v = wave(91, 96000, 900, 6, rise: 3200)
        candles = (0..<90).map { i in let o = v[i], c = v[i + 1] + (i % 3 == 0 ? -220 : 140), s = 120 + Double(i * 37 % 260); return Candle(id: i, low: min(o, c) - s, high: max(o, c) + s * 0.8, open: o, close: c) }
    }
}

private struct CandleTile: View {
    let feed: CandleFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            GeometryReader { g in
                let all = Array(f.candles.suffix(max(8, Int((g.size.width - 62 * u) / (9 * u))))), last = all.last?.close ?? 0, first = all.first?.open ?? last, change = first > 0 ? (last / first - 1) * 100 : 0, c = change >= 0 ? Palette.green : Palette.red
                VStack(alignment: .leading, spacing: 8 * u) {
                    HStack(alignment: .firstTextBaseline, spacing: 10 * u) {
                        Text(f.pair.components(separatedBy: "-")[0]).font(.system(size: 17 * u, weight: .bold))
                        Text(last.price(f.money)).font(.numeral(32 * u)).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText(value: last)).animation(.snappy, value: last)
                        Spacer(minLength: 4 * u)
                        Text(change.signedPercent).font(.system(size: 14 * u, weight: .semibold)).monospacedDigit().foregroundStyle(c)
                    }
                    .frame(height: 30 * u)
                    DrawnIn(delay: 0.1, time: 1) { t in Chart(candles: all, money: f.money, t: t, u: u) }.clipped()
                }
            }
        }
        .card(16)
    }

    private struct Chart: View, Animatable {
        let candles: [CandleFeed.Candle], money: String
        var t: CGFloat
        let u: CGFloat
        var animatableData: CGFloat { get { t } set { t = newValue } }
        var body: some View {
            Canvas { g, s in
                guard let lo = candles.map(\.low).min(), let top = candles.map(\.high).max(), let last = candles.last else { return }
                let hi = top > lo ? top : lo + 1, w = s.width - 60 * u, step = w / CGFloat(candles.count), pad = 8 * u
                func y(_ v: Double) -> CGFloat { pad + (s.height - 2 * pad) * (1 - (v - lo) / (hi - lo)) }
                for i in 0...3 {
                    let v = lo + (hi - lo) * Double(i) / 3
                    g.stroke(Path { $0.move(to: CGPoint(x: 0, y: y(v))); $0.addLine(to: CGPoint(x: w, y: y(v))) }, with: .color(.white.opacity(0.08)), lineWidth: 1)
                    if abs(y(v) - y(last.close)) > 13 * u { g.draw(Text(v.short(of: hi)).font(.system(size: 10.5 * u)).foregroundStyle(.white.opacity(0.5)), at: CGPoint(x: s.width, y: y(v)), anchor: .trailing) }
                }
                for (i, c) in candles.enumerated() {
                    // They rise one after another, from the left.
                    let part = min(1, max(0, t * 1.6 - 0.6 * CGFloat(i) / CGFloat(candles.count)))
                    guard part > 0 else { continue }
                    let x = (CGFloat(i) + 0.5) * step, mid = (y(c.open) + y(c.close)) / 2, color = (c.up ? Palette.green : Palette.red).opacity(Double(part))
                    func grown(_ v: CGFloat) -> CGFloat { mid + (v - mid) * part }
                    g.stroke(Path { $0.move(to: CGPoint(x: x, y: grown(y(c.high)))); $0.addLine(to: CGPoint(x: x, y: grown(y(c.low)))) }, with: .color(color), lineWidth: max(1, 1.2 * u))
                    let a = grown(min(y(c.open), y(c.close))), b = grown(max(y(c.open), y(c.close)))
                    g.fill(Path(roundedRect: CGRect(x: x - step * 0.34, y: a, width: step * 0.68, height: max(1.5 * u, b - a)), cornerRadius: 1.2 * u), with: .color(color))
                }
                let at = y(last.close), color = last.up ? Palette.green : Palette.red
                g.stroke(Path { $0.move(to: CGPoint(x: 0, y: at)); $0.addLine(to: CGPoint(x: w, y: at)) }, with: .color(color.opacity(0.7 * Double(t))), style: StrokeStyle(lineWidth: 1, dash: [3 * u, 4 * u]))
                g.fill(Path(roundedRect: CGRect(x: w + 3 * u, y: at - 9 * u, width: 57 * u, height: 18 * u), cornerRadius: 5 * u), with: .color(color.opacity(Double(t))))
                g.draw(Text(last.close.short(of: hi)).font(.system(size: 10.5 * u, weight: .bold)).foregroundStyle(.black.opacity(Double(t))), at: CGPoint(x: w + 31.5 * u, y: at))
            }
            .accessibilityLabel("Candle chart, \(candles.count) candles")
        }
    }
}

private extension Double {
    /// As many digits as a price of this size needs on an axis.
    func short(of size: Double) -> String { formatted(.number.precision(.fractionLength(size >= 1000 ? 0 : size >= 1 ? 2 : 5)).grouping(size >= 100_000 ? .never : .automatic)) }
}

// MARK: - Market map

final class MapFeed: Feed {
    struct Coin: Identifiable, Equatable { let id: String, symbol: String, size: Double, price: Double, change: Double }
    @Published private(set) var coins: [Coin] = []
    override var every: Double { 180 }
    override func load() async throws {
        coins = Self.read(try await Web.json("https://api.coingecko.com/api/v3/coins/markets", ["vs_currency": "usd", "order": "market_cap_desc", "per_page": "40"]))
        if coins.isEmpty { throw URLError(.cannotParseResponse) }
    }
    /// Without the coins that are always worth a dollar.
    nonisolated static func read(_ j: JSON) -> [Coin] {
        j.list.compactMap { c in
            guard let id = c["id"].string, let s = c["symbol"].string, let m = c["market_cap"].number, m > 0, let p = c["current_price"].number else { return nil }
            let d = c["price_change_percentage_24h"].number ?? 0
            return abs(p - 1) < 0.02 && abs(d) < 0.3 || s.lowercased().contains("usd") ? nil : Coin(id: id, symbol: s.uppercased(), size: m, price: p, change: d)
        }.sorted { $0.size > $1.size }.prefix(24).map { $0 }
    }
    override func fill() {
        coins = [("BTC", 1900, 2.3), ("ETH", 424, -1.1), ("XRP", 135, 0.8), ("BNB", 98, 1.9), ("SOL", 89, 4.8), ("DOGE", 47, -3.6), ("ADA", 31, 0.4), ("TRX", 24, -0.2), ("AVAX", 17, 6.1), ("LINK", 15, -2.4), ("XLM", 12, 1.2), ("TON", 11, -5.3), ("LTC", 9, 0.1), ("DOT", 8, 2.9)]
            .map { Coin(id: $0.0, symbol: $0.0, size: pow($0.1, 1) * 1e9, price: 1, change: $0.2) }
    }
}

/// Splits a rectangle into tiles whose areas follow the values, as square as they can be. The values go from large to small.
func mosaic(_ values: [Double], in r: CGRect) -> [CGRect] {
    var out: [CGRect] = [], rest = r, i = 0
    var left = values.reduce(0, +)
    while i < values.count, left > 0, rest.width > 0, rest.height > 0 {
        let side = min(rest.width, rest.height), area = rest.width * rest.height / left
        func worst(_ n: Int) -> Double {
            let s = values[i..<n].reduce(0, +) * area, deep = s / side
            return values[i..<n].map { v in let long = v * area / deep; return max(long / deep, deep / long) }.max() ?? .infinity
        }
        var n = i + 1
        while n < values.count, worst(n + 1) <= worst(n) { n += 1 }
        let sum = values[i..<n].reduce(0, +), deep = sum * area / side
        var at = rest.width < rest.height ? rest.minX : rest.minY
        for v in values[i..<n] {
            let long = v * area / deep
            out.append(rest.width < rest.height ? CGRect(x: at, y: rest.minY, width: long, height: deep) : CGRect(x: rest.minX, y: at, width: deep, height: long))
            at += long
        }
        rest = rest.width < rest.height ? CGRect(x: rest.minX, y: rest.minY + deep, width: rest.width, height: rest.height - deep) : CGRect(x: rest.minX + deep, y: rest.minY, width: rest.width - deep, height: rest.height)
        left -= sum
        i = n
    }
    return out
}

private struct MapTile: View {
    let feed: MapFeed
    @State private var over: String?
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            GeometryReader { g in
                // Roots, or Bitcoin would leave no room for the others.
                let spots = mosaic(f.coins.map { pow($0.size, 0.62) }, in: CGRect(origin: .zero, size: g.size))
                ForEach(Array(zip(f.coins, spots).enumerated()), id: \.element.0.id) { i, x in
                    let (c, r) = x, strong = min(1, abs(c.change) / 6), size = min(r.width * 0.27, r.height * 0.36, 40 * u)
                    DrawnIn(delay: 0.03 * Double(i), time: 0.5) { t in
                        ZStack {
                            RoundedRectangle(cornerRadius: 7 * u, style: .continuous).fill((c.change >= 0 ? Palette.green : Palette.red).mix(0.62 - 0.42 * strong))
                            if size > 7 * u {
                                VStack(spacing: 0) {
                                    Text(c.symbol).font(.system(size: size, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5)
                                    if r.height > 34 * u { Text(c.change.signedPercent).font(.system(size: max(8.5 * u, size * 0.52), weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).opacity(0.9) }
                                }
                                .padding(.horizontal, 3 * u)
                            }
                        }
                        .scaleEffect(0.6 + 0.4 * t).opacity(t)
                    }
                    .brightness(over == c.id ? 0.1 : 0).frame(width: max(1, r.width - 3 * u), height: max(1, r.height - 3 * u)).offset(x: r.minX + 1.5 * u, y: r.minY + 1.5 * u)
                    .onHover { over = $0 ? c.id : nil }.onTapGesture { if !f.sample { Apps.open(url: "https://www.coingecko.com/en/coins/" + c.id) } }
                    .help("\(c.symbol): \(c.price.price("USD")), \(c.change.signedPercent) today").accessibilityElement(children: .combine)
                }
            }
        }
        .card(10)
    }
}

// MARK: - Fear and greed

final class MoodFeed: Feed {
    @Published private(set) var past: [Double] = []
    @Published private(set) var word = ""
    /// It changes once a day.
    override var every: Double { 3600 }
    override func load() async throws {
        read(try await Web.json("https://api.alternative.me/fng/", ["limit": "31"]))
        if past.isEmpty { throw URLError(.cannotParseResponse) }
    }
    func read(_ j: JSON) { past = j["data"].list.compactMap { $0["value"].number }.reversed(); word = j["data"][0]["value_classification"].string ?? "" }
    override func fill() { past = wave(31, 52, 13, 5, rise: 18); word = "Greed" }
}

private struct MoodTile: View {
    let feed: MoodFeed
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            let v = f.past.last ?? 50
            VStack(spacing: 6 * u) {
                GeometryReader { g in
                    let r = min(g.size.width / 2, g.size.height * 0.92) - 7 * u, c = CGPoint(x: g.size.width / 2, y: r + 9 * u)
                    DrawnIn(delay: 0.15, time: 1.3) { t in
                        ZStack {
                            ForEach(0..<25, id: \.self) { i in
                                let p = Double(i) / 24, on = p <= v / 100 * t + 0.001, a = Angle.degrees(180 + 180 * p).radians
                                Capsule().fill(Self.color(p)).opacity(on ? 1 : 0.2).frame(width: r * 0.2, height: 4.5 * u).rotationEffect(.radians(a)).position(x: c.x + cos(a) * r * 0.88, y: c.y + sin(a) * r * 0.88)
                            }
                            Capsule().fill(.white).frame(width: r * 0.62, height: 4 * u).offset(x: r * 0.31).rotationEffect(.degrees(180 + 180 * v / 100 * t)).position(c).shadow(color: .black.opacity(0.4), radius: 3 * u)
                            Circle().fill(.white).frame(width: 13 * u, height: 13 * u).position(c)
                        }
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8 * u) {
                    Text("\(Int(v))").font(.numeral(38 * u)).contentTransition(.numericText(value: v))
                    Text(f.word).font(.system(size: 15 * u, weight: .semibold)).foregroundStyle(Self.color(v / 100)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 4 * u)
                    Spark(values: f.past, color: Self.color(v / 100), low: 0, high: 100, width: 2, fill: false).frame(width: 62 * u, height: 24 * u).help("The last month")
                }
                .frame(height: 34 * u)
            }
            .contentShape(Rectangle()).onTapGesture { if !f.sample { Apps.open(url: "https://alternative.me/crypto/fear-and-greed-index/") } }
        }
        .card(16)
    }
    static func color(_ p: Double) -> Color { [Palette.red, Palette.orange, Palette.yellow, Palette.green.mix(-0.05), Palette.green][min(4, max(0, Int(p * 5)))] }
}
