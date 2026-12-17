// What's in a brokerage or exchange account. Every request here only signs in and reads: there's no
// code that could place an order, and the help in Settings asks for keys that can't. Capital.com is
// the one that hands out no such keys, and its help says so.
import CryptoKit
import Foundation
import SwiftUI

enum Broker: String, CaseIterable {
    case trading212, ibkr, capital, alpaca, coinbase, kraken, binance, bybit
    var service: Service { Service(rawValue: rawValue) ?? .trading212 }
    var page: String {
        switch self {
        case .trading212: "https://app.trading212.com"
        case .ibkr: "https://www.interactivebrokers.com/portal"
        case .capital: "https://capital.com/trading/platform"
        case .alpaca: "https://app.alpaca.markets"
        case .coinbase: "https://www.coinbase.com/home"
        case .kraken: "https://pro.kraken.com/app/portfolio"
        case .binance: "https://www.binance.com/en/my/dashboard"
        case .bybit: "https://www.bybit.com/user/assets/home/overview"
        }
    }
}

struct Holding: Identifiable, Equatable {
    let id: String, name: String
    var about = ""
    /// In the account's own money.
    let value: Double
    /// Per cent, since you bought it or since yesterday: the account's `span` says which.
    var change: Double?
}

struct Account: Equatable {
    var total = 0.0, money = "USD", cash = 0.0
    var change: Double?
    /// What `change` counts from: "today", "in all".
    var span = ""
    var holdings: [Holding] = []
    var past: [Double] = []
    /// When the figures are from, if not from now.
    var date: Date?

    var percent: Double? { change.flatMap { total - $0 > 0.005 ? $0 / (total - $0) * 100 : nil } }
}

final class PortfolioFeed: Feed {
    @Published private(set) var account = Account()
    /// `capital|demo` reads Capital.com's demo account with the same key.
    var broker: Broker { Broker(rawValue: key.components(separatedBy: "|")[0]) ?? .trading212 }
    var demo: Bool { key.hasSuffix("|demo") }
    /// Interactive Brokers makes one report a day.
    override var every: Double { broker == .ibkr ? 4 * 3600 : 60 }

    override func load() async throws {
        let a = try await Web.signedIn(broker.service) { try await ask() }
        if a != account { account = a }
    }
    override func forget() { super.forget(); account = Account(); pass = nil }

    /// Capital.com's pass for one sign-in. It's good until ten minutes after the last question, and only kept here.
    private var pass: (headers: [String: String], id: String)?

    private func capital() async throws -> Account {
        let s = Service.capital, all = Accounts.shared
        let base = "https://\(demo ? "demo-" : "")api-capital.backend-capital.com/api/v1/"
        func read(_ p: (headers: [String: String], id: String)) async throws -> Account {
            let a = Broker.capital(try await Web.json(base + "accounts", headers: p.headers), p.id), trades = try await Web.json(base + "positions", headers: p.headers)
            // Trades are in the money of their market.
            let other = trades["positions"].list.contains { ($0["position"]["currency"].string ?? a.money) != a.money }
            let rates = other ? try await Web.json("https://api.coinbase.com/v2/exchange-rates", ["currency": a.money])["data"]["rates"] : JSON(nil)
            return Broker.capital(a, trades, rates)
        }
        if let pass {
            do { return try await read(pass) } catch let e as Web.Status where e.code == 401 { self.pass = nil }
        }
        let send = try JSONSerialization.data(withJSONObject: ["identifier": try all.need(s, "login"), "password": try all.need(s)])
        let r: (data: Data, head: HTTPURLResponse?)
        do { r = try await Web.answer(base + "session", headers: ["X-CAP-API-KEY": try all.need(s, "key"), "Content-Type": "application/json"], method: "POST", body: send) } catch let e as Web.Status where e.code == 400 { throw Problem.refused(s) }
        guard let cst = r.head?.value(forHTTPHeaderField: "CST"), let token = r.head?.value(forHTTPHeaderField: "X-SECURITY-TOKEN") else { throw URLError(.cannotParseResponse) }
        let new = (headers: ["CST": cst, "X-SECURITY-TOKEN": token], id: JSON(try JSONSerialization.jsonObject(with: r.data))["currentAccountId"].string ?? "")
        pass = new
        return try await read(new)
    }

