// Clocks, timers and what the sky does.
import AppKit
import SwiftUI

extension Catalog {
    static let timeWidgets: [WidgetSpec] = [
        WidgetSpec("worldclock", "World clocks", "globe", .time, "The time in other cities, and whether it's night there", size: (4, 2), least: (3, 2), most: (8, 4),
                   options: [.text("cities", "Cities", "London, Tokyo", usual: "New York, London, Tokyo, Sydney", note: "Up to six, separated by commas.")]) { WorldClockTile(names: $0.options.list("cities")) },
        WidgetSpec("analog", "Sweeping clock", "clock", .time, "A station clock whose hands never stop", size: (3, 3), least: (2, 2), most: (6, 6), shape: .circle,
                   options: [.choice("face", "Face", [("white", "White"), ("black", "Black"), ("numbers", "With numbers")]), .toggle("seconds", "Second hand", on: true)]) { AnalogTile(face: $0.options["face"], seconds: $0.options.on("seconds")) },
        WidgetSpec("flip", "Flip clock", "rectangle.split.2x1", .time, "Leaves that fall over every minute", size: (4, 2), least: (3, 1), most: (8, 4),
                   options: [.toggle("seconds", "Seconds")]) { FlipTile(seconds: $0.options.on("seconds")) },
        WidgetSpec("words", "Word clock", "textformat.abc", .time, "Says the time in words", size: (3, 3), least: (2, 2), most: (6, 6)) { _ in WordsTile() },
        WidgetSpec("timer", "Focus timer", "timer", .time, "Focus, then a break. It goes on when the widgets are closed", size: (3, 3), least: (2, 2), most: (6, 6), keywords: "pomodoro",
                   options: [.choice("focus", "Focus", [("25", "25 minutes"), ("15", "15 minutes"), ("45", "45 minutes"), ("50", "50 minutes"), ("90", "90 minutes")]),
                             .choice("break", "Break", [("5", "5 minutes"), ("10", "10 minutes"), ("15", "15 minutes"), ("0", "No break")])]) { c in TimerTile(timer: FocusTimer.of(c.id, sample: c.feeds.sample), focus: c.options.number("focus") ?? 25, rest: c.options.number("break") ?? 5) },
        WidgetSpec("countdown", "Countdown", "calendar.badge.clock", .time, "The days until something you look forward to", size: (3, 2), least: (2, 2), most: (6, 4),
                   options: [.text("title", "What", "Summer holidays"), WidgetOption(id: "day", title: "Day", form: .day)]) { CountdownTile(title: $0.options["title"], day: $0.options["day"]) },
        WidgetSpec("year", "The year in dots", "circle.grid.3x3.fill", .time, "One dot for every day, and today glowing", size: (4, 2), least: (3, 2), most: (8, 4)) { _ in YearTile() },
        WidgetSpec("month", "Month", "calendar", .time, "This month, with dots on days that have events", size: (3, 3), least: (2, 2), most: (6, 6),
                   options: [.toggle("events", "Mark days with events")], sources: { $0.options.on("events") ? [$0.stores.agenda] : [] }) { MonthTile(agenda: $0.options.on("events") ? $0.stores.agenda : nil) },
        WidgetSpec("moon", "Moon", "moonphase.waning.gibbous", .weather, "Tonight's moon, as it really looks", size: (2, 2), most: (6, 6),
                   options: [.toggle("south", "Seen from the south")]) { MoonTile(south: $0.options.on("south")) },
        WidgetSpec("sunpath", "Sun path", "sunrise.fill", .weather, "Where the sun is between sunrise and sunset", size: (4, 2), least: (3, 2), most: (8, 4),
                   options: [WidgetOption(id: "city", title: "City", form: .city)], sources: { [$0.feeds.get(PlaceFeed.self, $0.options["city"])] }) { SunTile(feed: $0.feeds.get(PlaceFeed.self, $0.options["city"])) },
    ]
}

// MARK: - World clocks

