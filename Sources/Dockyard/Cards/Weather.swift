// Weather from Open-Meteo (free, no API key), drawn as a live sky: the sun turns,
// clouds drift, rain and snow fall, storms flash, and the night has stars.
//
// City and units: Settings → Weather (default: the city of your time zone).
// Try a sky without waiting for the weather (Dockyard's defaults domain):
//   defaults write <bundle id> weatherDemo rain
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
        guard !Demo.isOn else { return }
        lastFetch = Date()
        let c = ConfigStore.shared.config
        let wanted = c.weatherCity.isEmpty
            ? TimeZone.current.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? ""
            : c.weatherCity
        let fahrenheit = c.useFahrenheit
        Task {
            do {
                if let lat = c.weatherLat, let lon = c.weatherLon, !c.weatherCity.isEmpty {
                    place = (wanted, lat, lon)
                } else if place?.name != wanted {
                    place = try await Self.geocode(wanted)
                }
                guard let place else { error = "Set a city"; return }
                city = place.name.components(separatedBy: ",").first ?? place.name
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
            // ECMWF's model tracks Apple Weather closely in Europe; Open-Meteo's default
            // "best match" can be a few degrees off.
            .init(name: "models", value: "ecmwf_ifs025"),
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
        let count = min(r.daily.time.count, r.daily.weather_code.count, r.daily.temperature_2m_max.count, r.daily.temperature_2m_min.count)
        days = (0..<count).map { i in
            Day(id: r.daily.time[i], date: df.date(from: r.daily.time[i]) ?? Date(), sky: Sky(code: r.daily.weather_code[i]),
                high: r.daily.temperature_2m_max[i], low: r.daily.temperature_2m_min[i])
        }
    }

    struct Place: Decodable, Identifiable, Hashable {
        let id: Int
        let name: String
        let latitude: Double
        let longitude: Double
        let country: String?
        let admin1: String?
        var label: String { [name, admin1, country].compactMap { $0 }.joined(separator: ", ") }
    }

    /// City search for Settings → Weather.
    static func search(_ query: String) async -> [Place] {
        struct R: Decodable { let results: [Place]? }
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comps.queryItems = [.init(name: "name", value: query), .init(name: "count", value: "8")]
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let r = try? JSONDecoder().decode(R.self, from: data) else { return [] }
        return r.results ?? []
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

// The animated sky (SkyScene) lives in Sky.swift.

// MARK: - Views

struct WeatherDetail: View {
    @ObservedObject var w: Weather
    var body: some View {
        DetailCard(title: w.city.isEmpty ? "Weather" : w.city, action: ("Open Weather", { Apps.open("com.apple.weather") })) {
            ZStack(alignment: .bottomLeading) {
                SkyScene(sky: w.sky, isDay: w.isDay, sunX: 0.8, corner: 12)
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