    private func ask() async throws -> Account {
        let s = broker.service, all = Accounts.shared
        switch broker {
        case .trading212:
            let h = ["Authorization": "Basic " + Data("\(try all.need(s, "key")):\(try all.need(s))".utf8).base64EncodedString()], base = "https://live.trading212.com/api/v0/equity/"
            return Broker.trading212(try await Web.json(base + "account/summary", headers: h), try await Web.json(base + "positions", headers: h))
        case .alpaca:
            let id = try all.need(s, "key"), h = ["APCA-API-KEY-ID": id, "APCA-API-SECRET-KEY": try all.need(s)], base = "https://\(id.hasPrefix("PK") ? "paper-" : "")api.alpaca.markets/v2/"
            return Broker.alpaca(try await Web.json(base + "account", headers: h), try await Web.json(base + "positions", headers: h), try? await Web.json(base + "account/portfolio/history", ["period": "1M", "timeframe": "1D"], headers: h))
        case .ibkr: return try await interactive()
        case .capital: return try await capital()
        case .coinbase:
            let name = try all.need(s, "key"), secret = try all.need(s), host = "api.coinbase.com", path = "/api/v3/brokerage/portfolios"
            func get(_ p: String) async throws -> JSON {
                guard let t = Sign.coinbase(key: name, secret: secret, request: "GET \(host)\(p)") else { throw Problem(text: "That isn't a Coinbase private key. Paste all of it, with its first and last line.", account: .coinbase) }
                return try await Web.json("https://" + host + p, headers: ["Authorization": "Bearer " + t])
            }
            let list = try await get(path)["portfolios"].list
            guard let id = (list.first { $0["type"].string == "DEFAULT" } ?? list.first)?["uuid"].string else { throw URLError(.cannotParseResponse) }
            return Broker.coinbase(try await get(path + "/" + id))
        case .kraken:
            let path = "/0/private/Balance", nonce = String(Int(Date().timeIntervalSince1970 * 1000)), body = "nonce=" + nonce
            guard let sign = Sign.kraken(path: path, nonce: nonce, body: body, secret: try all.need(s)) else { throw Problem.refused(.kraken) }
            let d = try await Web.data("https://api.kraken.com" + path, headers: ["API-Key": try all.need(s, "key"), "API-Sign": sign, "Content-Type": "application/x-www-form-urlencoded"], method: "POST", body: Data(body.utf8))
            let j = JSON(try JSONSerialization.jsonObject(with: d))
            if let e = j["error"][0].string { throw e.contains("Invalid") || e.contains("Permission") ? Problem.refused(.kraken) : URLError(.badServerResponse) as Error }
            return try await priced(Broker.kraken(j["result"]))
        case .binance:
            let q = "omitZeroBalances=true&timestamp=\(Int(Date().timeIntervalSince1970 * 1000))"
            let j: JSON
            do { j = try await Web.json("https://api.binance.com/api/v3/account?\(q)&signature=\(Sign.hex(q, try all.need(s)))", headers: ["X-MBX-APIKEY": try all.need(s, "key")]) } catch let e as Web.Status where e.code == 400 { throw Problem.refused(.binance) }
            return try await priced(Broker.binance(j))
        case .bybit:
            let t = String(Int(Date().timeIntervalSince1970 * 1000)), id = try all.need(s, "key"), q = "accountType=UNIFIED", window = "10000"
            let j = try await Web.json("https://api.bybit.com/v5/account/wallet-balance?" + q, headers: ["X-BAPI-API-KEY": id, "X-BAPI-TIMESTAMP": t, "X-BAPI-RECV-WINDOW": window, "X-BAPI-SIGN": Sign.hex(t + id + window + q, try all.need(s))])
            guard j["retCode"].int == 0 else { throw Problem.refused(.bybit) }
            return Broker.bybit(j)
        }
    }