enum Zones {
    private static let byCity: [String: String] = {
        var d: [String: String] = [:]
        for id in TimeZone.knownTimeZoneIdentifiers { d[(id.split(separator: "/").last ?? "").replacingOccurrences(of: "_", with: " ").lowercased()] = id }
        // Cities people live in that the time zone list leaves out.
        for (zone, cities) in ["America/Los_Angeles": "san francisco,seattle,las vegas,san diego,portland,california,cupertino", "America/New_York": "boston,washington,miami,atlanta,philadelphia,orlando,nyc",
                               "America/Chicago": "dallas,houston,austin,minneapolis,new orleans", "America/Toronto": "montreal,ottawa", "Asia/Kolkata": "mumbai,delhi,new delhi,bangalore,bengaluru,chennai,hyderabad,india",
                               "Asia/Shanghai": "beijing,shenzhen,guangzhou,china", "Asia/Tokyo": "osaka,kyoto,japan", "Europe/Berlin": "munich,hamburg,cologne,frankfurt,germany", "Europe/Madrid": "barcelona,valencia,seville",
                               "Europe/Rome": "milan,naples,florence,venice", "Europe/Paris": "lyon,marseille,nice", "Europe/London": "manchester,edinburgh,glasgow,liverpool,birmingham,uk", "Europe/Zurich": "geneva,basel,bern",
                               "Europe/Amsterdam": "rotterdam,the hague", "Europe/Istanbul": "ankara,izmir", "Europe/Moscow": "saint petersburg,st petersburg", "Europe/Kyiv": "kiev,kyiv,lviv,odesa,odessa,kharkiv,dnipro",
                               "Europe/Warsaw": "krakow,gdansk,wroclaw", "Australia/Sydney": "canberra", "America/Sao_Paulo": "rio de janeiro,rio,brasilia", "Asia/Dubai": "abu dhabi", "Asia/Ho_Chi_Minh": "hanoi,saigon",
                               "Africa/Johannesburg": "cape town,pretoria", "America/Denver": "salt lake city", "Asia/Jakarta": "indonesia", "Europe/Lisbon": "porto", "GMT": "utc,gmt"] {
            for c in cities.split(separator: ",") { d[String(c)] = zone }
        }
        return d
    }()
    static func find(_ city: String) -> TimeZone? { (byCity[city.lowercased()] ?? (TimeZone.knownTimeZoneIdentifiers.contains(city) ? city : nil)).flatMap(TimeZone.init(identifier:)) }
}

