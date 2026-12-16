// A flight on the map, departures from a stop, and the planes overhead.
import SwiftUI

extension Catalog {
    static let travelWidgets: [WidgetSpec] = [
        .fed("flight", "Flight", "airplane", .travel, "Where a plane is now, between its two airports", size: (5, 3), least: (3, 2), most: (10, 7), keywords: "flight tracker plane airport travel map",
             options: [.text("number", "Flight number", "LH400", note: "Planes over the middle of an ocean can be out of reach.")], FlightFeed.self, key: { $0["number"].uppercased().filter { $0.isLetter || $0.isNumber } }) { f, _ in FlightTile(feed: f) },
        .fed("departures", "Departures", "tram.fill", .travel, "The next trains, trams and buses from a stop", size: (4, 4), least: (3, 2), most: (7, 9), scales: false, keywords: "train bus tram metro subway ferry station timetable transit public transport",
             options: [.text("stop", "Stop", "Basel SBB", note: "Its name, and the city if there are several."), .text("only", "Only to", "Zürich, Bern", note: "Leave it empty to see all of them.")],
             DepartureFeed.self, key: { $0["stop"] }) { f, c in DepartureTile(feed: f, only: c.options.list("only")) },
        .fed("radar", "Planes overhead", "dot.radiowaves.left.and.right", .travel, "Every plane around your city, as on a radar", size: (3, 3), least: (2, 2), most: (8, 8), keywords: "aircraft adsb radar sky flights",
             options: [WidgetOption(id: "city", title: "City", form: .city), .choice("far", "Reach", [("25", "45 km"), ("50", "90 km"), ("100", "185 km")], usual: "50")],
             RadarFeed.self, key: { $0["city"] + "#" + $0["far"] }) { f, _ in RadarTile(feed: f) },
    ]
}

struct Plane: Identifiable, Equatable {
    let id: String, call: String, kind: String, lat: Double, lon: Double
    /// Metres, km/h, degrees from north.
    let height: Double, speed: Double, course: Double
    var lands: Bool { height <= 0 }

    static func read(_ j: JSON) -> [Plane] {
        j["ac"].list.compactMap { a in
            guard let id = a["hex"].string, let lat = a["lat"].number, let lon = a["lon"].number else { return nil }
            return Plane(id: id, call: (a["flight"].string ?? "").trimmingCharacters(in: .whitespaces), kind: a["t"].string ?? "", lat: lat, lon: lon, height: (a["alt_baro"].number ?? 0) * 0.3048, speed: (a["gs"].number ?? 0) * 1.852, course: a["track"].number ?? a["true_heading"].number ?? 0)
        }
    }
}

/// The earth as a ball.
enum Globe {
    static func km(_ a: (lat: Double, lon: Double), _ b: (lat: Double, lon: Double)) -> Double {
        let r = Double.pi / 180, x = sin((b.lat - a.lat) * r / 2), y = sin((b.lon - a.lon) * r / 2)
        return 12742 * asin(min(1, sqrt(x * x + cos(a.lat * r) * cos(b.lat * r) * y * y)))
    }
    /// The shortest way, as points.
    static func way(_ a: (lat: Double, lon: Double), _ b: (lat: Double, lon: Double), _ n: Int = 48) -> [(lat: Double, lon: Double)] {
        func ball(_ p: (lat: Double, lon: Double)) -> SIMD3<Double> { let r = Double.pi / 180; return [cos(p.lat * r) * cos(p.lon * r), cos(p.lat * r) * sin(p.lon * r), sin(p.lat * r)] }
        let p = ball(a), q = ball(b), w = acos(min(1, max(-1, (p * q).sum())))
        guard w > 0.0001, w < 3.14 else { return [a, b] }
        return (0...n).map { i in
            let t = Double(i) / Double(n), v = p * (sin((1 - t) * w) / sin(w)) + q * (sin(t * w) / sin(w)), d = 180 / Double.pi
            return (asin(min(1, max(-1, v.z))) * d, atan2(v.y, v.x) * d)
        }
    }
}

// MARK: - One flight

final class FlightFeed: Feed {
    struct Port: Equatable { let code: String, city: String, lat: Double, lon: Double; var spot: (lat: Double, lon: Double) { (lat, lon) } }
    @Published private(set) var plane: Plane?
    @Published private(set) var from: Port?
    @Published private(set) var to: Port?
    @Published private(set) var airline = ""
    private var call: String?
    override var every: Double { plane == nil ? 60 : 15 }
    override func forget() { super.forget(); call = nil; plane = nil }

