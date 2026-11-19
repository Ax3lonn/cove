import Foundation
import Combine

@MainActor
public final class WeatherService: ObservableObject {
    @Published public private(set) var current: WeatherNow?
    public var city: String {
        didSet { if city != oldValue, started, enabled { refreshNow() } }
    }
    /// Kapalıyken zamanlayıcı ve ağ erişimi durur.
    public var enabled: Bool = true {
        didSet {
            guard enabled != oldValue, started else { return }
            if enabled { activate() } else { deactivate() }
        }
    }

    private var started = false
    private var timer: Timer?
    private var task: Task<Void, Never>?
    private let defaultsKey = "cove.weather.geocode"

    public init(city: String = "İstanbul") { self.city = city }

    public func start() {
        guard !started else { return }
        started = true
        if enabled { activate() }
    }

    private func activate() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshNow() }
        }
        refreshNow()
    }

    private func deactivate() {
        timer?.invalidate(); timer = nil
        task?.cancel(); task = nil
        current = nil
    }

    private func refreshNow() {
        guard enabled else { return }
        task?.cancel()
        let requested = city
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            guard let geo = await self.resolve(requested) else { return }
            guard let w = await Self.fetch(geo) else { return }
            guard !Task.isCancelled, self.city == requested else { return }
            self.current = w
        }
    }

    private struct Geo: Codable { var query: String; var name: String; var lat: Double; var lon: Double }

    private func resolve(_ query: String) async -> Geo? {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let g = try? JSONDecoder().decode(Geo.self, from: data), g.query == query { return g }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: query), .init(name: "count", value: "1"), .init(name: "language", value: "tr")]
        guard let url = c.url, let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = (obj["results"] as? [[String: Any]])?.first,
              let lat = r["latitude"] as? Double, let lon = r["longitude"] as? Double else { return nil }
        let g = Geo(query: query, name: (r["name"] as? String) ?? query, lat: lat, lon: lon)
        if let d = try? JSONEncoder().encode(g) { UserDefaults.standard.set(d, forKey: defaultsKey) }
        return g
    }

    private static func fetch(_ g: Geo) async -> WeatherNow? {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [.init(name: "latitude", value: String(g.lat)), .init(name: "longitude", value: String(g.lon)),
                        .init(name: "current", value: "temperature_2m,weather_code,is_day")]
        guard let url = c.url, let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cur = obj["current"] as? [String: Any],
              let temp = (cur["temperature_2m"] as? NSNumber)?.doubleValue,
              let code = (cur["weather_code"] as? NSNumber)?.intValue else { return nil }
        let day = ((cur["is_day"] as? NSNumber)?.intValue ?? 1) == 1
        return WeatherNow(city: g.name, temperatureC: temp, sfSymbol: symbol(code: code, day: day))
    }

    /// WMO hava kodu -> SF Symbol
    static func symbol(code: Int, day: Bool) -> String {
        switch code {
        case 0, 1: return day ? "sun.max" : "moon.stars"
        case 2: return day ? "cloud.sun" : "cloud.moon"
        case 3: return "cloud"
        case 45, 48: return "cloud.fog"
        case 51, 53, 55, 56, 57: return "cloud.drizzle"
        case 61, 63: return "cloud.rain"
        case 65: return "cloud.heavyrain"
        case 66, 67: return "cloud.sleet"
        case 71, 73, 75, 77: return "cloud.snow"
        case 80: return day ? "cloud.sun.rain" : "cloud.moon.rain"
        case 81, 82: return "cloud.heavyrain"
        case 85, 86: return "cloud.snow"
        case 95: return "cloud.bolt"
        case 96, 99: return "cloud.bolt.rain"
        default: return day ? "cloud.sun" : "cloud.moon"
        }
    }
}