    /// Exchanges say how many coins there are. CoinGecko says what they're worth.
    private func priced(_ coins: [String: Double]) async throws -> Account {
        let plain: Set<String> = ["USD", "USDT", "USDC", "USDG", "DAI", "FDUSD", "USDE"], names = coins.keys.filter { !plain.contains($0) }.sorted()
        var prices: [String: (price: Double, change: Double, name: String)] = [:]
        if !names.isEmpty {
            for c in try await Web.json("https://api.coingecko.com/api/v3/coins/markets", ["vs_currency": "usd", "symbols": names.prefix(50).map { $0.lowercased() }.joined(separator: ","), "include_tokens": "top"]).list {
                if let s = c["symbol"].string?.uppercased(), prices[s] == nil { prices[s] = (c["current_price"].number ?? 0, c["price_change_percentage_24h"].number ?? 0, c["name"].string ?? s) }
            }
            // Euros, pounds and whatever CoinGecko doesn't list.
            if names.contains(where: { prices[$0] == nil }), let r = try? await Web.json("https://api.coinbase.com/v2/exchange-rates", ["currency": "USD"]) {
                for n in names where prices[n] == nil { if let x = r["data"]["rates"][n].number, x > 0 { prices[n] = (1 / x, 0, n) } }
            }
        }
        return Broker.worth(coins, prices, plain)
    }

    private func interactive() async throws -> Account {
        let token = try Accounts.shared.need(.ibkr), id = try Accounts.shared.need(.ibkr, "query"), base = "https://ndcdyn.interactivebrokers.com/AccountManagement/FlexWebService/"
        let first = Tags.read(try await Web.data(base + "SendRequest", ["t": token, "q": id, "v": "3"]), []).head
        guard let code = first["ReferenceCode"] else { throw Broker.flexProblem(first) }
        // The report takes a few seconds to make.
        for wait in [4, 8, 15, 30] {
            try await Task.sleep(for: .seconds(wait))
            let d = try await Web.data(base + "GetStatement", ["t": token, "q": code, "v": "3"])
            if let a = Broker.interactive(d) { return a }
            let again = Tags.read(d, []).head
            guard ["1019", "1009", "1004", "1018"].contains(again["ErrorCode"] ?? "") else { throw Broker.flexProblem(again) }
        }
        throw URLError(.timedOut)
    }

    override func fill() {
        if broker == .capital, demo {
            let trades = [("BTCUSD", "Long 2×, Bitcoin", 4200.0, 12.6), ("TSLA", "Short 5×, Tesla", 2600, -8.3), ("OIL_CRUDE", "Long 10×, US Crude Oil", 1500, 4.1)]
            account = Account(total: 103_480, cash: 95_180, change: 3480, span: "in open trades", holdings: trades.map { Holding(id: $0.0, name: $0.0, about: $0.1, value: $0.2, change: $0.3) })
            return
        }
        if broker == .capital {
            let trades = [("GOLD", "Long 20×, Gold", 640.0, 18.2), ("US500", "Short 20×, US 500", 410, -6.4), ("NATURALGAS", "Long 10×, Natural Gas", 275, 9.1), ("EURUSD", "Long 30×, EUR/USD", 180, 3.7)]
            account = Account(total: 4820, cash: 3315, change: 121.9, span: "in open trades", holdings: trades.map { Holding(id: $0.0, name: $0.0, about: $0.1, value: $0.2, change: $0.3) })
            return
        }
        let names: [(String, String, Double, Double)] = broker == .coinbase || broker == .kraken || broker == .binance || broker == .bybit
            ? [("BTC", "Bitcoin", 9120, 2.3), ("ETH", "Ethereum", 4310, -1.1), ("SOL", "Solana", 1875, 4.8), ("ADA", "Cardano", 640, 0.9)]
            : [("HRBR", "Harbour Lines", 6240, 12.4), ("LAMP", "Lantern Works", 4880, 31.0), ("RAIL", "Night Rail", 3105, -4.2), ("ORCH", "Small Orchard", 1720, 8.1), ("SALT", "Salt & Co", 960, -11.5)]
        let total = names.map(\.2).reduce(0, +) + 1280
        account = Account(total: total, cash: 1280, change: total * 0.0134, span: "today", holdings: names.map { Holding(id: $0.0, name: $0.0, about: $0.1, value: $0.2, change: $0.3) }, past: wave(30, total * 0.95, total * 0.012, 4, rise: total * 0.05))
    }
}