private struct WorldClockTile: View {
    let names: [String]
    @Environment(\.unit) private var u

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = Date()
            HStack(alignment: .top, spacing: 10 * u) {
                ForEach(Array(names.prefix(6).enumerated()), id: \.offset) { _, n in city(n, now) }
                if names.isEmpty { TileNote(text: "Add cities in this widget's options.") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .card(16)
    }

    @ViewBuilder private func city(_ name: String, _ now: Date) -> some View {
        let zone = Zones.find(name)
        let hour = zone.map { z in var c = Calendar.current; c.timeZone = z; return c.component(.hour, from: now) } ?? 12
        let day = (7..<19).contains(hour)
        VStack(spacing: 7 * u) {
            ZStack {
                Circle().fill(LinearGradient(colors: day ? [Color(red: 0.45, green: 0.72, blue: 0.98), Color(red: 0.75, green: 0.89, blue: 1)] : [Color(red: 0.07, green: 0.09, blue: 0.22), Color(red: 0.2, green: 0.23, blue: 0.46)],
                                             startPoint: .top, endPoint: .bottom))
                ForEach(0..<12, id: \.self) { i in
                    Capsule().fill((day ? Color.black : .white).opacity(i % 3 == 0 ? 0.6 : 0.25)).frame(width: 1.5 * u, height: 4 * u).offset(y: -33 * u).rotationEffect(.degrees(Double(i) * 30))
                }
                if let zone { Hands(zone: zone, color: day ? NSColor(white: 0.1, alpha: 1) : .white, accent: NSColor(Palette.orange), width: 1.1) }
            }
            .frame(width: 76 * u, height: 76 * u)
            Text(name).font(.system(size: 13 * u, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            if let zone {
                Text(Self.time(now, zone)).font(.system(size: 12 * u)).monospacedDigit().foregroundStyle(.quiet).lineLimit(1)
                Text(Self.away(now, zone)).font(.system(size: 11 * u)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
            } else {
                Text("Not found").font(.system(size: 11 * u)).foregroundStyle(Palette.orange)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    static func time(_ d: Date, _ z: TimeZone) -> String { var f = Date.FormatStyle(date: .omitted, time: .shortened); f.timeZone = z; return d.formatted(f) }
    static func away(_ d: Date, _ z: TimeZone) -> String {
        let m = (z.secondsFromGMT(for: d) - TimeZone.current.secondsFromGMT(for: d)) / 60
        if m == 0 { return "Same time" }
        return (m > 0 ? "+" : "−") + (m % 60 == 0 ? "\(abs(m) / 60) h" : "\(abs(m) / 60):\(String(format: "%02d", abs(m) % 60)) h")
    }
}

// MARK: - Analogue, flip and word clocks

private struct AnalogTile: View {
    let face: String
    let seconds: Bool
    @Environment(\.unit) private var u

    var body: some View {
        let light = face == "white", ink = light ? Color(white: 0.08) : .white
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2
            ZStack {
                Circle().fill(light ? AnyShapeStyle(LinearGradient(colors: [.white, Color(white: 0.88)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color.black.opacity(0.5)))
                Canvas { c, size in
                    c.translateBy(x: size.width / 2, y: size.height / 2)
                    for i in 0..<60 where face != "numbers" || i % 5 != 0 {
                        var m = c
                        m.rotate(by: .degrees(Double(i) * 6))
                        let big = i % 5 == 0, w = r * (big ? 0.06 : 0.02), h = r * (big ? 0.2 : 0.07)
                        m.fill(Path(CGRect(x: -w / 2, y: -r * 0.93, width: w, height: h)), with: .color(ink.opacity(big ? 1 : 0.7)))
                    }
                    if face == "numbers" {
                        for i in 1...12 {
                            let a = Double(i) * .pi / 6
                            c.draw(Text("\(i)").font(.system(size: r * 0.2, weight: .semibold, design: .rounded)).foregroundColor(ink), at: CGPoint(x: sin(a) * r * 0.79, y: -cos(a) * r * 0.79))
                        }
                    }
                }
                Hands(color: NSColor(ink), accent: NSColor(red: 0.91, green: 0.2, blue: 0.16, alpha: 1), seconds: seconds, width: light ? 1.35 : 1.1)
            }
            .frame(width: r * 2, height: r * 2).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement().accessibilityLabel("Clock")
    }
}

private struct FlipTile: View {
    let seconds: Bool
    @Environment(\.unit) private var u

    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down)), by: seconds ? 1 : 1)) { t in
            let c = Calendar.current, h = Self.hour(c.component(.hour, from: t.date))
            HStack(spacing: 10 * u) {
                pair(h)
                pair(c.component(.minute, from: t.date))
                if seconds { pair(c.component(.second, from: t.date)) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement().accessibilityLabel(t.date.formatted(date: .omitted, time: .shortened))
        }
        .card(14)
    }

    private static let twelve = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") ?? false
    private static func hour(_ h: Int) -> Int { twelve ? (h % 12 == 0 ? 12 : h % 12) : h }
    private func pair(_ n: Int) -> some View { HStack(spacing: 4 * u) { FlipDigit(digit: n / 10); FlipDigit(digit: n % 10) } }
}

/// One leaf of a split-flap display.
struct FlipDigit: View {
    let digit: Int
    @State private var old = 0
    @State private var turn: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        FlipLeaf(old: old, new: digit, turn: turn)
            .onAppear { old = digit }
            .onChange(of: digit) { was, _ in
                guard !calm else { old = digit; return }
                old = was
                turn = 0
                withAnimation(.easeIn(duration: 0.45)) { turn = 1 }
            }
    }
}

private struct FlipLeaf: View, Animatable {
    let old: Int, new: Int
    var turn: CGFloat
    var animatableData: CGFloat { get { turn } set { turn = newValue } }

    var body: some View {
        GeometryReader { g in
            let h = g.size.height / 2, gap = max(1, g.size.height * 0.012)
            ZStack(alignment: .top) {
                half(new, g.size, top: true)
                half(turn >= 1 ? new : old, g.size, top: false).offset(y: h + gap / 2)
                if turn < 0.5 {
                    half(old, g.size, top: true).overlay(Color.black.opacity(turn * 0.8))
                        .rotation3DEffect(.degrees(-180 * turn), axis: (1, 0, 0), anchor: .bottom, perspective: 0.5)
                } else if turn < 1 {
                    half(new, g.size, top: false).overlay(Color.black.opacity((1 - turn) * 0.8))
                        .rotation3DEffect(.degrees(180 * (1 - turn)), axis: (1, 0, 0), anchor: .top, perspective: 0.5).offset(y: h + gap / 2)
                }
            }
        }
    }

    private func half(_ n: Int, _ s: CGSize, top: Bool) -> some View {
        let h = s.height / 2 - max(0.5, s.height * 0.006), r = s.height * 0.07
        return Text("\(n)").font(.numeral(s.height * 0.92, .semibold)).foregroundStyle(Color(white: 0.94))
            .fixedSize().frame(width: s.width, height: s.height).offset(y: top ? 0 : -s.height / 2)
            .frame(width: s.width, height: h, alignment: .top)
            .background(LinearGradient(colors: top ? [Color(white: 0.2), Color(white: 0.13)] : [Color(white: 0.17), Color(white: 0.1)], startPoint: .top, endPoint: .bottom))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: top ? r : 0, bottomLeadingRadius: top ? 0 : r, bottomTrailingRadius: top ? 0 : r, topTrailingRadius: top ? r : 0))
    }
}

enum WordClock {
    static let rows = ["ITLISASAMPM", "ACQUARTERDC", "TWENTYFIVEX", "HALFSTENFTO", "PASTERUNINE", "ONESIXTHREE", "FOURFIVETWO", "EIGHTELEVEN", "SEVENTWELVE", "TENSEOCLOCK"].map(Array.init)
    private static let hours = [(8, 5, 6), (5, 0, 3), (6, 8, 3), (5, 6, 5), (6, 0, 4), (6, 4, 4), (5, 3, 3), (8, 0, 5), (7, 0, 5), (4, 7, 4), (9, 0, 3), (7, 5, 6)]

    /// The letters that are lit, as row and column.
    static func lit(hour: Int, minute: Int) -> Set<[Int]> {
        let five = minute / 5
        var words = [(0, 0, 2), (0, 3, 2)]
        switch five {
        case 1, 11: words.append((2, 6, 4))
        case 2, 10: words.append((3, 5, 3))
        case 3, 9: words += [(1, 0, 1), (1, 2, 7)]
        case 4, 8: words.append((2, 0, 6))
        case 5, 7: words.append((2, 0, 10))
        case 6: words.append((3, 0, 4))
        default: words.append((9, 5, 6))
        }
        if (1...6).contains(five) { words.append((4, 0, 4)) } else if five > 6 { words.append((3, 9, 2)) }
        words.append(hours[(hour + (five > 6 ? 1 : 0)) % 12])
        return Set(words.flatMap { r, c, n in (c..<c + n).map { [r, $0] } })
    }
}

private struct WordsTile: View {
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let c = Calendar.current.dateComponents([.hour, .minute], from: Date()), lit = WordClock.lit(hour: c.hour ?? 0, minute: c.minute ?? 0)
            let color = look.accent ?? .white
            VStack(spacing: 0) {
                ForEach(0..<10, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(0..<11, id: \.self) { k in
                            let on = lit.contains([r, k])
                            Text(String(WordClock.rows[r][k])).font(.system(size: 17 * u, weight: on ? .bold : .medium, design: .rounded))
                                .foregroundStyle(on ? color : .white.opacity(0.13)).shadow(color: on ? color.opacity(0.8) : .clear, radius: 7 * u)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
            }
            .animation(.easeInOut(duration: 1.2), value: lit)
            .accessibilityElement().accessibilityLabel(Date().formatted(date: .omitted, time: .shortened))
        }
        .card(16)
    }
}

// MARK: - Focus timer

/// Keeps time whether or not the widgets are open. It ends with a sound.
@MainActor
final class FocusTimer: ObservableObject {
    private static var all: [String: FocusTimer] = [:]
    static func of(_ id: String, sample: Bool) -> FocusTimer {
        if sample { let t = FocusTimer(); t.length = 1500; t.left = 1034; return t }
        if let t = all[id] { return t }
        let t = FocusTimer()
        all[id] = t
        return t
    }

    @Published private(set) var resting = false
    @Published private(set) var ends: Date?
    /// Seconds left while it stands still.
    @Published private(set) var left: Double?
    @Published private(set) var length = 1500.0
    @Published private(set) var rounds = 0
    private var bell: Timer?
    private var rest = 300.0

    var running: Bool { ends != nil }
    func remaining(_ now: Date, _ focus: Double) -> Double { ends.map { max(0, $0.timeIntervalSince(now)) } ?? left ?? focus * 60 }

    func toggle(focus: Double, rest: Double) {
        self.rest = rest * 60
        if let e = ends {
            left = max(1, e.timeIntervalSinceNow)
            ends = nil
            bell?.invalidate()
        } else {
            if left == nil { length = focus * 60; resting = false }
            go(left ?? length)
        }
    }

    func reset() { bell?.invalidate(); ends = nil; left = nil; resting = false }

    private func go(_ seconds: Double) {
        left = nil
        ends = Date().addingTimeInterval(seconds)
        bell?.invalidate()
        let t = Timer(fire: ends!, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.ring() } }
        RunLoop.main.add(t, forMode: .common)
        bell = t
    }

    private func ring() {
        NSSound(named: resting ? "Blow" : "Glass")?.play()
        if !resting { rounds += 1 }
        if !resting, rest > 0 { resting = true; length = rest; go(rest) } else { reset() }
    }
}

private struct TimerTile: View {
    @ObservedObject var timer: FocusTimer
    let focus: Double, rest: Double
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        let color = timer.resting ? Palette.green : look.accent ?? Palette.red
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down)), by: timer.running ? 1 : 3600)) { _ in
            let left = timer.remaining(Date(), focus), whole = timer.running || timer.left != nil ? timer.length : focus * 60
            Ring(part: left / max(1, whole), color: color, width: 13) {
                VStack(spacing: 4 * u) {
                    Text(timer.resting ? "Break" : "Focus").font(.system(size: 14 * u, weight: .medium)).foregroundStyle(.quiet)
                    Text(String(format: "%d:%02d", Int(left.rounded(.up)) / 60, Int(left.rounded(.up)) % 60)).font(.numeral(64 * u)).contentTransition(.numericText(countsDown: true))
                        .animation(.snappy(duration: 0.25), value: Int(left.rounded(.up)))
                    HStack(spacing: 8 * u) {
                        button(timer.running ? "pause.fill" : "play.fill", timer.running ? "Pause" : "Start", color) { timer.toggle(focus: focus, rest: rest) }
                        if timer.running || timer.left != nil { button("arrow.counterclockwise", "Start over", .white.opacity(0.18)) { timer.reset() } }
                    }
                    .padding(.top, 4 * u)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if timer.rounds > 0 { Text("\(timer.rounds)").font(.system(size: 12 * u, weight: .semibold)).foregroundStyle(.quiet).help("Rounds finished since Widgets Window opened") }
        }
        .card(18)
    }

    private func button(_ symbol: String, _ help: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16 * u, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: 38 * u, height: 38 * u).background(color.opacity(0.9), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(PressScale()).help(help).accessibilityLabel(help)
    }
}

