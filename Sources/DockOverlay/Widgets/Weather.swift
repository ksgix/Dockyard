// Weather from Open-Meteo (free, no API key), drawn as a live sky: the sun turns,
// clouds drift, rain and snow fall, storms flash, and the night has stars.
//
// City: `defaults write app.dockyard.tile.overlay city "Berlin"` (default: the time zone's city).
// °F:   `defaults write app.dockyard.tile.overlay fahrenheit -bool true`
// Try a sky without waiting for the weather: `defaults write app.dockyard.tile.overlay weatherDemo rain`
//   (clear, partly, cloudy, fog, rain, snow, storm; add "-night" for night, e.g. "clear-night").
import AppKit
import SwiftUI

enum Sky: String {
    case clear, partly, cloudy, fog, drizzle, rain, snow, storm

    init(code: Int) {
        switch code {
        case 0: self = .clear
        case 1, 2: self = .partly
        case 3: self = .cloudy
        case 45, 48: self = .fog
        case 51...57: self = .drizzle
        case 61...67, 80...82: self = .rain
        case 71...77, 85, 86: self = .snow
        case 95...99: self = .storm
        default: self = .cloudy
        }
    }

    var label: String {
        switch self {
        case .clear: "Clear"
        case .partly: "Partly cloudy"
        case .cloudy: "Cloudy"
        case .fog: "Fog"
        case .drizzle: "Drizzle"
        case .rain: "Rain"
        case .snow: "Snow"
        case .storm: "Thunderstorm"
        }
    }

    func symbol(isDay: Bool) -> String {
        switch self {
        case .clear: isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partly: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .storm: "cloud.bolt.rain.fill"
        }
    }
}

@MainActor
final class Weather: ObservableObject {
    struct Day: Identifiable {
        let id: String
        let date: Date
        let sky: Sky
        let high: Double
        let low: Double
    }

    @Published var city = ""
    @Published var temp: Double?
    @Published var feelsLike: Double?
    @Published var sky = Sky.clear
    @Published var isDay = true
    @Published var wind: Double = 0
    @Published var humidity: Double = 0
    @Published var days: [Day] = []
    @Published var error: String?
    private var place: (name: String, lat: Double, lon: Double)?
    private var lastFetch = Date.distantPast
    private var real = (sky: Sky.clear, isDay: true)   // the actual weather, under any demo sky

    var high: Double? { days.first?.high }
    var low: Double? { days.first?.low }

    func tick() {
        if Date().timeIntervalSince(lastFetch) >= 15 * 60 { refresh() }
        applyDemo()
    }

    private func applyDemo() {
        guard let demo = UserDefaults.standard.string(forKey: "weatherDemo") else {
            if sky != real.sky { sky = real.sky }
            if isDay != real.isDay { isDay = real.isDay }
            return
        }
        let parts = demo.split(separator: "-")
        if let s = Sky(rawValue: String(parts[0])), s != sky { sky = s }
        if isDay == parts.contains("night") { isDay.toggle() }
    }

    func refresh() {
        lastFetch = Date()
        let defaults = UserDefaults.standard
        let wanted = defaults.string(forKey: "city")
            ?? TimeZone.current.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") }
            ?? ""
        let fahrenheit = defaults.bool(forKey: "fahrenheit")
        Task {
            do {
                if place?.name != wanted { place = try await Self.geocode(wanted) }
                guard let place else { error = "Set a city"; return }
                city = place.name
                try await load(place.lat, place.lon, fahrenheit)
                error = nil
                applyDemo()
            } catch {
                self.error = "Weather offline"
                lastFetch = Date().addingTimeInterval(-14 * 60)   // retry in a minute
            }
        }
    }