/// Reading each one's answer.
extension Broker {
    static func trading212(_ s: JSON, _ p: JSON) -> Account {
        let i = s["investments"]
        return Account(total: s["totalValue"].number ?? 0, money: s["currency"].string ?? "GBP", cash: s["cash"]["availableToTrade"].number ?? 0, change: i["unrealizedProfitLoss"].number, span: "in all", holdings: sorted(p.list.compactMap { x in
            let w = x["walletImpact"]
            guard let t = x["instrument"]["ticker"].string, let v = w["currentValue"].number else { return nil }
            let cost = w["totalCost"].number ?? 0
            return Holding(id: t, name: String(t.prefix { $0 != "_" }), about: x["instrument"]["name"].string ?? "", value: v, change: cost > 0 ? (v / cost - 1) * 100 : nil)
        }))
    }
    /// The balance counts what open trades have won or lost so far.
    static func capital(_ j: JSON, _ id: String) -> Account {
        let all = j["accounts"].list, a = all.first { $0["accountId"].string == id } ?? all.first { $0["preferred"].bool == true } ?? all.first ?? JSON(nil), b = a["balance"]
        return Account(total: b["balance"].number ?? 0, money: a["currency"].string ?? "USD", cash: b["available"].number ?? 0, change: b["profitLoss"].number, span: "in open trades")
    }
    /// A trade there is far larger than the money in it. This shows the money: the margin.
    static func capital(_ a: Account, _ trades: JSON, _ rates: JSON) -> Account {
        var a = a
        a.holdings = sorted(trades["positions"].list.compactMap { x in
            let p = x["position"], m = x["market"]
            guard let id = p["dealId"].string, let epic = m["epic"].string, let size = p["size"].number, let level = p["level"].number else { return nil }
            let times = max(1, p["leverage"].number ?? 1), margin = abs(size * (p["contractSize"].number ?? 1) * level) / times
            let way = (p["direction"].string == "SELL" ? "Short" : "Long") + (times > 1 ? " \(times.formatted(.number.precision(.fractionLength(0...1))))×" : "")
            return Holding(id: id, name: epic, about: "\(way), \(m["instrumentName"].string ?? epic)", value: margin / (rates[p["currency"].string ?? ""].number ?? 1), change: p["upl"].number.flatMap { margin > 0 ? $0 / margin * 100 : nil })
        })
        return a
    }
    static func alpaca(_ a: JSON, _ p: JSON, _ h: JSON?) -> Account {
        let total = a["equity"].number ?? 0
        return Account(total: total, money: a["currency"].string ?? "USD", cash: a["cash"].number ?? 0, change: a["last_equity"].number.map { total - $0 }, span: "today", holdings: sorted(p.list.compactMap { x in
            guard let s = x["symbol"].string, let v = x["market_value"].number else { return nil }
            return Holding(id: s, name: s, value: v, change: x["change_today"].number.map { $0 * 100 })
        }), past: h?["equity"].list.compactMap(\.number).filter { $0 > 0 } ?? [])
    }
    static func coinbase(_ j: JSON) -> Account {
        let b = j["breakdown"], t = b["portfolio_balances"]["total_balance"], cash = b["portfolio_balances"]["total_cash_equivalent_balance"]["value"].number ?? 0
        return Account(total: t["value"].number ?? 0, money: t["currency"].string ?? "USD", cash: cash, span: "in all", holdings: sorted(b["spot_positions"].list.compactMap { x in
            guard x["is_cash"].bool != true, let a = x["asset"].string, let v = x["total_balance_fiat"].number, v >= 0.01 else { return nil }
            let cost = x["cost_basis"]["value"].number ?? 0
            return Holding(id: a, name: a, value: v, change: cost > 0 ? (v / cost - 1) * 100 : nil)
        }))
    }
    /// XXBT and XBT are Bitcoin, ZUSD is the dollar, ETH.S is ether at work.
    static func kraken(_ j: JSON) -> [String: Double] {
        let old: Set<String> = ["XETC", "XETH", "XLTC", "XMLN", "XREP", "XXBT", "XXDG", "XXLM", "XXMR", "XXRP", "XZEC", "ZAUD", "ZCAD", "ZEUR", "ZGBP", "ZJPY", "ZUSD"]
        var out: [String: Double] = [:]
        for (k, v) in j.fields {
            guard let n = v.number, n > 0 else { continue }
            var s = k.components(separatedBy: ".")[0]
            // The first coins Kraken had carry one letter more. Newer ones, such as ZETA, don't.
            if old.contains(s) { s.removeFirst() }
            s = ["XBT": "BTC", "XDG": "DOGE", "ETH2": "ETH"][s] ?? s
            out[s, default: 0] += n
        }
        return out
    }
    static func binance(_ j: JSON) -> [String: Double] {
        var out: [String: Double] = [:]
        for b in j["balances"].list {
            let n = (b["free"].number ?? 0) + (b["locked"].number ?? 0)
            guard n > 0, var s = b["asset"].string else { continue }
            // LDBTC is bitcoin in Simple Earn.
            if s.hasPrefix("LD"), s.count > 4 { s.removeFirst(2) }
            out[s, default: 0] += n
        }
        return out
    }
    static func worth(_ coins: [String: Double], _ prices: [String: (price: Double, change: Double, name: String)], _ plain: Set<String>) -> Account {
        let cash = coins.filter { plain.contains($0.key) }.values.reduce(0, +)
        let h = sorted(coins.compactMap { k, n in prices[k].flatMap { p in n * p.price >= 0.01 ? Holding(id: k, name: k, about: p.name == k ? "" : p.name, value: n * p.price, change: p.change) : nil } })
        let change = h.reduce(0) { s, x in s + x.value - x.value / (1 + max(-99, x.change ?? 0) / 100) }
        return Account(total: cash + h.map(\.value).reduce(0, +), cash: cash, change: h.isEmpty ? nil : change, span: "today", holdings: h)
    }
    static func bybit(_ j: JSON) -> Account {
        let a = j["result"]["list"][0]
        var cash = 0.0
        let h: [Holding] = a["coin"].list.compactMap { c in
            guard let s = c["coin"].string, let v = c["usdValue"].number, v >= 0.01 else { return nil }
            if ["USDT", "USDC", "USD"].contains(s) { cash += v; return nil }
            return Holding(id: s, name: s, value: v)
        }
        return Account(total: a["totalEquity"].number ?? 0, cash: cash, holdings: sorted(h))
    }
    /// The report, or nothing if it isn't ready.
    static func interactive(_ d: Data) -> Account? {
        let r = Tags.read(d, ["OpenPosition", "EquitySummaryByReportDateInBase"])
        guard r.head["FlexStatement@accountId"] != nil || !r.items.isEmpty else { return nil }
        let days = r.items.filter { $0.kind != "OpenPosition" }.compactMap { x -> (day: String, total: Double, cash: Double)? in
            guard let t = x.facts["total"].flatMap(Double.init) else { return nil }
            return (x.facts["reportDate"] ?? "", t, x.facts["cash"].flatMap(Double.init) ?? 0)
        }.sorted { $0.day < $1.day }
        let h: [Holding] = r.items.filter { $0.kind == "OpenPosition" && $0.facts["levelOfDetail"] != "LOT" }.enumerated().compactMap { i, x in
            let f = x.facts
            guard let s = f["symbol"], let v = f["positionValue"].flatMap(Double.init) else { return nil }
            let rate = f["fxRateToBase"].flatMap(Double.init) ?? 1, won = f["fifoPnlUnrealized"].flatMap(Double.init)
            return Holding(id: "\(s)\(i)", name: s, about: f["description"]?.capitalized ?? "", value: v * rate, change: won.flatMap { abs(v - $0) > 0.005 ? $0 / abs(v - $0) * 100 : nil })
        }
        let sum = h.map(\.value).reduce(0, +), last = days.last
        let c = r.head["FlexStatement@toDate"].flatMap { s -> Date? in let t = s.filter(\.isNumber); return t.count == 8 ? Dates.read("\(t.prefix(4))-\(t.dropFirst(4).prefix(2))-\(t.suffix(2))") : nil }
        return Account(total: last?.total ?? sum, money: r.head["AccountInformation@currency"] ?? "USD", cash: last?.cash ?? 0, change: days.count > 1 ? days[days.count - 1].total - days[days.count - 2].total : nil, span: "that day",
                       holdings: sorted(h), past: days.map(\.total), date: c)
    }
    static func flexProblem(_ h: [String: String]) -> Error {
        let code = h["ErrorCode"] ?? ""
        if ["1012", "1015", "1011", "1014", "1010", "1013"].contains(code) { return Problem(text: code == "1012" ? "The Flex token has run out. Make a new one in the Client Portal." : "Interactive Brokers didn't accept the Flex token or query ID. Check them in Settings.", account: .ibkr) }
        return URLError(.badServerResponse)
    }
    private static func sorted(_ h: [Holding]) -> [Holding] { h.sorted { abs($0.value) > abs($1.value) } }
}

