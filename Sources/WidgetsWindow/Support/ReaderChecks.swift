#if DEBUG
// Answers in the form each service of version 2.1 describes, and proof that a widget wakes only what it shows.
import CryptoKit
import SwiftUI

@MainActor
enum ReaderChecks {
    static func run(_ ok: (String, Bool) -> Void) {
        func json(_ s: String) -> JSON { JSON(try? JSONSerialization.jsonObject(with: Data(s.utf8))) }
        let c = Calendar.current, now = Date(), today = c.startOfDay(for: now), name = Dates.day(today), iso = ISO8601DateFormatter()

        // Tasks
        let th = TaskFeed.things("a1\t2026-12-9\tBuy milk\nb2\t\tCall\tAna\nbroken\n")
        ok("things", th.count == 2 && th[0].due == Dates.read("2026-12-09") && th[1].title == "Call Ana" && th[1].due == nil)
        let of = TaskFeed.omnifocus(#"[{"id":"x","name":"Plan","due":1765843200,"flagged":true},{"id":"y","name":"Rest","due":null,"flagged":false}]"#)
        ok("omnifocus", of.count == 2 && of[0].priority == 5 && of[0].due != nil && of[1].due == nil)
        let ji = TaskFeed.jira(json(#"{"issues":[{"id":"1","key":"HA-7","fields":{"summary":"Fix","duedate":"2026-12-18","priority":{"name":"High"}}}]}"#), "https://x.atlassian.net")
        ok("jira", ji.first?.title == "HA-7 Fix" && ji.first?.priority == 5 && ji.first?.link == "https://x.atlassian.net/browse/HA-7")
        let gl = TaskFeed.gitlab(json(#"[{"id":5,"title":"MR","web_url":"u"}]"#), json(#"[{"id":5,"title":"Bug","due_date":"2026-12-20"}]"#))
        ok("gitlab tasks", gl.map(\.id) == ["pull5", "issue5"] && gl[1].due != nil)
        let nc = TaskFeed.NotionColumns(json(#"{"id":"db","properties":{"Name":{"type":"title"},"Due":{"type":"date"},"Priority":{"type":"select"},"State":{"type":"status","status":{"options":[{"id":"1","name":"To do"},{"id":"2","name":"Done"}],"groups":[{"option_ids":["1"]},{"option_ids":["2"]}]}}}}"#))
        ok("notion columns", nc?.title == "Name" && nc?.date == "Due" && nc?.done == "State" && nc?.finished == ["Done"])
        if let nc {
            let no = TaskFeed.notion(json(#"{"results":[{"id":"p","url":"u","properties":{"Name":{"title":[{"plain_text":"Write "},{"plain_text":"it"}]},"Due":{"date":{"start":"2026-12-18"}},"Priority":{"select":{"name":"High"}}}}]}"#), nc)
            ok("notion", no.first?.title == "Write it" && no.first?.priority == 5 && no.first?.allDay == true)
        }
        ok("notion address", TaskFeed.notionID("https://www.notion.so/me/Tasks-0123456789abcdef0123456789abcdef?v=1") == "0123456789abcdef0123456789abcdef" && TaskFeed.notionID("https://x.y") == nil)
        ok("a title can't become code", TaskFeed.quoted("a\"; evil(); \"").contains(#"\""#))

        // This Mac's apps
        let ma = MailFeed.read("3\n11\ttrue\t120\tAna\tm1\tHello\tthere\n12\tfalse\t60\tTeo\tm2\tHi\n", now: now)
        ok("mail", ma.unread == 3 && ma.letters.map(\.from) == ["Teo", "Ana"] && ma.letters[0].isNew && ma.letters[1].subject == "Hello there")
        let an = NotesFeed.apple("n1\t60\tSoup\tSoup two leeks\nn2\t5\tTrip\t\n", now: now)
        ok("notes", an.map(\.title) == ["Trip", "Soup"] && an[1].text == "two leeks")
        ok("notes from one minute keep their order", (0..<60).allSatisfy { NotesFeed.apple("a\t9\tOld\nb\t2\tNew\n", now: Date(timeIntervalSince1970: Double($0))).map(\.title) == ["New", "Old"] })
        ok("markdown", NotesFeed.preview("---\ntags: x\n---\n# Head\nSee [[Page|the page]] and [a link](http://x) **now**") == "Head See the page and a link now")
        ok("markdown to-dos", NotesFeed.todos("- [ ] One\n- [x] Two\n  * [ ] **Three**\n- [ ] ").map(\.text) == ["One", "Three"])

        // Kagi News
        let kg = json(#"{"timestamp":1797503324,"clusters":[{"cluster_number":1,"title":"Shell & peace","emoji":"🕊️","category":"Peace","unique_domains":52,"short_summary":"It fell [bbc.co.uk#1][a.com#2]. They said so [b.com#1].\n\nMore.","primary_image":{"url":"https://p/i.jpg"}},{"title":"No number","emoji":"","primary_image":null},{"cluster_number":3}]}"#)
        let issue = json(#"{"createdAt":"2026-12-17T12:00:11.178Z","dateSlug":"2026-12-17.1"}"#), ks = NewsFeed.stories(kg, "usa_|_texas", issue: issue)
        ok("kagi news", ks.count == 2 && ks[0].title == "Shell & peace" && ks[0].emoji == "🕊️" && ks[0].points == 52 && ks[0].picture == "https://p/i.jpg" && ks[0].about == "It fell. They said so.")
        ok("kagi news links", ks[0].link == "https://news.kagi.com/usa_%7C_texas/2026121711/story" && ks[1].link == "https://news.kagi.com/usa_%7C_texas" && ks[1].picture == nil && ks[1].emoji == nil)
        ok("kagi news links when it's another day's", NewsFeed.stories(kg, "world", issue: json(#"{"createdAt":"2026-12-18T12:00:11Z","dateSlug":"2026-12-18.1"}"#))[0].link == "https://news.kagi.com/world" && NewsFeed.stories(kg, "world", issue: JSON(nil))[0].link == "https://news.kagi.com/world" && NewsFeed.stories(JSON(nil), "x", issue: issue).isEmpty)
        let kt = [(name: "World", file: "world"), (name: "South Africa", file: "south_africa"), (name: "Africa", file: "africa"), (name: "USA | Texas", file: "usa_|_texas"), (name: "Linux & OSS", file: "linux_oss")]
        ok("kagi news topics", ["texas", "AFRICA", "linux", " world", "oss", "nowhere", ""].map { NewsFeed.topic($0, kt)?.file } == ["usa_|_texas", "africa", "linux_oss", "world", "linux_oss", nil, nil])
        let no = Catalog.spec("news")!.options
        func nk(_ o: [String: String]) -> String { NewsFeed.key(Options(o, no)) }
        ok("news keys", nk([:]) == NewsFeed.known[0].value && nk(["from": "own", "url": "a.b/c"]) == "a.b/c" && nk(["from": "kagi"]) == "kagi|World" && nk(["from": "kagi", "topic": "more", "topics": "a, b,c,d,e"]) == "kagi|a,b,c,d")
        func asked(_ o: [String: String]) -> [String] { no.filter { $0.asked(Options(o, no), among: no) }.map(\.id) }
        ok("topics are only asked for kagi news", asked(["topic": "more"]) == ["from"] && asked(["from": "kagi"]) == ["from", "topic"] && asked(["from": "kagi", "topic": "more"]) == ["from", "topic", "topics"])

        // Desk
        ok("sums", Sums.work("12,5 × 3") == 37.5 && Sums.work("(2+3)÷4") == 1.25 && Sums.work("2+") == nil && Sums.write(0.1 + 0.2) == "0.3" && Sums.work("1÷0") == nil)
        ok("water starts again each day", WaterTile.glasses("2026-12-16 4", today: "2026-12-16") == 4 && WaterTile.glasses("2026-12-15 4", today: "2026-12-16") == 0)
        let rings = Rings(hits: [.init(time: 10, x: 120, size: 13)])
        func high(_ x: CGFloat, _ t: Double) -> CGFloat { rings.at(t, width: 200, most: 17).height(x) }
        let across = stride(from: CGFloat(0), through: 200, by: 4)
        ok("water is calm before a drop and long after", across.allSatisfy { high($0, 9.9) == 0 && high($0, 10.01 + Rings.lasts) == 0 && abs(high($0, 9.98 + Rings.lasts)) < 0.1 })
        ok("a drop makes waves that run outwards", across.contains { abs(high($0, 10.1)) > 4 } && abs(high(30, 10.1)) < 0.5 && across.filter { $0 < 60 }.contains { abs(high($0, 10.8)) > 1.5 })
        ok("waves stay in the tank", stride(from: 10.0, to: 13.2, by: 0.04).allSatisfy { t in across.allSatisfy { abs(high($0, t)) <= 17 } })
        let tg = TogglFeed(key: "", sample: false)
        tg.read(json("[{\"start\":\"\(iso.string(from: today.addingTimeInterval(1)))\",\"duration\":600,\"project_name\":\"P\"},{\"start\":\"\(iso.string(from: now))\",\"duration\":-1,\"description\":\"Now\",\"project_name\":\"P\"}]"))
        ok("toggl", tg.week.last == 600 && tg.running?.what == "Now" && tg.projects.first?.seconds == 600)
        ok("anki", AnkiFeed.read(json(#"{"1":{"name":"A","new_count":1,"learn_count":2,"review_count":3},"2":{"name":"B","new_count":0,"learn_count":0,"review_count":0}}"#)).map(\.left) == [6])
        ok("quotes", QuoteFeed.zen(json(#"[{"q":"Hi ","a":"Ana"},{"q":"Too many requests","a":"zenquotes.io"}]"#)) == [.init(text: "Hi", by: "Ana")] && QuoteFeed.readwise(json(#"{"highlights":[{"text":"T","author":"A","title":"B"}]}"#)).first?.from == "B")

        // Books, films and shows
        ok("open library", BookFeed.read(json(#"{"reading_log_entries":[{"work":{"key":"/works/1","title":"T","author_names":["A"],"cover_id":12}}]}"#)).first?.cover == "https://covers.openlibrary.org/b/id/12-M.jpg")
        let fi = FilmFeed.read(Data(#"<rss><channel><title>x</title><item><title>A list</title><guid>l</guid></item><item><guid>g</guid><letterboxd:filmTitle>Salt</letterboxd:filmTitle><letterboxd:memberRating>4.5</letterboxd:memberRating><letterboxd:memberLike>Yes</letterboxd:memberLike><letterboxd:watchedDate>2026-12-01</letterboxd:watchedDate><description><![CDATA[<img src="https://a.b/p.jpg"/>]]></description></item></channel></rss>"#.utf8))
        ok("letterboxd", fi.count == 1 && fi[0].stars == 4.5 && fi[0].liked && fi[0].poster == "https://a.b/p.jpg")
        let px = WatchingFeed.plex(json(#"{"MediaContainer":{"Metadata":[{"ratingKey":"1","title":"Low water","grandparentTitle":"Ferry","parentIndex":2,"index":4,"duration":3600000,"viewOffset":1800000,"thumb":"/t"}]}}"#), "http://a", "T")
        ok("plex", px.first?.episode == "S2 E4, Low water" && px.first?.part == 0.5 && px.first?.left == 30 && px.first?.poster == "http://a/t?X-Plex-Token=T")
        ok("jellyfin", WatchingFeed.jellyfin(json(#"{"Items":[{"Id":"1","Name":"Salt","RunTimeTicks":36000000000,"UserData":{"PlayedPercentage":25}}]}"#), "http://a").first.map { $0.left == 45 && $0.episode.isEmpty } == true)
        ok("tvmaze", EpisodeFeed.read(json(#"{"id":1,"name":"N","status":"Running","_embedded":{"nextepisode":{"season":1,"number":8,"name":"Storm","airstamp":"2026-12-20T20:00:00+00:00"}}}"#)).map { $0.episode == "S1 E8, Storm" && $0.next != nil && !$0.ended } == true)
        ok("podcasts", PodcastFeed.read(json(#"{"results":[{"kind":"podcast"},{"kind":"podcast-episode","trackId":1,"trackName":"T","collectionName":"C","releaseDate":"2026-12-15T05:00:00Z","trackTimeMillis":1800000}]}"#)).map(\.minutes) == [30])

        // Social
        let yt = VideoFeed.read(Data(#"<feed xmlns:yt="y" xmlns:media="m"><title>Ch</title><entry><id>yt:video:abcdefghijk</id><yt:videoId>abcdefghijk</yt:videoId><title>One &amp; two</title><link rel="alternate" href="https://www.youtube.com/shorts/abcdefghijk"/><author><name>Ch</name></author><published>2026-12-15T10:00:00+00:00</published></entry></feed>"#.utf8))
        ok("youtube", yt.first?.title == "One & two" && yt.first?.channel == "Ch" && yt.first?.short == true)
        let tw = TwitchFeed(key: "", sample: false)
        tw.read(json("{\"data\":[{\"user_login\":\"b\",\"user_name\":\"B\",\"title\":\"T\",\"game_name\":\"G\",\"viewer_count\":7,\"started_at\":\"\(iso.string(from: today))\"}]}"), names: ["a", "b"])
        ok("twitch", tw.people.first?.name == "B" && tw.people.first?.viewers == 7 && tw.people.first?.since != nil)
        let mt = BlueskyFeed(key: "mastodon|@a@b.c", sample: false)
        mt.read(json(#"{"id":"1","username":"a","display_name":"","followers_count":9,"statuses_count":3,"url":"https://b.c/@a"}"#), server: "b.c")
        ok("mastodon", mt.name == "a@b.c" && mt.followers == 9 && mt.page == "https://b.c/@a")
        ok("lemmy", LemmyFeed.read(json(#"{"posts":[{"post":{"id":1,"name":"T","url":"https://www.a.b/x","ap_id":"https://l/1"},"counts":{"score":5,"comments":2}},{"post":{"id":2,"name":"N","nsfw":true}}]}"#)).map(\.source) == ["a.b"])
        let di = DiscordFeed(key: "", sample: false)
        di.read(json(#"{"name":"S","presence_count":4,"members":[{"id":"0","username":"a","status":"idle"},{"id":"1","username":"b","status":"online","channel_id":"9","game":{"name":"G"}}]}"#))
        ok("discord", di.online == 4 && di.members.map(\.name) == ["b", "a"] && di.members[0].voice && di.members[0].game == "G")
        let so = StackFeed(key: "", sample: false)
        so.read(json(#"{"items":[{"display_name":"A &amp; B","reputation":10,"reputation_change_week":-2,"badge_counts":{"gold":1,"silver":2,"bronze":3}}]}"#))
        ok("stack overflow", so.name == "A & B" && so.points == 10 && so.week == -2 && so.badges.bronze == 3)

        trading(ok, json)
        work(ok, json)
        travel(ok, json, now)

        // Withings
        let a = today.addingTimeInterval(-3600).timeIntervalSince1970, b = today.addingTimeInterval(6 * 3600).timeIntervalSince1970
        let wi = Health.withings(sleep: json("{\"series\":[{\"startdate\":\(Int(a)),\"enddate\":\(Int(b)),\"data\":{\"total_sleep_time\":21600,\"sleep_score\":80}}]}"), moved: json("{\"activities\":[{\"date\":\"\(name)\",\"steps\":4321}]}"),
                                 trained: json("{\"series\":[{\"id\":7,\"category\":2,\"startdate\":\(Int(b)),\"enddate\":\(Int(b) + 1800),\"data\":{\"distance\":5000,\"calories\":300,\"hr_average\":150}}]}"))
        ok("withings", wi.nights.first?.asleep == 21600 && wi.nights.first?.score == 80 && wi.day.steps == 4321 && wi.workouts.first?.symbol == "figure.run" && wi.workouts.first?.distance == 5000)
        ok("weight", Health.weight(json(#"{"measuregrps":[{"date":200,"measures":[{"type":1,"value":72400,"unit":-3}]},{"date":100,"measures":[{"type":1,"value":731,"unit":-1}]},{"date":50,"measures":[{"type":6,"value":1,"unit":0}]}]}"#)).map(\.kg) .map { ($0 * 10).rounded() } == [731, 724])

        light(ok)
    }

    private static func trading(_ ok: (String, Bool) -> Void, _ json: (String) -> JSON) {
        // Kraken's and Binance's own published examples.
        ok("kraken's signature", Sign.kraken(path: "/0/private/AddOrder", nonce: "1616492376594", body: "nonce=1616492376594&ordertype=limit&pair=XBTUSD&price=37500&type=buy&volume=1.25", secret: "kQH5HW/8p1uGOVjbgWA7FunAmGO8lsSUXNsu3eow76sz84Q18fWxnyRzBHCd3pd5nE9qa99HAZtuZuj6F1huXg==")
            == "4/dpxb3iT4tp/ZCVEwSnEsLxx0bqyhLpdfOpc6fn7OR8+UClSV5n9E6aSS8MPtnRfp32bAb0nmbRn6H8ndwLUQ==")
        ok("binance's signature", Sign.hex("symbol=LTCBTC&side=BUY&type=LIMIT&timeInForce=GTC&quantity=1&price=0.1&recvWindow=5000&timestamp=1499827319559", "NhqPtmdSJYdKjVHjA7PZj4Mge3R5YNiP1e3UZjInClVN65XAbvqqM6A7H5fATj0j") == "c8db56825ae71d6d79447849e617115f4a920fa2acdcab2b053c4b2838bd6b71")
        // Keys made here and now, in every form Coinbase hands them out, and what pasting does to them.
        func web(_ s: Substring) -> Data { let t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/"); return Data(base64Encoded: t + String(repeating: "=", count: (4 - t.count % 4) % 4)) ?? Data() }
        let p = P256.Signing.PrivateKey(), pem = p.pemRepresentation, e = Curve25519.Signing.PrivateKey()
        for (how, s) in [("", pem), (" in one line", pem.replacingOccurrences(of: "\n", with: "\\n")), (" without line breaks", pem.replacingOccurrences(of: "\n", with: ""))] {
            let t = Sign.coinbase(key: "k", secret: s, request: "GET a/b")?.split(separator: ".") ?? []
            ok("coinbase's key\(how)", t.count == 3 && (try? P256.Signing.ECDSASignature(rawRepresentation: web(t[2]))).map { p.publicKey.isValidSignature($0, for: Data((t[0] + "." + t[1]).utf8)) } == true)
        }
        let t = Sign.coinbase(key: "k", secret: (e.rawRepresentation + e.publicKey.rawRepresentation).base64EncodedString(), request: "GET a/b")?.split(separator: ".") ?? []
        ok("coinbase's other key", t.count == 3 && e.publicKey.isValidSignature(web(t[2]), for: Data((t[0] + "." + t[1]).utf8)) && JSON(try? JSONSerialization.jsonObject(with: web(t[1])))["uri"].string == "GET a/b")
        ok("no key, no signature", Sign.coinbase(key: "k", secret: "nonsense!", request: "") == nil && Sign.kraken(path: "", nonce: "", body: "", secret: "%") == nil)

        let t2 = Broker.trading212(json(#"{"totalValue":1100,"currency":"EUR","cash":{"availableToTrade":100},"investments":{"unrealizedProfitLoss":50}}"#), json(#"[{"instrument":{"ticker":"AAPL_US_EQ","name":"Apple"},"walletImpact":{"currentValue":110,"totalCost":100}},{"instrument":{"ticker":"VUSA","name":"V"},"walletImpact":{"currentValue":890,"totalCost":0}}]"#))
        ok("trading 212", t2.total == 1100 && t2.money == "EUR" && t2.holdings.map(\.name) == ["VUSA", "AAPL"] && (t2.holdings[1].change ?? 0).rounded() == 10 && t2.holdings[0].change == nil && Int((t2.percent ?? 0) * 100) == 476)
        let ca0 = Broker.capital(json(#"{"accounts":[{"accountId":"1","preferred":true,"balance":{"balance":5},"currency":"USD"},{"accountId":"2","preferred":false,"balance":{"balance":110,"deposit":100,"profitLoss":10,"available":80},"currency":"EUR"}]}"#), "2")
        let ca1 = Broker.capital(ca0, json(#"{"positions":[{"position":{"contractSize":1,"dealId":"a","size":10,"leverage":20,"upl":-1,"direction":"BUY","level":20,"currency":"USD"},"market":{"instrumentName":"Natural Gas","epic":"NATURALGAS"}},{"position":{"contractSize":1,"dealId":"b","size":2,"leverage":1,"upl":5,"direction":"SELL","level":10,"currency":"EUR"},"market":{"instrumentName":"Apple","epic":"AAPL"}},{"position":{"size":1},"market":{}}]}"#), json(#"{"EUR":"1","USD":"2"}"#))
        ok("capital.com's balance", ca1.total == 110 && ca1.money == "EUR" && ca1.cash == 80 && ca1.percent == 10)
        ok("capital.com's trades", ca1.holdings.map(\.id) == ["b", "a"] && ca1.holdings.map(\.value) == [20, 5] && ca1.holdings.map(\.change) == [25, -10] && ca1.holdings.map(\.about) == ["Short, Apple", "Long 20×, Natural Gas"])
        ok("capital.com without an account", Broker.capital(Broker.capital(json("{}"), ""), json("{}"), JSON(nil)).holdings.isEmpty)
        let po = Catalog.tradeWidgets.first { $0.id == "portfolio" }?.options ?? [], pk = { (o: [String: String]) in Catalog.portfolioKey(Options(o, po)) }
        ok("capital.com's live and demo are read apart", pk(["from": "capital"]) == "capital" && pk(["from": "capital", "side": "demo"]) == "capital|demo" && pk(["from": "capital", "side": "live"]) == "capital")
        ok("only capital.com has a demo switch", pk(["from": "alpaca", "side": "demo"]) == "alpaca" && po.first { $0.id == "side" }?.when?.values == ["capital"])
        let al = Broker.alpaca(json(#"{"equity":"1010","last_equity":"1000","cash":"10","currency":"USD"}"#), json(#"[{"symbol":"SPY","market_value":"1000","change_today":"0.01"}]"#), json(#"{"equity":[0,990,1000]}"#))
        ok("alpaca", al.change == 10 && al.percent == 1 && al.holdings.first?.change == 1 && al.past == [990, 1000])
        let cb = Broker.coinbase(json(#"{"breakdown":{"portfolio_balances":{"total_balance":{"value":"300","currency":"USD"},"total_cash_equivalent_balance":{"value":"100"}},"spot_positions":[{"asset":"BTC","total_balance_fiat":200,"is_cash":false,"cost_basis":{"value":"160"}},{"asset":"USD","total_balance_fiat":100,"is_cash":true}]}}"#))
        ok("coinbase", cb.total == 300 && cb.cash == 100 && cb.holdings.count == 1 && cb.holdings[0].change == 25)
        ok("kraken", Broker.kraken(json(#"{"XXBT":"0.5","XBT.F":"0.5","ZUSD":"10","ETH.S":"2","ZETA":"3","SOL":"0"}"#)) == ["BTC": 1, "USD": 10, "ETH": 2, "ZETA": 3])
        ok("binance", Broker.binance(json(#"{"balances":[{"asset":"BTC","free":"1","locked":"0.5"},{"asset":"LDBTC","free":"1","locked":"0"},{"asset":"LDO","free":"2","locked":"0"}]}"#)) == ["BTC": 2.5, "LDO": 2])
        let wo = Broker.worth(["BTC": 2, "USDT": 50, "ODD": 1], ["BTC": (100, 25, "Bitcoin")], ["USDT"])
        ok("coins have a worth", wo.total == 250 && wo.cash == 50 && wo.change == 40 && wo.holdings.map(\.about) == ["Bitcoin"])
        let by = Broker.bybit(json(#"{"result":{"list":[{"totalEquity":"90","coin":[{"coin":"USDT","usdValue":"40"},{"coin":"ETH","usdValue":"50"}]}]}}"#))
        ok("bybit", by.total == 90 && by.cash == 40 && by.holdings.map(\.name) == ["ETH"])
        let ib = Broker.interactive(Data(#"<FlexQueryResponse><FlexStatements><FlexStatement accountId="U1" toDate="20261215"><AccountInformation currency="EUR"/><EquitySummaryInBase><EquitySummaryByReportDateInBase reportDate="20261212" total="1000" cash="5"/><EquitySummaryByReportDateInBase reportDate="20261215" total="1010" cash="10"/></EquitySummaryInBase><OpenPositions><OpenPosition symbol="VWCE" description="VANGUARD" positionValue="500" fifoPnlUnrealized="100" fxRateToBase="2" levelOfDetail="SUMMARY"/><OpenPosition symbol="VWCE" positionValue="500" levelOfDetail="LOT"/></OpenPositions></FlexStatement></FlexStatements></FlexQueryResponse>"#.utf8))
        ok("interactive brokers", ib?.total == 1010 && ib?.change == 10 && ib?.money == "EUR" && ib?.holdings.count == 1 && ib?.holdings.first?.value == 1000 && ib?.holdings.first?.change == 25 && ib?.past == [1000, 1010] && ib?.date != nil)
        ok("a report that isn't ready", Broker.interactive(Data("<FlexStatementResponse><Status>Warn</Status><ErrorCode>1019</ErrorCode></FlexStatementResponse>".utf8)) == nil && (Broker.flexProblem(["ErrorCode": "1012"]) as? Problem)?.account == .ibkr)

        let ca = CandleFeed.read(json("[[200,1,5,2,4,9],[100,1,3,3,2,9]]"))
        ok("candles", ca.map(\.id) == [100, 200] && ca[1].up && !ca[0].up)
        ok("market map", MapFeed.read(json(#"[{"id":"usdt","symbol":"usdt","market_cap":9,"current_price":1.0,"price_change_percentage_24h":0.01},{"id":"b","symbol":"btc","market_cap":8,"current_price":5,"price_change_percentage_24h":-2}]"#)).map(\.symbol) == ["BTC"])
        let box = CGRect(x: 0, y: 0, width: 300, height: 200), values = [50.0, 20, 10, 8, 5, 4, 2, 1], tiles = mosaic(values, in: box)
        ok("the map fills its space", tiles.count == 8 && abs(tiles.map { $0.width * $0.height }.reduce(0, +) - 60000) < 1 && tiles.allSatisfy { box.insetBy(dx: -0.01, dy: -0.01).contains($0) } && zip(tiles, values).allSatisfy { abs($0.width * $0.height - $1 * 600) < 1 })
        let mo = MoodFeed(key: "", sample: false)
        mo.read(json(#"{"data":[{"value":"61","value_classification":"Greed"},{"value":"40"}]}"#))
        ok("fear and greed", mo.past == [40, 61] && mo.word == "Greed")
    }

    private static func work(_ ok: (String, Bool) -> Void, _ json: (String) -> JSON) {
        ok("slack's marks", SlackFeed.plain("<@U12|ana> &amp; <@U1> see <https://x.y|this> in <#C1|general>, <https://a.b>") == "@ana & @you see this in #general, https://a.b")
        ok("slack", SlackFeed.read(json(#"{"messages":{"matches":[{"ts":"1765843200.0001","username":"ana","text":"hi","permalink":"u","type":"im","channel":{"id":"D","name":"U9"}}]}}"#)).first?.place == "Direct message")
        ok("github runs", BuildFeed.github(json(#"{"workflow_runs":[{"id":1,"display_title":"T","name":"CI","head_branch":"main","status":"completed","conclusion":"failure","created_at":"2026-12-15T05:00:00Z"},{"id":2,"display_title":"U","status":"in_progress","conclusion":null,"created_at":"2026-12-15T05:00:00Z"}]}"#), "a/b").map(\.state) == [.bad, .busy])
        ok("gitlab runs", BuildFeed.gitlab(json(#"[{"id":1,"ref":"main","status":"success","created_at":"2026-12-15T05:00:00.000Z"}]"#), "g/p").first.map { $0.state == .good && $0.about == "p, main" } == true)
        ok("vercel", DeployFeed.read(json(#"{"deployments":[{"uid":"d","name":"site","url":"x.vercel.app","created":1765843200000,"state":"READY","target":"production","meta":{"githubCommitMessage":"Fix\nmore"}}]}"#)).first.map { $0.name == "Fix" && $0.state == .good && $0.about == "site, production" } == true)
        ok("sentry", SentryFeed.read(json(#"[{"id":"1","title":"E","count":"12","userCount":3,"lastSeen":"2026-12-15T05:00:00Z","project":{"name":"P"},"stats":{"24h":[[1,2],[2,5]]}}]"#)).first.map { $0.count == 12 && $0.past == [2, 5] } == true)
        let v = VisitorFeed(key: "", sample: false)
        v.read(json(#"{"results":[{"dimensions":["2026-12-14"],"metrics":[5,9]}],"meta":{"time_labels":["2026-12-13","2026-12-14"]}}"#))
        ok("plausible", v.days == [0, 5] && v.views == 9)
        ok("docker", DockerFeed.read(json(#"[{"Id":"1","Names":["/b"],"Image":"x","State":"exited","Status":"Exited"},{"Id":"2","Names":["/a"],"Image":"pg@sha256:1","State":"running","Status":"Up","Ports":[{"PublicPort":5432},{"PublicPort":5432},{"PrivatePort":1}]}]"#)).map { "\($0.name)\($0.ports)\($0.image)" } == ["a[5432]pg", "b[]x"])
        ok("hue", HueFeed.read(json(#"{"1":{"name":"Desk","type":"Room","lights":["1"],"state":{"any_on":true},"action":{"bri":127,"ct":300,"colormode":"ct"}},"2":{"name":"Empty","type":"Room","lights":[]},"3":{"name":"TV","type":"Entertainment","lights":["1"]}}"#)).map { "\($0.name) \($0.isOn) \($0.level)" } == ["Desk true 0.5"])
    }

    private static func travel(_ ok: (String, Bool) -> Void, _ json: (String) -> JSON, _ now: Date) {
        let f = FlightFeed(key: "LH400", sample: false)
        f.read(route: json(#"{"response":{"flightroute":{"callsign_icao":"DLH400","airline":{"name":"Lufthansa"},"origin":{"iata_code":"FRA","municipality":"F","latitude":50.03,"longitude":8.57},"destination":{"iata_code":"JFK","municipality":"N","latitude":40.64,"longitude":-73.78}}}}"#))
        ok("flight route", f.from?.code == "FRA" && f.to?.code == "JFK" && f.airline == "Lufthansa")
        let p = Plane.read(json(#"{"ac":[{"hex":"a","flight":"DLH400 ","lat":50,"lon":-20,"alt_baro":35000,"gs":480,"track":280},{"hex":"b","lat":1,"lon":2,"alt_baro":"ground"},{"hex":"c"}]}"#))
        ok("planes", p.count == 2 && p[0].call == "DLH400" && Int(p[0].height) == 10668 && p[1].lands)
        ok("the globe", abs(Globe.km((50.03, 8.57), (40.64, -73.78)) - 6190) < 30 && Globe.way((50.03, 8.57), (40.64, -73.78)).allSatisfy { $0.lat > 40 && $0.lat < 56 } && Globe.way((1, 1), (1, 1)).count == 2)
        let iso = ISO8601DateFormatter(), plan = iso.string(from: now.addingTimeInterval(300)), real = iso.string(from: now.addingTimeInterval(480))
        let d = DepartureFeed.read(json("{\"stopTimes\":[{\"tripId\":\"t\",\"routeShortName\":\"S1\",\"headsign\":\"Lakeside\",\"mode\":\"TRAM\",\"realTime\":true,\"cancelled\":false,\"place\":{\"scheduledDeparture\":\"\(plan)\",\"departure\":\"\(real)\",\"track\":\"4\"}}]}"))
        ok("departures", d.first.map { $0.late == 3 && $0.track == "4" && $0.line == "S1" && $0.live && !$0.off } == true)
    }

    /// What isn't on a page, or wasn't chosen, is never made, asked or kept.
    private static func light(_ ok: (String, Bool) -> Void) {
        let feeds = Feeds(sample: true), a = feeds.get(MoodFeed.self), b = feeds.get(MapFeed.self)
        feeds.keep([ObjectIdentifier(a)])
        ok("lets go of what nobody shows", feeds.count == 1 && feeds.get(MoodFeed.self) === a && feeds.get(MapFeed.self) !== b)

        for s in Catalog.all {
            var tries: [[String: String]] = [[:]]
            for o in s.options { if case .choice(let v) = o.form { tries += v.prefix(12).map { [o.id: $0.value] } } }
            for t in tries {
                let stores = Stores(sample: true), c = WidgetContext(id: "check", options: Options(t, s.options), at: GridRect(x: 0, y: 0, w: s.size.w, h: s.size.h), stores: stores)
                let awake = s.sources(c), made = stores.feeds.count
                _ = s.view(c)
                ok("\(s.id) \(t) shows only what it keeps awake", stores.feeds.count == made)
                ok("\(s.id) \(t) makes only what it shows", made <= awake.count)
                ok("\(s.id) \(t) asks for at most one account", s.services(c.options).count <= 1)
            }
        }
    }
}
#endif
