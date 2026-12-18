#if DEBUG
// `WidgetsWindow --sandbox --demo --check`: tries the parts that need no screen, and prints what's wrong.
import AppKit
import SwiftUI

@MainActor
enum Checks {
    private static var count = 0, wrong = 0
    private static func ok(_ what: String, _ yes: Bool) { count += 1; if !yes { wrong += 1; print("WRONG: \(what)") } }

    static func run() {
        Battery.shared.start()
        formulas()
        studio()
        files()
        readers()
        ReaderChecks.run(ok)
        layouts()
        widgets()
        print("checked \(count), wrong \(wrong)")
        exit(wrong == 0 ? 0 : 1)
    }

    /// Every name in the studio's menu and every template reads without trouble and finds something.
    private static func formulas() {
        let w = DesignWorld(now: Date(), stores: .sample)
        for n in StudioData.groups.flatMap(\.names) {
            let t = Template(n.write)
            ok("\(n.write): \(t.trouble ?? "")", t.trouble == nil)
            if n.id != "battery.left" { ok("\(n.id) is empty", w.look(n.id) != .none) }
        }
        for d in Templates.all {
            ok("\(d.name) has an id", !d.id.isEmpty)
            for l in d.layers {
                if l.kind == .text || l.kind == .symbol { ok("\(d.name) \(l.text): \(Template(l.text).trouble ?? "")", Template(l.text).trouble == nil) }
                for f in [l.value, l.showIf] + l.rules.map(\.when) where !f.isEmpty && l.kind != .list { ok("\(d.name) \(f)", (try? Formula.read(f)) != nil) }
                if l.kind == .symbol { let s = Template(l.text).text(w.look); ok("\(d.name) symbol \(s)", NSImage(systemSymbolName: s, accessibilityDescription: nil) != nil) }
            }
        }
    }

    private static func studio() {
        let e = StudioEditor()
        e.open(Design(w: 4, h: 2))
        for k in Layer.Kind.allCases { e.add(k) }
        ok("adds every kind", e.layers.count == Layer.Kind.allCases.count)
        ok("selects the new one", e.one?.kind == Layer.Kind.allCases.last)
        for _ in Layer.Kind.allCases { e.undo() }
        ok("undoes all", e.layers.isEmpty && !e.canUndo && e.canRedo)
        for _ in Layer.Kind.allCases { e.redo() }
        ok("redoes all", e.layers.count == Layer.Kind.allCases.count && !e.canRedo)

        e.open(Design(w: 4, h: 2))
        e.add(.shape); e.edit { $0.x = 10; $0.y = 10; $0.w = 50; $0.h = 50 }
        let a = e.one!.id
        for i in 0..<20 { e.edit(as: "drag") { $0.x = 10 + Double(i) } }
        e.undo()
        ok("one drag is one step", e.layers.first { $0.id == a }?.x == 10)
        e.redo()
        e.add(.shape); e.edit { $0.x = 100; $0.y = 60; $0.w = 30; $0.h = 30 }
        let b = e.one!.id
        e.add(.shape); e.edit { $0.x = 300; $0.y = 100; $0.w = 40; $0.h = 40 }
        e.selectAll()
        e.align("top")
        ok("aligns to the top", Set(e.layers.map(\.y)) == [10])
        e.edit { if $0.id == a { $0.x = 0 } }
        e.distribute(across: true)
        let s = e.layers.sorted { $0.x < $1.x }
        ok("same space between", abs((s[1].x - s[0].x - s[0].w) - (s[2].x - s[1].x - s[1].w)) < 0.01)
        e.selected = [b]
        e.align("centre")
        ok("centres in the widget", abs(e.one!.x + 15 - e.design!.size.width / 2) < 0.01)
        e.reorder(9999); ok("to the front", e.layers.last?.id == b)
        e.reorder(-9999); ok("to the back", e.layers.first?.id == b)
        e.edit(b) { $0.locked = true }
        e.nudge(5, 5); e.delete()
        ok("a locked one stays", e.layers.contains { $0.id == b })
        e.edit(b) { $0.locked = false }
        e.duplicate()
        ok("duplicates", e.layers.count == 4 && e.one?.id != b)
        e.delete()
        ok("deletes", e.layers.count == 3 && e.selected.isEmpty)
        let snapped = e.snap(CGRect(x: 3, y: 200, width: 20, height: 20), edges: (true, true, true, true), without: Set(e.layers.map(\.id)))
        ok("snaps to the edge", snapped.width == -3)
        ok("shows the line", e.guides.x.sorted() == [0, 20])
        e.snaps = false
        ok("doesn't snap when off", e.snap(CGRect(x: 3, y: 3, width: 20, height: 20), edges: (true, true, true, true), without: []) == .zero)
        let picture = NSImage(size: NSSize(width: 3000, height: 1500), flipped: false) { r in NSColor.red.setFill(); r.fill(); return true }
        let text = StudioEditor.text(of: picture)
        ok("a picture fits into a file", text.flatMap { Parsed.picture($0) }?.size.width == 1000)
    }