    private func load(_ lat: Double, _ lon: Double, _ fahrenheit: Bool) async throws {
        struct R: Decodable {
            struct C: Decodable {
                let temperature_2m: Double, apparent_temperature: Double, weather_code: Int, is_day: Int
                let wind_speed_10m: Double, relative_humidity_2m: Double
            }
            struct D: Decodable {
                let time: [String], weather_code: [Int], temperature_2m_max: [Double], temperature_2m_min: [Double]
            }
            let current: C
            let daily: D
        }
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            .init(name: "latitude", value: String(lat)), .init(name: "longitude", value: String(lon)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            .init(name: "forecast_days", value: "6"), .init(name: "timezone", value: "auto"),
            .init(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
        ]
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        let r = try JSONDecoder().decode(R.self, from: data)
        temp = r.current.temperature_2m
        feelsLike = r.current.apparent_temperature
        real = (Sky(code: r.current.weather_code), r.current.is_day == 1)
        sky = real.sky
        isDay = real.isDay
        wind = r.current.wind_speed_10m
        humidity = r.current.relative_humidity_2m
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        days = r.daily.time.indices.map { i in
            Day(id: r.daily.time[i], date: df.date(from: r.daily.time[i]) ?? Date(), sky: Sky(code: r.daily.weather_code[i]),
                high: r.daily.temperature_2m_max[i], low: r.daily.temperature_2m_min[i])
        }
    }

    private static func geocode(_ name: String) async throws -> (name: String, lat: Double, lon: Double)? {
        struct R: Decodable { struct P: Decodable { let name: String; let latitude: Double; let longitude: Double }; let results: [P]? }
        guard !name.isEmpty else { return nil }
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comps.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "1")]
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        guard let p = try JSONDecoder().decode(R.self, from: data).results?.first else { return nil }
        return (name, p.latitude, p.longitude)
    }
}

// MARK: - The animated sky