    override func load() async throws {
        guard key.range(of: #"^[A-Z0-9]{3,8}$"#, options: .regularExpression) != nil else { throw Problem(text: "Put a flight number like LH400 in this widget's options.") }
        if call == nil {
            do { read(route: try await Web.json("https://api.adsbdb.com/v0/callsign/" + key)) } catch let e as Web.Status where e.code == 404 { throw Problem(text: "Nobody knows a flight \(key). Check the number.") }
        }
        let p = Plane.read(try await Web.json("https://api.adsb.lol/v2/callsign/" + (call ?? key))).first
        if p != plane { plane = p }
    }
    func read(route j: JSON) {
        let r = j["response"]["flightroute"]
        func port(_ p: JSON) -> Port? { p["latitude"].number.flatMap { a in p["longitude"].number.map { Port(code: p["iata_code"].string ?? "", city: p["municipality"].string ?? "", lat: a, lon: $0) } } }
        call = r["callsign_icao"].string ?? r["callsign"].string
        airline = r["airline"]["name"].string ?? ""
        from = port(r["origin"]); to = port(r["destination"])
    }
    /// How much of the way is done.
    var part: Double? {
        guard let p = plane, let a = from, let b = to else { return nil }
        let done = Globe.km(a.spot, (p.lat, p.lon)), left = Globe.km((p.lat, p.lon), b.spot)
        return done + left > 1 ? done / (done + left) : nil
    }
    var landing: Date? {
        guard let p = plane, let b = to, p.speed > 200 else { return nil }
        // Ten minutes more for the turns before landing.
        return Date().addingTimeInterval(Globe.km((p.lat, p.lon), b.spot) / p.speed * 3600 + 600)
    }
    override func fill() {
        from = Port(code: "FRA", city: "Frankfurt", lat: 50.03, lon: 8.57); to = Port(code: "JFK", city: "New York", lat: 40.64, lon: -73.78)
        airline = "Lufthansa"
        let w = Globe.way(from!.spot, to!.spot)[26]
        plane = Plane(id: "a", call: "DLH400", kind: "A346", lat: w.lat, lon: w.lon, height: 10970, speed: 842, course: 268)
    }
}

private struct FlightTile: View {
    let feed: FlightFeed
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    var body: some View {
        Fed(feed: feed) { f in
            let c = look.accent ?? Palette.yellow
            VStack(spacing: 0) {
                RouteMap(from: f.from, to: f.to, plane: f.plane, color: c).clipped()
                VStack(alignment: .leading, spacing: 7 * u) {
                    HStack(alignment: .firstTextBaseline) {
                        Port(f.from, .leading)
                        Spacer(minLength: 8 * u)
                        VStack(spacing: 1 * u) {
                            Text(f.key.isEmpty ? "LH400" : f.key).font(.system(size: 13.5 * u, weight: .semibold))
                            Text(f.plane.map { $0.lands ? "On the ground" : f.landing.map { "Lands about \($0.formatted(date: .omitted, time: .shortened))" } ?? "In the air" } ?? "Not in the air now").font(.system(size: 12 * u)).foregroundStyle(.quiet)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 8 * u)
                        Port(f.to, .trailing)
                    }
                    Meter(part: f.part ?? 0, color: c, height: 4)
                }
                .padding(.horizontal, 18 * u).padding(.bottom, 15 * u).padding(.top, 8 * u)
            }
            .contentShape(Rectangle()).onTapGesture { if !f.sample, let p = f.plane { Apps.open(url: "https://globe.adsb.lol/?icao=" + p.id) } }
            .help(f.plane.map { "\(f.airline), \($0.kind), \(Int($0.height).formatted()) m, \(Int($0.speed)) km/h" } ?? f.airline)
        }
        .card(0)
    }