    private static func files() {
        // Settings as version 1.0 wrote them.
        let v1 = Config.load(from: Data((#"{"board":["# + BoardEntry.kinds.map { "{\"enabled\":\($0 == "habits" ? "false" : "true"),\"kind\":\"\($0)\"}" }.joined(separator: ",") + #"],"githubUser":"octocat","movingCovers":true,"polarClientID":"p","screenTimeGoalHours":6,"shortcut":{"key":"W","keyCode":13,"modifiers":524288},"tickTickClientID":"t","useFahrenheit":false,"weatherCity":"Lisbon"}"#).utf8))
        ok("1.0 settings keep their values", v1.githubUser == "octocat" && v1.screenTimeGoalHours == 6 && v1.weatherCity == "Lisbon" && v1.polarClientID == "p" && v1.shortcut.keyCode == 13)
        ok("1.0 widgets keep their places", v1.pages.count == 1 && v1.pages[0].items.count == 10 && !v1.pages[0].items.contains { $0.kind == "habits" } && v1.pages[0].items.contains { $0.kind == "health" })
        ok("settings are the same after saving", (try? JSONEncoder().encode(v1)).map(Config.load) == v1)
        ok("broken pages don't take the rest along", { let c = Config.load(from: Data(#"{"pages":[{"id":3}],"weatherCity":"Oslo"}"#.utf8)); return c.weatherCity == "Oslo" && !c.pages[0].items.isEmpty }())
        for d in Templates.all {
            ok("\(d.name) is the same after saving", d.data.flatMap(Design.read) == d)
        }
        func read(_ s: String) -> Design? { Design.read(Data(s.utf8)) }
        ok("rubbish isn't a design", read("hello") == nil && read("[]") == nil && read("{}") == nil && read("") == nil)
        let old = read(##"{"name":"Old","layers":[{"kind":"text","text":"hi"},{"kind":"hologram"},{"kind":"shape","fill":{"a":"#FF0000"}},7]}"##)
        ok("a short file gets the usual values", old?.layers.isEmpty == false && old?.layers.first?.text == "hi" && old?.layers.first?.size == Layer().size)
        ok("an unknown layer is left out", old?.layers.count == 2 && old?.layers.last?.fill.a == "#FF0000")
        let wild = read(#"{"w":99999,"h":-4,"layers":[{"kind":"shape","w":-5,"x":1e300,"size":0,"speed":0,"lines":99999}]}"#)
        ok("wild numbers are tamed", wild?.w == BoardGrid.columns && wild?.h == 1 && wild?.layers.first?.w == 1 && wild?.layers.first?.x == 5000 && wild?.layers.first?.lines == 100)
        var evil = Design(); evil.commands = [Command(text: "say hi")]
        ok("commands count as running", evil.runs && !Design().runs)
        var link = Design(); var l = Layer(); l.tap = Tap(kind: "url", value: "x"); link.layers = [l]
        ok("a link counts as running", link.runs)
    }

    private static func texts(_ s: WidgetSpec) {
        func unit(_ t: String?) -> CGFloat { TileSize(s, w: s.size.w, h: s.size.h, text: t).unit }
        ok("a text size is kept within its limits", unit("120") == 1.2 && unit("9000") == 1.4 && unit("-5") == 0.7 && unit("big") == 1)
        let d = Catalog.spec(Design()), half = TileSize(d, w: d.least.w, h: d.least.h, text: "120")
        ok("only the letters grow in a design", half.unit < 0.8 && abs(half.unit * half.letters - 0.96) < 0.001)
        ok("sums have cents", 0.0.sum("usd").hasSuffix("0.00") && 0.5.sum("usd").hasSuffix("0.50") && 0.0.price("usd").hasSuffix("0.00") && 0.0.signedPercent == "0.0%")
    }

    /// Boards of any widgets, put down anyhow, come out complete and in order.
    private static func layouts() {
        var seed: UInt64 = 7
        func dice(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        let screen = CGSize(width: 1512, height: 982)
        for count in [2, 3, 5, 8, 11, 14, 18, 24, 32, 45] {
            var items: [BoardItem] = []
            for _ in 0..<count {
                let s = Catalog.all[dice(Catalog.all.count)], size = count > 24 || dice(3) == 0 ? s.least : s.size
                if let at = BoardGrid.room(w: size.w, h: size.h, in: items) { items.append(BoardItem(id: "\(items.count)", kind: s.id, at: at)) }
            }
            let start = Date(), finder = NiceLayout(items, screen: screen), all = finder.find(), time = Date().timeIntervalSince(start)
            if CommandLine.arguments.contains("--verbose") { print("nice: \(items.count) widgets, \(String(format: "%.2f", time)) s, now \(finder.now),", all.map { "\(String(format: "%.1f", $0.cost))/\($0.holes)" }) }
            ok("\(count) widgets have a nice layout", !all.isEmpty)
            for r in all {
                let rects = items.compactMap { r.places[$0.id] }
                ok("\(count) widgets are all there", rects.count == items.count)
                ok("\(count) widgets don't overlap", rects.indices.allSatisfy { i in BoardGrid.isFree(rects[i], Array(rects[..<i])) })
                ok("\(count) widgets keep to their sizes", zip(items, rects).allSatisfy { i, r in i.spec.map { r.w >= min($0.least.w, i.at.w) && r.h >= min($0.least.h, i.at.h) && r.w <= max($0.most.w, i.at.w) && r.h <= max($0.most.h, i.at.h) } ?? false })
            }
            ok("\(count) widgets come out the same each time", finder.find(1).first?.places == all.first?.places)
        }
        // The button itself: in order, another way, back again.
        if Demo.isOn {
            let editor = LayoutEditor.shared, first = editor.items
            func press() { editor.arrange(); let end = Date() + 20; while editor.arranging, Date() < end { RunLoop.main.run(until: Date() + 0.02) } }
            editor.add("moon"); editor.add("github")
            let messy = editor.items
            press(); let one = editor.items
            press(); let two = editor.items
            ok("the button puts the page in order", !editor.arranging && one != messy && Set(one.map(\.id)) == Set(messy.map(\.id)))
            ok("pressed again, it shows another way", two != one && two != messy)
            editor.undo(); ok("undo goes back one way", editor.items == one)
            editor.undo(); ok("undo goes back to the first", editor.items == messy)
            editor.undo(); editor.undo(); ok("the page is as it was", editor.items == first)
        }
        ok("one widget has nothing to put in order", NiceLayout([BoardItem(kind: "clock", at: GridRect(x: 0, y: 0, w: 3, h: 3))], screen: screen).find().isEmpty)
    }

    /// Every widget with every choice, at its smallest, usual and largest size, draws something.
    private static func widgets() {
        ok("no two widgets share a name", Set(Catalog.all.map(\.id)).count == Catalog.all.count)
        texts(Catalog.spec("tasks")!)
        for s in Catalog.all {
            ok("\(s.id) has a symbol", NSImage(systemSymbolName: s.symbol, accessibilityDescription: nil) != nil)
            ok("\(s.id) sizes fit", s.least.w <= s.size.w && s.least.h <= s.size.h && s.size.w <= s.most.w && s.size.h <= s.most.h && s.most.w <= BoardGrid.columns && s.most.h <= BoardGrid.rows)
            for o in s.options { if let w = o.when { ok("\(s.id).\(o.id) depends on a real choice", s.options.contains { $0.id == w.id }) } }
            ok("\(s.id) can have larger text", TileLook.options(s).contains { $0.id == "textsize" } && !s.options.contains { o in TileLook.options(s).contains { $0.id == o.id } })
            let usual = TileSize(s, w: s.size.w, h: s.size.h, text: nil), small = TileSize(s, w: s.least.w, h: s.least.h, text: nil)
            ok("\(s.id) looks as designed at its usual size", usual.unit == 1 && usual.edge == 1 && usual.letters == 1 && usual.give == 1)
            ok("\(s.id) can be read at its smallest", small.unit >= min(1, s.readable) && small.edge == 1)
            for t in ["70", "140"] { for size in [s.size, s.least] { ok("\(s.id) with text at \(t)% at \(size) draws", draws(s, size, ["textsize": t])) } }
            var tries: [[String: String]] = [[:]]
            for o in s.options {
                if case .choice(let values) = o.form {
                    ok("\(s.id).\(o.id) starts with a real choice", values.contains { $0.value == o.usual })
                    tries += values.prefix(12).map { [o.id: $0.value] }
                }
                if case .toggle = o.form { tries += [[o.id: "1"], [o.id: "0"]] }
            }
            for (i, t) in tries.enumerated() {
                for size in i == 0 ? [s.size, s.least, s.most] : [s.size] { ok("\(s.id) \(t) at \(size) draws", draws(s, size, t)) }
            }
        }
    }

    private static func draws(_ s: WidgetSpec, _ size: WidgetSpec.Size, _ options: [String: String]) -> Bool {
        let k = 0.5, box = CGSize(width: BoardLayout.length(size.w) * k, height: BoardLayout.length(size.h) * k)
        let item = BoardItem(id: "check", kind: s.id, at: GridRect(x: 0, y: 0, w: size.w, h: size.h), options: options)
        let host = NSHostingView(rootView: BoardTile(item: item, stores: .sample, still: true).environment(\.unit, k).frame(width: box.width, height: box.height))
        host.frame = CGRect(origin: .zero, size: box)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: rep)
        var seen: Set<Int> = []
        for x in stride(from: 2, to: rep.pixelsWide, by: 5) {
            for y in stride(from: 2, to: rep.pixelsHigh, by: 5) {
                guard let c = rep.colorAt(x: x, y: y) else { continue }
                seen.insert(Int(c.redComponent * 15) << 12 | Int(c.greenComponent * 15) << 8 | Int(c.blueComponent * 15) << 4 | Int(c.alphaComponent * 15))
                if seen.count > 3 { return true }
            }
        }
        return false
    }

    /// Answers in the form each service describes, as most can't be asked without an account.
    private static func readers() {
        func json(_ s: String) -> JSON { JSON(try? JSONSerialization.jsonObject(with: Data(s.utf8))) }
        let c = Calendar.current, today = c.startOfDay(for: Date()), name = Dates.day(today)
        let iso = ISO8601DateFormatter()
        let morning = iso.string(from: today.addingTimeInterval(60)), later = iso.string(from: today.addingTimeInterval(1860))

        // Tasks
        let t = TaskFeed.todoist(json(#"{"results":[{"id":"6X7","content":"Buy milk","due":{"date":"2026-12-16"},"priority":4,"child_order":2},{"id":"6X8","content":"Call","due":{"date":"2026-12-16T15:30:00"},"priority":1},{"id":"6X9","content":"Some day","due":null,"priority":2},{"content":"no id"}],"next_cursor":null}"#))
        ok("todoist", t.count == 3 && t[0].priority == 5 && t[0].allDay && !t[1].allDay && t[1].due != nil && t[2].due == nil && t[2].priority == 1)
        let l = TaskFeed.linear(json(#"{"viewer":{"assignedIssues":{"nodes":[{"id":"a","identifier":"ENG-1","title":"Fix","dueDate":"2026-12-16","priority":1,"url":"https://linear.app/x","team":{"id":"t"}}]}}}"#))
        ok("linear", l.count == 1 && l[0].title == "ENG-1 Fix" && l[0].priority == 5 && l[0].projectId == "t" && l[0].allDay)
        let a = TaskFeed.asana(json(#"{"data":[{"gid":"1","name":"Write","due_on":"2026-12-17","due_at":null,"permalink_url":"https://app.asana.com/0/1"},{"gid":"2","name":""}]}"#))
        ok("asana", a.count == 1 && a[0].allDay && a[0].due != nil)
        let k = TaskFeed.clickup(json(#"{"tasks":[{"id":"9","name":"Ship","due_date":"1765843200000","priority":{"priority":"high"},"list":{"id":"L"},"url":"https://app.clickup.com/t/9"},{"id":"8","name":"Rest","due_date":null,"priority":null,"list":{"id":"L"}}]}"#))
        ok("clickup", k.count == 2 && k[0].priority == 3 && k[0].due != nil && k[1].due == nil)
        let g = TaskFeed.github(json(#"[{"id":1,"title":"PR","pull_request":{},"html_url":"https://github.com/x"}]"#), json(#"[{"id":1,"title":"PR","pull_request":{}},{"id":2,"title":"Bug"}]"#))
        ok("github issues", g.count == 2 && g[0].projectId == "pull" && g[1].projectId == "issue")

        // Health
        let s = Health.strava(json("{\"id\":123456789012,\"sport_type\":\"TrailRun\",\"start_date\":\"\(morning)\",\"elapsed_time\":1800,\"distance\":5021.4,\"average_heartrate\":151.3,\"max_heartrate\":176,\"suffer_score\":61}"))
        ok("strava", s?.sport == "Trail run" && s?.symbol == "figure.run" && s?.average == 151 && s?.seconds == 1800 && s?.id == "123456789012")
        let i = Health.intervals(json("{\"id\":\"i55\",\"type\":\"Ride\",\"start_date\":\"\(morning)\",\"elapsed_time\":3600,\"icu_training_load\":72,\"icu_hr_zones\":[120,135,150,165,172,180,195],\"icu_hr_zone_times\":[600,900,1200,600,200,80,20]}"))
        ok("intervals workout", i?.zones.count == 5 && i?.zones.last?.seconds == 300 && i?.zones.last?.high == 195 && i?.load == 72)
        let w = Health.intervals(json("[{\"id\":\"\(name)\",\"sleepSecs\":27000,\"sleepScore\":81.0,\"restingHR\":47,\"steps\":8211,\"readiness\":null}]"), workouts: [], today: [])
        ok("intervals day", w.day.night?.asleep == 27000 && w.day.night?.score == 81 && w.day.steps == 8211 && w.day.recovery == "47 bpm resting" && w.nights.count == 1)
        let bed = iso.string(from: today.addingTimeInterval(-3600)), up = iso.string(from: today.addingTimeInterval(6 * 3600))
        let o = Health.oura(sleep: json("{\"data\":[{\"type\":\"long_sleep\",\"day\":\"\(name)\",\"bedtime_start\":\"\(bed)\",\"bedtime_end\":\"\(up)\",\"total_sleep_duration\":23400,\"sleep_phase_5_min\":\"4221113324\",\"heart_rate\":{\"interval\":300,\"items\":[52,null,50],\"timestamp\":\"\(bed)\"}}]}"),
                            scores: json("{\"data\":[{\"day\":\"\(name)\",\"score\":77}]}"), ready: json(#"{"data":[{"score":83}]}"#),
                            moved: json("{\"data\":[{\"day\":\"\(name)\",\"steps\":4000,\"active_calories\":250,\"target_calories\":500}]}"), heart: nil,
                            trained: json("{\"data\":[{\"id\":\"w\",\"activity\":\"weightlifting\",\"start_datetime\":\"\(morning)\",\"end_datetime\":\"\(later)\",\"calories\":210}]}"))
        ok("oura night", o.day.night?.score == 77 && o.day.night?.stages.map(\.stage) == [.awake, .light, .deep, .rem, .light, .awake] && o.day.night?.beats.count == 2)
        ok("oura day", o.day.steps == 4000 && o.day.activity == 50 && o.day.recovery == "Readiness 83" && o.workouts.first?.symbol == "figure.strengthtraining.traditional")
        let h = Health.whoop(sleep: json("{\"records\":[{\"nap\":false,\"start\":\"\(bed)\",\"end\":\"\(up)\",\"score\":{\"stage_summary\":{\"total_light_sleep_time_milli\":10800000,\"total_slow_wave_sleep_time_milli\":5400000,\"total_rem_sleep_time_milli\":7200000},\"sleep_performance_percentage\":91.0}}]}"),
                             trained: json("{\"records\":[{\"id\":\"u\",\"sport_name\":\"running\",\"start\":\"\(morning)\",\"end\":\"\(later)\",\"score\":{\"average_heart_rate\":140,\"max_heart_rate\":170,\"kilojoule\":1255.2,\"zone_durations\":{\"zone_two_milli\":600000}}}]}"),
                             rest: json(#"{"records":[{"score":{"recovery_score":66.0,"resting_heart_rate":49.0}}]}"#))
        ok("whoop", h.day.night?.asleep == 23400 && h.day.night?.score == 91 && h.day.recovery == "Recovery 66%, 49 bpm resting" && h.workouts.first?.calories == 300 && h.workouts.first?.zones[1].seconds == 600)
        let p = DateFormatter()
        p.locale = Locale(identifier: "en_US_POSIX"); p.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        func at(_ s: Double) -> String { p.string(from: today.addingTimeInterval(s)) }
        let apple = Health.apple([json("""
        {"data":{"metrics":[{"name":"step_count","units":"count","data":[{"qty":300,"date":"\(at(60))"},{"qty":200.4,"date":"\(at(120))"},{"qty":999,"date":"\(at(-90000))"}]},
        {"name":"heart_rate","data":[{"Min":50,"Avg":55,"Max":60,"date":"\(at(60))"}]},{"name":"resting_heart_rate","data":[{"qty":51,"date":"\(at(-90000))"}]},
        {"name":"sleep_analysis","data":[{"startDate":"\(at(-3600))","endDate":"\(at(0))","value":"Core"},{"startDate":"\(at(0))","endDate":"\(at(1800))","value":"Deep"},{"startDate":"\(at(1800))","endDate":"\(at(2000))","value":"Awake"},{"startDate":"\(at(-3600))","endDate":"\(at(2000))","value":"In Bed"}]}],
        "workouts":[{"id":"x","name":"Outdoor Run","start":"\(at(60))","end":"\(at(1860))","activeEnergyBurned":{"qty":1000,"units":"kJ"},"distance":{"qty":2,"units":"mi"},"heartRate":{"avg":{"qty":140},"max":{"qty":160}}}]}}
        """), json("""
        {"data":{"metrics":[{"name":"step_count","data":[{"qty":300,"date":"\(at(60))"}]},{"name":"sleep_analysis","data":[{"totalSleep":6.5,"sleepStart":"\(at(-90000))","sleepEnd":"\(at(-64000))"}]}]}}
        """)])
        ok("apple steps counted once", apple.day.steps == 500)
        ok("apple nights", apple.nights.count == 2 && apple.day.night?.asleep == 5400 && apple.nights.first?.asleep == 23400)
        ok("apple workout", apple.workouts.first.map { $0.symbol == "figure.run" && $0.calories == 239 && Int($0.distance ?? 0) == 3218 && $0.average == 140 } == true)
        ok("nothing in, nothing out", Health.apple([json("{}")]).day.isEmpty && TaskFeed.todoist(json("[]")).isEmpty && Health.strava(json("{}")) == nil)
        ok("a minute's beats", Health.minutes([0, 1, 60, 61], [100, 120, 90, 0], from: today).map(\.bpm) == [120, 90])

        // Others
        let coding = CodingFeed(key: "", sample: false)
        coding.read(json(#"{"data":[{"grand_total":{"total_seconds":60}},{"grand_total":{"total_seconds":7200.5},"languages":[{"name":"Swift","total_seconds":7000}],"projects":[{"name":"p"}]}]}"#))
        ok("wakatime", coding.total == 7200.5 && coding.week.count == 2 && coding.languages.first?.id == "Swift" && coding.project == "p")
        let steam = SteamFeed(key: "", sample: false)
        steam.read(json(#"{"response":{"total_count":1,"games":[{"appid":620,"name":"Portal 2","playtime_2weeks":90,"playtime_forever":1000}]}}"#))
        ok("steam", steam.games.first?.id == 620 && steam.games.first?.lately == 90)
        let home = HomeFeed(key: "", sample: false)
        home.read(json(#"[{"entity_id":"light.a","state":"on","attributes":{"friendly_name":"Lamp"}},{"entity_id":"sensor.t","state":"21.5","attributes":{"device_class":"temperature","unit_of_measurement":"°C"}},{"entity_id":"sun.sun","state":"above"}]"#))
        ok("home assistant", home.things.map(\.id) == ["light.a", "sensor.t"] && home.things[0].switches && !home.things[1].switches)
        ok("apple music picture", NowPlaying.picture("«data tdta" + (NSImage(size: NSSize(width: 2, height: 2), flipped: false) { _ in true }.tiffRepresentation ?? Data()).map { String(format: "%02X", $0) }.joined() + "»") != nil && NowPlaying.picture("missing value") == nil && NowPlaying.picture("«data tdtaZZ»") == nil)
    }
}
#endif