struct SkyScene: View {
    let sky: Sky
    let isDay: Bool
    /// Where the sun or moon sits, as a fraction of the width.
    var sunX: CGFloat = 0.17

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            Canvas { g, size in
                draw(&g, size, ctx.date.timeIntervalSinceReferenceDate)
            }
        }
        .background(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
    }

    private var colors: [Color] {
        switch (sky, isDay) {
        case (.clear, true), (.partly, true): [Color(red: 0.20, green: 0.52, blue: 0.95), Color(red: 0.45, green: 0.75, blue: 1.0)]
        case (.clear, false), (.partly, false): [Color(red: 0.03, green: 0.05, blue: 0.18), Color(red: 0.12, green: 0.16, blue: 0.36)]
        case (.cloudy, true), (.fog, true): [Color(red: 0.45, green: 0.53, blue: 0.62), Color(red: 0.66, green: 0.72, blue: 0.78)]
        case (.snow, true): [Color(red: 0.55, green: 0.64, blue: 0.75), Color(red: 0.80, green: 0.85, blue: 0.92)]
        case (.storm, _): [Color(red: 0.10, green: 0.11, blue: 0.16), Color(red: 0.25, green: 0.26, blue: 0.33)]
        case (_, true): [Color(red: 0.24, green: 0.30, blue: 0.40), Color(red: 0.40, green: 0.47, blue: 0.56)]
        case (_, false): [Color(red: 0.07, green: 0.09, blue: 0.15), Color(red: 0.18, green: 0.21, blue: 0.28)]
        }
    }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let w = size.width, h = size.height
        switch sky {
        case .clear:
            isDay ? sun(&g, CGPoint(x: w * sunX, y: h * 0.48), h * 0.2, t) : night(&g, size, t)
        case .partly:
            isDay ? sun(&g, CGPoint(x: w * sunX, y: h * 0.42), h * 0.18, t) : night(&g, size, t)
            clouds(&g, size, t, count: 2, opacity: 0.9, speed: 4, scale: 0.55)
        case .cloudy:
            clouds(&g, size, t, count: 4, opacity: 0.85, speed: 5, scale: 0.6)
        case .fog:
            clouds(&g, size, t, count: 2, opacity: 0.5, speed: 3, scale: 0.6)
            fog(&g, size, t)
        case .drizzle:
            clouds(&g, size, t, count: 3, opacity: 0.75, speed: 4, scale: 0.55, top: true)
            rain(&g, size, t, drops: 18, speed: 0.9)
        case .rain:
            clouds(&g, size, t, count: 3, opacity: 0.7, speed: 5, scale: 0.55, top: true)
            rain(&g, size, t, drops: 40, speed: 1.6)
        case .snow:
            clouds(&g, size, t, count: 3, opacity: 0.8, speed: 3, scale: 0.55, top: true)
            snow(&g, size, t)
        case .storm:
            clouds(&g, size, t, count: 3, opacity: 0.55, speed: 6, scale: 0.6, top: true)
            rain(&g, size, t, drops: 45, speed: 1.9)
            lightning(&g, size, t)
        }
    }

    private func sun(_ g: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ t: Double) {
        // Soft glow that breathes, rays that turn.
        let glow = r * (2.6 + 0.25 * sin(t * 1.3))
        g.fill(Path(ellipseIn: CGRect(x: c.x - glow, y: c.y - glow, width: glow * 2, height: glow * 2)),
               with: .radialGradient(Gradient(colors: [Color.yellow.opacity(0.55), .clear]), center: c, startRadius: r * 0.5, endRadius: glow))
        var rays = Path()
        for i in 0..<10 {
            let a = Double(i) / 10 * 2 * .pi + t * 0.35
            rays.move(to: CGPoint(x: c.x + cos(a) * r * 1.35, y: c.y + sin(a) * r * 1.35))
            rays.addLine(to: CGPoint(x: c.x + cos(a) * r * 1.9, y: c.y + sin(a) * r * 1.9))
        }
        g.stroke(rays, with: .color(Color(red: 1, green: 0.85, blue: 0.3).opacity(0.9)), style: StrokeStyle(lineWidth: max(1, r * 0.16), lineCap: .round))
        g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
               with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.93, blue: 0.45), Color(red: 1, green: 0.7, blue: 0.15)]),
                                     startPoint: CGPoint(x: c.x, y: c.y - r), endPoint: CGPoint(x: c.x, y: c.y + r)))
    }

    private func night(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<22 {
            let x = Self.rand(i, 1) * size.width, y = Self.rand(i, 2) * size.height * 0.9
            let twinkle = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * (1 + Self.rand(i, 3) * 2) + Self.rand(i, 4) * 6))
            let d = 0.6 + Self.rand(i, 5) * 1.1
            g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(.white.opacity(twinkle)))
        }
        let r = size.height * 0.2, c = CGPoint(x: size.width * sunX, y: size.height * 0.45)
        var moon = g.resolve(Image(systemName: "moon.fill"))
        moon.shading = .color(Color(red: 1, green: 0.96, blue: 0.82))
        g.draw(moon, in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    private func clouds(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double, count: Int, opacity: Double,
                        speed: Double, scale: CGFloat, top: Bool = false) {
        let w = size.width, h = size.height
        var cloud = g.resolve(Image(systemName: "cloud.fill"))
        // Night clouds are lit only faintly.
        cloud.shading = .color(isDay ? .white.opacity(opacity) : Color(white: 0.75).opacity(opacity * 0.55))
        for i in 0..<count {
            let cw = h * scale * (1.4 + Self.rand(i, 7) * 0.8), ch = cw * 0.68
            let span = w + cw
            let x = (Self.rand(i, 8) * span + t * speed * (0.6 + Self.rand(i, 9))).truncatingRemainder(dividingBy: span) - cw
            let y = top ? -ch * 0.15 + Self.rand(i, 10) * h * 0.12 : h * (0.1 + Self.rand(i, 10) * 0.45)
            g.draw(cloud, in: CGRect(x: x, y: y, width: cw, height: ch))
        }
    }

    private func rain(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double, drops: Int, speed: Double) {
        let w = size.width, h = size.height, len = h * 0.16
        var path = Path()
        for i in 0..<drops {
            let fall = h * speed * (0.8 + Self.rand(i, 11) * 0.5)
            let y = (Self.rand(i, 12) * (h + len) + t * fall).truncatingRemainder(dividingBy: h + len) - len + h * 0.25
            let x = (Self.rand(i, 13) * w + y * 0.18).truncatingRemainder(dividingBy: w)
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x - len * 0.18, y: y + len))
        }
        g.stroke(path, with: .color(Color(red: 0.75, green: 0.85, blue: 1).opacity(0.8)), lineWidth: max(0.8, h * 0.025))
    }

    private func snow(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let w = size.width, h = size.height
        for i in 0..<30 {
            let fall = h * 0.25 * (0.6 + Self.rand(i, 14) * 0.6)
            let y = (Self.rand(i, 15) * h + t * fall).truncatingRemainder(dividingBy: h)
            let x = Self.rand(i, 16) * w + sin(t * 1.2 + Self.rand(i, 17) * 6) * h * 0.06
            let d = h * (0.035 + Self.rand(i, 18) * 0.035)
            g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(.white.opacity(0.95)))
        }
    }

    private func fog(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<4 {
            let y = size.height * (0.3 + CGFloat(i) * 0.17)
            let x = sin(t * 0.4 + Double(i) * 1.7) * size.width * 0.08
            g.fill(Path(roundedRect: CGRect(x: x - size.width * 0.1, y: y, width: size.width * 1.2, height: size.height * 0.08),
                        cornerRadius: size.height * 0.04), with: .color(.white.opacity(0.28)))
        }
    }

    private func lightning(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        // Two quick flashes every 5 seconds, plus a bolt.
        let phase = t.truncatingRemainder(dividingBy: 5)
        guard phase < 0.09 || (phase > 0.17 && phase < 0.27) else { return }
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.35)))
        var bolt = g.resolve(Image(systemName: "bolt.fill"))
        bolt.shading = .color(Color(red: 1, green: 0.95, blue: 0.5))
        let b = size.height * 0.55
        g.draw(bolt, in: CGRect(x: size.width * 0.62, y: size.height * 0.3, width: b * 0.6, height: b))
    }

    /// Stable pseudo-random number in 0..<1 for item i, so every frame agrees.
    static func rand(_ i: Int, _ salt: Int) -> CGFloat {
        let x = sin(Double(i * 127 + salt * 311) * 12.9898) * 43758.5453
        return CGFloat(x - x.rounded(.down))
    }
}