/// The signatures exchanges want with every question.
enum Sign {
    static func hex(_ s: String, _ secret: String) -> String { HMAC<SHA256>.authenticationCode(for: Data(s.utf8), using: SymmetricKey(data: Data(secret.utf8))).map { String(format: "%02x", $0) }.joined() }

    static func kraken(path: String, nonce: String, body: String, secret: String) -> String? {
        guard let key = Data(base64Encoded: secret.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return Data(HMAC<SHA512>.authenticationCode(for: Data(path.utf8) + Data(SHA256.hash(data: Data((nonce + body).utf8))), using: SymmetricKey(data: key))).base64EncodedString()
    }

    /// A pass that's good for two minutes and one address, signed with either kind of key Coinbase hands out.
    static func coinbase(key: String, secret: String, request: String, now: Date = Date()) -> String? {
        func web(_ d: Data) -> String { d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
        // Pasting drops the line breaks, or leaves them as \n.
        let plain = secret.replacingOccurrences(of: "\\n", with: "").replacingOccurrences(of: #"-----[A-Z ]+-----"#, with: "", options: .regularExpression).filter { !$0.isWhitespace && $0 != "\"" }
        guard let raw = Data(base64Encoded: plain) else { return nil }
        let small = raw.count == 64 || raw.count == 32 ? try? Curve25519.Signing.PrivateKey(rawRepresentation: raw.prefix(32)) : nil
        let lines = stride(from: 0, to: plain.count, by: 64).map { String(plain.dropFirst($0).prefix(64)) }.joined(separator: "\n"), kind = secret.contains("EC PRIVATE") ? "EC PRIVATE KEY" : "PRIVATE KEY"
        let big = small == nil ? try? P256.Signing.PrivateKey(pemRepresentation: "-----BEGIN \(kind)-----\n\(lines)\n-----END \(kind)-----") : nil
        guard small != nil || big != nil else { return nil }
        let t = Int(now.timeIntervalSince1970), nonce = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        guard let head = try? JSONSerialization.data(withJSONObject: ["alg": small == nil ? "ES256" : "EdDSA", "kid": key, "nonce": nonce, "typ": "JWT"], options: [.sortedKeys, .withoutEscapingSlashes]),
              let claims = try? JSONSerialization.data(withJSONObject: ["iss": "cdp", "sub": key, "nbf": t, "exp": t + 120, "uri": request] as [String: Any], options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        let text = web(head) + "." + web(claims)
        guard let signature = small.flatMap({ try? $0.signature(for: Data(text.utf8)) }) ?? big.flatMap({ try? $0.signature(for: Data(text.utf8)).rawRepresentation }) else { return nil }
        return text + "." + web(signature)
    }
}