    private func Port(_ p: FlightFeed.Port?, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 0) {
            Text(p?.code ?? "–").font(.numeral(30 * u))
            Text(p?.city ?? "").font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1)
        }
    }

    /// The part of the dotted map the flight crosses.
    private struct RouteMap: View {
        let from: FlightFeed.Port?, to: FlightFeed.Port?, plane: Plane?, color: Color
        @Environment(\.unit) private var u
        var body: some View {
            GeometryReader { g in
                let way = from.flatMap { a in to.map { Globe.way(a.spot, $0.spot) } } ?? [], all = way + (plane.map { [($0.lat, $0.lon)] } ?? [])
                let lons = all.map(\.lon), lats = all.map(\.lat), wide = (lons.max() ?? 60) - (lons.min() ?? -60)
                // Not closer than a continent, or the dots get too large.
                let span = min(360, max(90, wide * 1.35, ((lats.max() ?? 0) - (lats.min() ?? 0)) * 1.7 * g.size.width / max(1, g.size.height)))
                let size = CGSize(width: g.size.width * 360 / span, height: g.size.width * 138 / span)
                let mid = WorldMap.point(lat: ((lats.max() ?? 40) + (lats.min() ?? 0)) / 2, lon: ((lons.max() ?? 0) + (lons.min() ?? 0)) / 2, in: size)
                let x = min(0, max(g.size.width - size.width, g.size.width / 2 - mid.x)), y = size.height > g.size.height ? min(0, max(g.size.height - size.height, g.size.height / 2 - mid.y)) : (g.size.height - size.height) / 2
                ZStack(alignment: .topLeading) {
                    WorldMap()
                    let line = Path { p in
                        for (i, w) in way.enumerated() {
                            let q = WorldMap.point(lat: w.lat, lon: w.lon, in: size)
                            // Over the edge of the map and back in on the other side.
                            if i == 0 || abs(w.lon - way[i - 1].lon) > 180 { p.move(to: q) } else { p.addLine(to: q) }
                        }
                    }
                    line.stroke(.white.opacity(0.25), style: StrokeStyle(lineWidth: 2 * u, dash: [2 * u, 5 * u]))
                    if let a = from, let b = to, let p = plane {
                        let done = Globe.km(a.spot, (p.lat, p.lon)), part = done / max(1, done + Globe.km((p.lat, p.lon), b.spot))
                        DrawnIn(delay: 0.2, time: 1.1) { t in line.trim(from: 0, to: part * t).stroke(color, style: StrokeStyle(lineWidth: 2.5 * u, lineCap: .round)) }
                    }
                    ForEach([from, to].compactMap { $0 }, id: \.code) { p in
                        Circle().fill(.white).frame(width: 7 * u, height: 7 * u).position(WorldMap.point(lat: p.lat, lon: p.lon, in: size))
                    }
                    if let p = plane {
                        PulseRing(color: NSColor(color)).frame(width: 46 * u, height: 46 * u).position(WorldMap.point(lat: p.lat, lon: p.lon, in: size))
                        Image(systemName: "airplane").font(.system(size: 19 * u)).rotationEffect(.degrees(p.course - 90)).shadow(color: .black.opacity(0.6), radius: 3 * u)
                            .position(WorldMap.point(lat: p.lat, lon: p.lon, in: size)).animation(.easeInOut(duration: 1.5), value: p)
                    }
                }
                .frame(width: size.width, height: size.height).offset(x: x, y: y)
            }
        }
    }
}

// MARK: - Departures

final class DepartureFeed: Feed {
    struct Trip: Identifiable, Equatable { let id: String, line: String, to: String, mode: String, at: Date, late: Int, track: String, off: Bool, live: Bool }
    @Published private(set) var trips: [Trip] = []
    @Published private(set) var stop = ""
    override var every: Double { 60 }
    private static var known: [String: (id: String, name: String)] = [:]
    /// Transitous is run by volunteers, who ask apps to say where they come from.
    private static let who = ["User-Agent": "WidgetsWindow/2.1 (https://github.com/ksgix/Widgets-Window-MacOS)"], base = "https://api.transitous.org/api/v1/"