// MARK: - Days

private struct CountdownTile: View {
    let title: String, day: String
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    @Environment(\.sample) private var sample

    var body: some View {
        let color = look.accent ?? Palette.orange
        TimelineView(.everyMinute) { _ in
            let c = Calendar.current, today = c.startOfDay(for: Date())
            // Until you choose a day, the one everybody has.
            let to = Dates.read(day) ?? c.date(from: DateComponents(year: c.component(.year, from: today) + 1, month: 1, day: 1)) ?? today
            let n = c.dateComponents([.day], from: today, to: c.startOfDay(for: to)).day ?? 0
            VStack(alignment: .leading, spacing: 0) {
                Text(title.isEmpty ? (day.isEmpty ? "New Year" : "The big day") : title).font(.system(size: 17 * u, weight: .semibold)).lineLimit(2)
                Spacer(minLength: 0)
                HStack(alignment: .lastTextBaseline, spacing: 8 * u) {
                    Text("\(abs(n))").font(.numeral(92 * u)).foregroundStyle(LinearGradient(colors: [color, color.mix(0.25)], startPoint: .top, endPoint: .bottom))
                        .contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.5).frame(height: 72 * u)
                    Text(n == 0 ? "today!" : abs(n) == 1 ? (n > 0 ? "day" : "day ago") : (n > 0 ? "days" : "days ago")).font(.system(size: 17 * u, weight: .medium))
                }
                Text(to.formatted(.dateTime.weekday(.wide).day().month(.wide).year())).font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(1).minimumScaleFactor(0.8).padding(.top, 8 * u)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // On the day itself, it celebrates.
            .background { if n == 0 { Particles(style: "sparks", color: NSColor(color), speed: 0.8, size: 1.6).padding(-20 * u) } }
        }
        .card()
    }
}