// MARK: - Views

struct WeatherWidget: View {
    @ObservedObject var w: Weather
    let s: CGFloat
    var body: some View {
        ZStack {
            SkyScene(sky: w.sky, isDay: w.isDay)
            // Darken the sides where the text sits, so it stays readable over clouds and snow.
            LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0.15), .init(color: .clear, location: 0.45),
                                   .init(color: .clear, location: 0.55), .init(color: .black.opacity(0.4), location: 0.95)],
                           startPoint: .leading, endPoint: .trailing)
            HStack(spacing: 4 * s) {
                Spacer(minLength: 0).frame(maxWidth: 30 * s)   // room for the sun or moon
                Text(w.temp.map { "\(Int($0.rounded()))°" } ?? "--")
                    .font(.system(size: 21 * s, weight: .semibold, design: .rounded)).monospacedDigit().fixedSize()
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 1 * s) {
                    Text(w.error ?? w.city).font(.system(size: 9.5 * s, weight: .semibold))
                    if let h = w.high, let l = w.low {
                        Text("H\(Int(h.rounded()))° L\(Int(l.rounded()))°").font(.system(size: 9 * s, weight: .medium)).monospacedDigit()
                            .opacity(0.85)
                    }
                }
                .lineLimit(1)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: 1.5 * s, y: 0.5 * s)
            .padding(.horizontal, 9 * s)
        }
        .clipShape(RoundedRectangle(cornerRadius: 11 * s, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11 * s, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
    }
}

struct WeatherDetail: View {
    @ObservedObject var w: Weather
    var body: some View {
        DetailCard(title: w.city.isEmpty ? "Weather" : w.city, action: ("Open Weather", { Apps.open("com.apple.weather") })) {
            ZStack(alignment: .bottomLeading) {
                SkyScene(sky: w.sky, isDay: w.isDay, sunX: 0.8)
                VStack(alignment: .leading, spacing: 0) {
                    Text(w.temp.map { "\(Int($0.rounded()))°" } ?? "--").font(.system(size: 44, weight: .semibold, design: .rounded))
                    Text(w.sky.label).font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.white).shadow(color: .black.opacity(0.4), radius: 2)
                .padding(12)
            }
            .frame(height: 118)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 14) {
                if let f = w.feelsLike { stat("thermometer.medium", "Feels \(Int(f.rounded()))°") }
                stat("wind", "\(Int(w.wind.rounded())) km/h")
                stat("humidity.fill", "\(Int(w.humidity.rounded()))%")
            }

            HStack(spacing: 0) {
                ForEach(w.days.prefix(5)) { d in
                    VStack(spacing: 5) {
                        Text(d.id == w.days.first?.id ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        Image(systemName: d.sky.symbol(isDay: true)).symbolRenderingMode(.multicolor).font(.system(size: 17)).frame(height: 20)
                        Text("\(Int(d.high.rounded()))°").font(.system(size: 12, weight: .semibold))
                        Text("\(Int(d.low.rounded()))°").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func stat(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol).font(.system(size: 11)).foregroundStyle(.secondary)
    }
}