    override func load() async throws {
        let name = key.trimmingCharacters(in: .whitespaces)
        guard name.count > 1 else { throw Problem(text: "Put the name of a stop in this widget's options.") }
        if Self.known[name] == nil {
            guard let s = try await Web.json(Self.base + "geocode", ["text": name, "type": "STOP"], headers: Self.who).list.first(where: { $0["type"].string == "STOP" }), let id = s["id"].string else { throw Problem(text: "No stop is called \(name).") }
            Self.known[name] = (id, s["name"].string ?? name)
        }
        guard let s = Self.known[name] else { return }
        do { trips = Self.read(try await Web.json(Self.base + "stoptimes", ["stopId": s.id, "n": "40"], headers: Self.who)) } catch let e as Web.Status where e.code == 404 { Self.known[name] = nil; throw e }
        stop = s.name
    }
    nonisolated static func read(_ j: JSON) -> [Trip] {
        j["stopTimes"].list.enumerated().compactMap { i, t in
            let p = t["place"]
            guard let plan = p["scheduledDeparture"].date ?? p["departure"].date else { return nil }
            let at = p["departure"].date ?? plan
            return Trip(id: (t["tripId"].string ?? "") + "\(i)", line: t["displayName"].string ?? t["routeShortName"].string ?? t["routeLongName"].string ?? "", to: t["headsign"].string ?? "", mode: t["mode"].string ?? "", at: at, late: Int(at.timeIntervalSince(plan) / 60), track: p["track"].string ?? p["scheduledTrack"].string ?? "",
                        off: t["cancelled"].bool == true || p["cancelled"].bool == true || t["tripCancelled"].bool == true, live: t["realTime"].bool == true)
        }
    }
    override func fill() {
        stop = "Harbour Central"
        trips = [("S1", "Lakeside", "REGIONAL_RAIL", 2, 0, "4"), ("IC 8", "North Pier", "HIGHSPEED_RAIL", 6, 3, "9"), ("11", "Old Town", "TRAM", 7, 0, "B"), ("36", "Airport", "BUS", 11, 1, ""), ("S3", "Orchard Hill", "REGIONAL_RAIL", 14, 0, "2"), ("NJ 471", "Vienna", "NIGHT_RAIL", 23, 0, "7"), ("11", "Lighthouse", "TRAM", 27, 0, "A")]
            .enumerated().map { Trip(id: "\($0)", line: $1.0, to: $1.1, mode: $1.2, at: Date().addingTimeInterval(60 * Double($1.3) + 20), late: $1.4, track: $1.5, off: $0 == 4, live: true) }
    }
}