private struct YearTile: View {
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        let color = look.accent ?? Palette.yellow
        TimelineView(.everyMinute) { _ in
            let c = Calendar.current, now = Date(), all = c.range(of: .day, in: .year, for: now)?.count ?? 365, today = c.ordinality(of: .day, in: .year, for: now) ?? 1
            VStack(alignment: .leading, spacing: 12 * u) {
                Heading(text: String(c.component(.year, from: now)), side: all == today ? "The last day" : "\(all - today) days left")
                GeometryReader { g in
                    // As many columns as make the dots fit.
                    let columns = max(1, Int((Double(all) * g.size.width / max(1, g.size.height)).squareRoot().rounded(.up)))
                    let rows = (all + columns - 1) / columns, s = min(g.size.width / CGFloat(columns), g.size.height / CGFloat(rows))
                    let at = CGPoint(x: (CGFloat((today - 1) % columns) + 0.5) * s, y: (CGFloat((today - 1) / columns) + 0.5) * s)
                    DrawnIn(time: 1.4) { t in
                        DotsOfYear(shown: t, all: all, today: today, columns: columns, size: s, color: color)
                    }
                    PulseRing(color: NSColor(color)).frame(width: s * 3.4, height: s * 3.4).position(at)
                }
            }
            .accessibilityElement().accessibilityLabel("Day \(today) of \(all)")
        }
        .card()
    }
}

