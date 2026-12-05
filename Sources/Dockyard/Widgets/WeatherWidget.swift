import SwiftUI

/// Weather from Open-Meteo (free, no API key).
@MainActor
final class WeatherStore: ObservableObject {
    static let shared = WeatherStore()

    struct Day: Identifiable {
        let id: String
        let date: Date
        let code: Int
        let high: Double
        let low: Double
    }

    @Published var temp: Double?
    @Published var feelsLike: Double?
    @Published var code = 0
    @Published var isDay = true
    @Published var wind: Double = 0
    @Published var humidity: Double = 0
    @Published var days: [Day] = []
    @Published var error: String?
    @Published var updated: Date?

    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private struct Response: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let apparent_temperature: Double
            let weather_code: Int
            let wind_speed_10m: Double
            let relative_humidity_2m: Double
            let is_day: Int
        }
        struct Daily: Decodable {
            let time: [String]
            let weather_code: [Int]
            let temperature_2m_max: [Double]
            let temperature_2m_min: [Double]
        }
        let current: Current
        let daily: Daily
    }

    func refresh() {
        let c = ConfigStore.shared.config
        guard let lat = c.weatherLat, let lon = c.weatherLon else {
            error = "Choose a city in Settings → Weather."
            return
        }
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            .init(name: "latitude", value: String(lat)),
            .init(name: "longitude", value: String(lon)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,relative_humidity_2m,is_day"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "6"),
            .init(name: "temperature_unit", value: c.useFahrenheit ? "fahrenheit" : "celsius"),
        ]
        guard let url = comps.url else { return }
        Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                let r = try JSONDecoder().decode(Response.self, from: data)
                temp = r.current.temperature_2m
                feelsLike = r.current.apparent_temperature
                code = r.current.weather_code
                isDay = r.current.is_day == 1
                wind = r.current.wind_speed_10m
                humidity = r.current.relative_humidity_2m
                let df = DateFormatter()
                df.dateFormat = "yyyy-MM-dd"
                days = r.daily.time.indices.map { i in
                    Day(id: r.daily.time[i],
                        date: df.date(from: r.daily.time[i]) ?? Date(),
                        code: r.daily.weather_code[i],
                        high: r.daily.temperature_2m_max[i],
                        low: r.daily.temperature_2m_min[i])
                }
                error = nil
                updated = Date()
            } catch {
                self.error = "Couldn't load weather: \(error.localizedDescription)"
            }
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

    static func search(_ query: String) async -> [Place] {
        struct R: Decodable { let results: [Place]? }
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comps.queryItems = [.init(name: "name", value: query), .init(name: "count", value: "8")]
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let r = try? JSONDecoder().decode(R.self, from: data) else { return [] }
        return r.results ?? []
    }

    static func symbol(_ code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 80...82: "cloud.heavyrain.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    static func describe(_ code: Int) -> String {
        switch code {
        case 0: "Clear"
        case 1: "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Overcast"
        case 45, 48: "Fog"
        case 51...57: "Drizzle"
        case 61...67: "Rain"
        case 71...77: "Snow"
        case 80...82: "Showers"
        case 85, 86: "Snow showers"
        case 95...99: "Thunderstorm"
        default: "—"
        }
    }
}

struct WeatherWidget: View {
    @ObservedObject private var w = WeatherStore.shared

    var body: some View {
        WidgetTile(title: "Weather") {
            HStack(spacing: 5) {
                Image(systemName: WeatherStore.symbol(w.code, isDay: w.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 20))
                Text(w.temp.map { "\(Int($0.rounded()))°" } ?? "--")
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
            }
        } detail: {
            WeatherDetail()
        }
        .onAppear { w.start() }
    }
}

private struct WeatherDetail: View {
    @ObservedObject private var w = WeatherStore.shared
    @ObservedObject private var store = ConfigStore.shared

    var body: some View {
        if let error = w.error, w.temp == nil {
            SetupHint(message: error)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: WeatherStore.symbol(w.code, isDay: w.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 40))
                    VStack(alignment: .leading) {
                        Text(w.temp.map { "\(Int($0.rounded()))°" } ?? "--").font(.system(size: 32, weight: .semibold))
                        Text("\(WeatherStore.describe(w.code)) · \(store.config.weatherCity)")
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                HStack(spacing: 16) {
                    Label("Feels \(Int((w.feelsLike ?? 0).rounded()))°", systemImage: "thermometer.medium")
                    Label("\(Int(w.wind)) km/h", systemImage: "wind")
                    Label("\(Int(w.humidity))%", systemImage: "humidity")
                }
                .font(.caption).foregroundStyle(.secondary)
                Divider()
                ForEach(w.days) { d in
                    HStack {
                        Text(d.date, format: .dateTime.weekday(.abbreviated)).frame(width: 40, alignment: .leading)
                        Image(systemName: WeatherStore.symbol(d.code)).symbolRenderingMode(.multicolor).frame(width: 24)
                        Spacer()
                        Text("\(Int(d.low.rounded()))°").foregroundStyle(.secondary).monospacedDigit()
                        Text("\(Int(d.high.rounded()))°").monospacedDigit().frame(width: 34, alignment: .trailing)
                    }
                    .font(.callout)
                }
                if let u = w.updated {
                    Text("Updated \(Fmt.relative.localizedString(for: u, relativeTo: Date()))")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }
}