private struct DepartureTile: View {
    let feed: DepartureFeed, only: [String]
    @Environment(\.unit) private var u
    var body: some View {
        Fed(feed: feed) { f in
            let now = Date(), all = f.trips.filter { t in t.at > now.addingTimeInterval(-30) && (only.isEmpty || only.contains { t.to.localizedCaseInsensitiveContains($0) || t.line.caseInsensitiveCompare($0) == .orderedSame }) }
            VStack(alignment: .leading, spacing: 10 * u) {
                Heading(text: f.stop, help: "Timetables from Transitous and its sources") { Apps.open(url: "https://transitous.org/sources/") }
                if all.isEmpty { Nothing(text: "Nothing leaves soon.") } else {
                    Rows(items: all, height: 36, gap: 5) { t in
                        let left = max(0, Int(t.at.timeIntervalSince(now) / 60)), c = Self.color(t.mode)
                        HStack(spacing: 10 * u) {
                            Text(t.line).font(.system(size: 12.5 * u, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 5 * u).frame(width: 54 * u, height: 24 * u).background(c.mix(0.28), in: RoundedRectangle(cornerRadius: 6 * u, style: .continuous))
                            Text(t.to).font(.system(size: 14 * u, weight: .medium)).lineLimit(1).strikethrough(t.off)
                            Spacer(minLength: 4 * u)
                            if !t.track.isEmpty { Text(t.track).font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1).help("Platform \(t.track)") }
                            if t.off { Text("Cancelled").font(.system(size: 12.5 * u, weight: .semibold)).foregroundStyle(Palette.red) } else {
                                if t.late > 0 { Text("+\(t.late)").font(.system(size: 12 * u, weight: .semibold)).foregroundStyle(Palette.red).monospacedDigit() }
                                Text(left < 60 ? (left == 0 ? "now" : "\(left) min") : t.at.formatted(date: .omitted, time: .shortened)).font(.system(size: 14 * u, weight: .semibold)).monospacedDigit().foregroundStyle(left <= 3 ? Palette.yellow : t.live ? Palette.green : .white).frame(minWidth: 50 * u, alignment: .trailing)
                                    .help(t.at.formatted(date: .omitted, time: .shortened))
                            }
                        }
                        .frame(height: 36 * u).opacity(t.off ? 0.65 : 1).accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .card()
    }
    static func color(_ mode: String) -> Color {
        switch mode {
        case "TRAM", "CABLE_CAR": Palette.green
        case "BUS", "COACH": Palette.blue
        case "SUBWAY", "METRO", "FUNICULAR": Palette.violet
        case "FERRY": Palette.teal
        case "AIRPLANE": Palette.pink
        default: Palette.red
        }
    }
}

// MARK: - Radar

final class RadarFeed: Feed {
    @Published private(set) var planes: [Plane] = []
    @Published private(set) var city = City(label: "Lisbon", lat: 38.72, lon: -9.14)
    /// Nautical miles.
    var far: Double { Double(key.components(separatedBy: "#").last ?? "") ?? 50 }
    override var every: Double { 10 }
    override func load() async throws {
        let c = try await Here.find(key.components(separatedBy: "#")[0])
        // Two digits are a kilometre: near enough for a radar, and no more than it needs to know.
        let p = Plane.read(try await Web.json(String(format: "https://api.adsb.lol/v2/point/%.2f/%.2f/%d", locale: Locale(identifier: "en_US_POSIX"), c.lat, c.lon, Int(far)))).filter { !$0.lands }
        if c != city { city = c }
        if p != planes { planes = p }
    }
    override func fill() {
        planes = [("TAP81", 0.35, 0.2, 10600, 45), ("RYR6Q", -0.5, 0.5, 3200, 200), ("EZY19", 0.1, -0.55, 11200, 310), ("IBE31", -0.25, -0.3, 7600, 120), ("KLM90", 0.6, -0.15, 10900, 15), ("BAW5", -0.05, 0.75, 1500, 270)]
            .map { Plane(id: $0.0, call: $0.0, kind: "A320", lat: city.lat + $0.1, lon: city.lon + $0.2, height: Double($0.3), speed: 780, course: Double($0.4)) }
    }
}

private struct RadarTile: View {
    let feed: RadarFeed
    @State private var over: String?
    @Environment(\.unit) private var u
    @Environment(\.look) private var look
    var body: some View {
        Fed(feed: feed) { f in
            let c = look.accent ?? Palette.green
            GeometryReader { g in
                let d = min(g.size.width, g.size.height), mid = CGPoint(x: g.size.width / 2, y: g.size.height / 2), r = d / 2 - 4 * u
                ZStack {
                    ForEach(1..<4) { i in Circle().strokeBorder(c.opacity(0.28), lineWidth: 1).frame(width: r * 2 * CGFloat(i) / 3) }
                    Path { p in p.move(to: CGPoint(x: mid.x - r, y: mid.y)); p.addLine(to: CGPoint(x: mid.x + r, y: mid.y)); p.move(to: CGPoint(x: mid.x, y: mid.y - r)); p.addLine(to: CGPoint(x: mid.x, y: mid.y + r)) }.stroke(c.opacity(0.18), lineWidth: 1)
                    Looping(loop: "spin", speed: 0.22) { AngularGradient(stops: [.init(color: c.opacity(0), location: 0.72), .init(color: c.opacity(0.42), location: 1)], center: .center).clipShape(Circle()) }.frame(width: r * 2, height: r * 2)
                    ForEach(f.planes.prefix(60)) { p in
                        let k = Double(r) / (f.far * 1.852), x = (p.lon - f.city.lon) * 111.32 * cos(f.city.lat * .pi / 180) * k, y = (p.lat - f.city.lat) * 110.57 * k
                        if hypot(x, y) < Double(r) {
                            Image(systemName: "airplane").font(.system(size: (over == p.id ? 19 : 14) * u)).foregroundStyle(p.height > 8000 ? .white : p.height > 3000 ? Palette.yellow : Palette.orange).rotationEffect(.degrees(p.course - 90))
                                .padding(5 * u).contentShape(Circle()).onHover { over = $0 ? p.id : (over == p.id ? nil : over) }
                                .onTapGesture { if !f.sample { Apps.open(url: "https://globe.adsb.lol/?icao=" + p.id) } }
                                .position(x: mid.x + x, y: mid.y - y).animation(.easeInOut(duration: 1.2), value: p).help(p.call)
                        }
                    }
                    if let p = f.planes.first(where: { $0.id == over }) {
                        VStack(spacing: 1 * u) {
                            Text(p.call.nothing ?? p.id.uppercased()).font(.system(size: 13 * u, weight: .bold))
                            Text([p.kind.nothing, "\(Int(p.height).formatted()) m", "\(Int(p.speed)) km/h"].compactMap { $0 }.joined(separator: ", ")).font(.system(size: 11.5 * u)).monospacedDigit()
                        }
                        .lineLimit(1).padding(.horizontal, 10 * u).padding(.vertical, 5 * u).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 9 * u)).position(x: mid.x, y: g.size.height - 20 * u).allowsHitTesting(false)
                    } else if f.planes.isEmpty { Text("No planes").font(.system(size: 12.5 * u)).foregroundStyle(.quiet).position(x: mid.x, y: mid.y + r * 0.5) }
                }
            }
        }
        .card(12)
    }
}