private struct DotsOfYear: View, Animatable {
    var shown: CGFloat
    let all: Int, today: Int, columns: Int, size: CGFloat, color: Color
    var animatableData: CGFloat { get { shown } set { shown = newValue } }
    var body: some View {
        Canvas { g, _ in
            for i in 0..<all {
                let on = CGFloat(i) <= CGFloat(all) * shown, d = size * (i + 1 == today ? 0.86 : 0.62)
                let r = CGRect(x: (CGFloat(i % columns) + 0.5) * size - d / 2, y: (CGFloat(i / columns) + 0.5) * size - d / 2, width: d, height: d)
                g.fill(Path(ellipseIn: r), with: .color(i + 1 < today && on ? .white.opacity(0.85) : i + 1 == today && on ? color : .white.opacity(0.16)))
            }
        }
    }
}

private struct MonthTile: View {
    var agenda: Agenda?
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    @State private var ahead = 0

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let c = Calendar.current, shown = c.date(byAdding: .month, value: ahead, to: Date()) ?? Date()
            VStack(spacing: 8 * u) {
                HStack {
                    Text(shown.formatted(ahead == 0 ? .dateTime.month(.wide) : .dateTime.month(.wide).year())).font(.system(size: 19 * u, weight: .bold)).contentTransition(.numericText())
                        .onTapGesture { withAnimation(.snappy) { ahead = 0 } }
                    Spacer()
                    arrow("chevron.left", "The month before") { ahead -= 1 }
                    arrow("chevron.right", "The next month") { ahead += 1 }
                }
                grid(shown).id(ahead).transition(.opacity)
            }
        }
        .card(18)
    }

    private func arrow(_ s: String, _ help: String, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { go() } } label: { Image(systemName: s).font(.system(size: 13 * u, weight: .semibold)).frame(width: 26 * u, height: 26 * u).contentShape(Rectangle()) }
            .buttonStyle(PressScale()).foregroundStyle(.quiet).help(help).accessibilityLabel(help)
    }

    private func grid(_ shown: Date) -> some View {
        MonthGrid(date: shown, accent: look.accent ?? Palette.red, marksToday: ahead == 0, busy: ahead == 0 ? busy : [])
    }
    private var busy: Set<Int> {
        let c = Calendar.current
        return Set(agenda?.events.filter { c.isDate($0.start, equalTo: Date(), toGranularity: .month) }.map { c.component(.day, from: $0.start) } ?? [])
    }
}

// MARK: - Sky

private struct MoonTile: View {
    let south: Bool
    @Environment(\.unit) private var u
    @Environment(\.sample) private var sample

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = Date(), phase = Astro.moonPhase(now)
            ZStack(alignment: .bottomLeading) {
                Particles(style: "stars", color: .white, speed: 0.5, size: 0.8)
                DrawnIn(time: 1.6) { t in MoonFace(phase: phase * t) }
                    .rotationEffect(.degrees(south ? 180 : 0))
                    .frame(width: 108 * u, height: 108 * u).shadow(color: .white.opacity(0.25 + 0.3 * Astro.moonLight(now)), radius: 18 * u)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).offset(y: -18 * u)
                VStack(alignment: .leading, spacing: 1 * u) {
                    Text(Astro.moonName(now)).font(.system(size: 14 * u, weight: .semibold))
                    Text(next(now)).font(.system(size: 12 * u)).foregroundStyle(.quiet)
                }
                .lineLimit(1).minimumScaleFactor(0.8).padding(14 * u)
            }
            .accessibilityElement(children: .combine)
        }
        .foregroundStyle(.white).glass()
    }

    private func next(_ now: Date) -> String {
        let full = Astro.next(phase: 0.5, after: now), days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: full).day ?? 0
        return days == 0 ? "Full tonight" : days == 1 ? "Full tomorrow" : "Full in \(days) days"
    }
}

/// The moon's disc with its seas, lit as far as the phase says.
struct MoonFace: View, Animatable {
    var phase: Double
    var animatableData: Double { get { phase } set { phase = newValue } }

    private static let seas: [(Double, Double, Double, Double)] = [(0.36, 0.3, 0.2, 0.16), (0.55, 0.27, 0.13, 0.12), (0.66, 0.38, 0.14, 0.12), (0.25, 0.46, 0.17, 0.27), (0.77, 0.35, 0.07, 0.06), (0.74, 0.5, 0.11, 0.13), (0.4, 0.6, 0.15, 0.1), (0.31, 0.66, 0.09, 0.07)]
    private static let craters: [(Double, Double, Double)] = [(0.5, 0.82, 0.045), (0.42, 0.47, 0.025), (0.62, 0.68, 0.03), (0.56, 0.74, 0.022), (0.7, 0.76, 0.02), (0.46, 0.72, 0.018), (0.3, 0.8, 0.02), (0.6, 0.15, 0.018)]

    var body: some View {
        Canvas { g, size in
            let s = min(size.width, size.height), r = s / 2, box = CGRect(x: 0, y: 0, width: s, height: s)
            let disc = Path(ellipseIn: box)
            g.fill(disc, with: .color(Color(white: 0.13)))
            func face(_ g: GraphicsContext, _ strength: Double) {
                for (x, y, w, h) in Self.seas {
                    var b = g
                    b.addFilter(.blur(radius: s * 0.02))
                    b.fill(Path(ellipseIn: CGRect(x: (x - w / 2) * s, y: (y - h / 2) * s, width: w * s, height: h * s)), with: .color(Color(white: 0.35).opacity(strength)))
                }
                for (x, y, d) in Self.craters {
                    let c = CGRect(x: (x - d) * s, y: (y - d) * s, width: 2 * d * s, height: 2 * d * s)
                    var b = g
                    b.addFilter(.blur(radius: s * 0.008))
                    b.fill(Path(ellipseIn: c), with: .color(.white.opacity(strength * 0.7)))
                }
            }
            var dark = g
            dark.clip(to: disc)
            face(dark, 0.12)
            // The lit part: half a circle, plus or minus half an ellipse.
            let waxing = phase < 0.5, bulge = cos(2 * .pi * phase)
            let shape = Path { p in
                let edge = (0...60).map { i -> CGPoint in let a = Double(i) / 60 * .pi; return CGPoint(x: r + (waxing ? 1 : -1) * sin(a) * r, y: r - cos(a) * r) }
                let shade = (0...60).reversed().map { i -> CGPoint in let a = Double(i) / 60 * .pi; return CGPoint(x: r + (waxing ? 1 : -1) * sin(a) * r * bulge, y: r - cos(a) * r) }
                p.addLines(edge + shade)
                p.closeSubpath()
            }
            g.drawLayer { l in
                l.clip(to: disc)
                l.clipToLayer { m in m.addFilter(.blur(radius: s * 0.012)); m.fill(shape, with: .color(.white)) }
                l.fill(disc, with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.99, blue: 0.94), Color(red: 0.82, green: 0.81, blue: 0.76)]), center: CGPoint(x: r, y: r), startRadius: 0, endRadius: r))
                face(l, 0.42)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct SunTile: View {
    let feed: PlaceFeed
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        Fed(feed: feed) { f in
            TimelineView(.everyMinute) { _ in scene(f.city, f.zone, Date()) }
        }
        .card()
    }

    private func scene(_ city: City, _ zone: TimeZone, _ now: Date) -> some View {
        let sun = Astro.sun(now, lat: city.lat, lon: city.lon), color = look.accent ?? Palette.yellow
        let from = sun.noon.addingTimeInterval(-43200)
        let heights = (0...96).map { Astro.height(from.addingTimeInterval(Double($0) * 900), lat: city.lat, lon: city.lon) }
        let hi = max(heights.max() ?? 1, 5), lo = min(heights.min() ?? -1, -5), at = min(1, max(0, now.timeIntervalSince(from) / 86400)), h = Astro.height(now, lat: city.lat, lon: city.lon)
        return VStack(alignment: .leading, spacing: 8 * u) {
            Heading(text: city.name, side: left(sun, now))
            GeometryReader { g in
                let ground = g.size.height * hi / (hi - lo)
                ZStack(alignment: .topLeading) {
                    // Above the ground it's day, below it's night.
                    Line(values: heights, low: lo, high: hi, closed: true).fill(LinearGradient(colors: [color.opacity(0.4), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .mask(alignment: .top) { Rectangle().frame(height: ground) }
                    DrawnIn(time: 1.3) { t in Line(values: heights, low: lo, high: hi).trim(from: 0, to: t).stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 2 * u, lineCap: .round)) }
                    Rectangle().fill(.white.opacity(0.25)).frame(height: 1).offset(y: ground)
                    DrawnIn(time: 1.3) { t in
                        let i = at * 96 * t, k = min(95, Int(i)), v = heights[k] + (heights[k + 1] - heights[k]) * (i - Double(k))
                        ZStack {
                            if h > 0 { PulseRing(color: NSColor(color), time: 3.5).frame(width: 64 * u, height: 64 * u) }
                            Circle().fill(h > 0 ? color : Color(white: 0.55)).frame(width: 20 * u, height: 20 * u).shadow(color: h > 0 ? color : .clear, radius: 12 * u)
                        }
                        .position(x: g.size.width * at * t, y: g.size.height * (hi - v) / (hi - lo))
                    }
                }
            }
            HStack {
                if let a = sun.rise { Label(WorldClockTile.time(a, zone), systemImage: "sunrise.fill") }
                Spacer()
                if let b = sun.down { Label(WorldClockTile.time(b, zone), systemImage: "sunset.fill") }
            }
            .font(.system(size: 13 * u, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.8))
        }
    }

    private func left(_ s: Astro.Sun, _ now: Date) -> String {
        guard let a = s.rise, let b = s.down else { return "No sunrise or sunset today" }
        if now < a { return "Sunrise in \(Int(a.timeIntervalSince(now)).durationText)" }
        if now < b { return "\(Int(b.timeIntervalSince(now)).durationText) of light left" }
        return "\(Int(b.timeIntervalSince(a)).durationText) of daylight today"
    }
}
