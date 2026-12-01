import CoreLocation
import Foundation

/// Current weather from Open-Meteo (free, no key) for your location or a city you type.
@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    struct Place: Codable, Equatable {
        var name: String
        var lat: Double
        var lon: Double
        /// ISO country code ("EG"), for the prayer method mosques use there.
        var country: String?
    }

    enum Status { case idle, loading, ready, needsCity, failed }

    @Published private(set) var place: Place?
    @Published private(set) var temperature: Double?
    @Published private(set) var high: Double?
    @Published private(set) var low: Double?
    @Published private(set) var code: Int?
    @Published private(set) var isDay = true
    @Published private(set) var status: Status = .idle

    var onPlaceChange: ((Place) -> Void)?

    private let manager = CLLocationManager()
    private var timer: Timer?

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: "halo.place"),
           let saved = try? JSONDecoder().decode(Place.self, from: data) {
            place = saved
        }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        let t = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.fetch() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        start()
    }

    func start() {
        if place != nil { fetch() }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            if place == nil { status = .needsCity }
        default:
            manager.requestLocation()
        }
    }

    /// Looks a city up by name (Open-Meteo geocoding) and uses it.
    func setCity(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let query = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(query)&count=1&format=json") else { return }
        status = .loading
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let result = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let first = (result?["results"] as? [[String: Any]])?.first
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard let first, let lat = first["latitude"] as? Double, let lon = first["longitude"] as? Double else {
                        self.status = .needsCity
                        return
                    }
                    self.use(Place(name: first["name"] as? String ?? trimmed, lat: lat, lon: lon,
                                   country: first["country_code"] as? String))
                }
            }
        }.resume()
    }

    func forgetCity() {
        UserDefaults.standard.removeObject(forKey: "halo.place")
        place = nil
        temperature = nil
        status = .needsCity
        start()
    }

    private func use(_ newPlace: Place) {
        place = newPlace
        if let data = try? JSONEncoder().encode(newPlace) {
            UserDefaults.standard.set(data, forKey: "halo.place")
        }
        onPlaceChange?(newPlace)
        fetch()
    }

    func fetch() {
        guard let place else { return }
        // Two decimals (~1 km) is plenty for weather.
        let lat = String(format: "%.2f", place.lat), lon = String(format: "%.2f", place.lon)
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1") else { return }
        if temperature == nil { status = .loading }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard let json, let current = json["current"] as? [String: Any] else {
                        self.status = self.temperature == nil ? .failed : .ready
                        return
                    }
                    self.temperature = (current["temperature_2m"] as? NSNumber)?.doubleValue
                    self.code = (current["weather_code"] as? NSNumber)?.intValue
                    self.isDay = ((current["is_day"] as? NSNumber)?.intValue ?? 1) == 1
                    let daily = json["daily"] as? [String: Any]
                    self.high = ((daily?["temperature_2m_max"] as? [NSNumber])?.first)?.doubleValue
                    self.low = ((daily?["temperature_2m_min"] as? [NSNumber])?.first)?.doubleValue
                    self.status = .ready
                }
            }
        }.resume()
    }

    /// Sample weather for screenshots; not saved.
    func loadDemo() {
        place = Place(name: "Cairo", lat: 30.0444, lon: 31.2357, country: "EG")
        temperature = 24
        high = 27
        low = 15
        code = 1
        isDay = true
        status = .ready
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                switch status {
                case .notDetermined: break
                case .denied, .restricted:
                    if self.place == nil { self.status = .needsCity }
                default:
                    self.manager.requestLocation()
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        CLGeocoder().reverseGeocodeLocation(location) { placemarks, _ in
            let name = placemarks?.first?.locality ?? placemarks?.first?.administrativeArea ?? "Here"
            let country = placemarks?.first?.isoCountryCode
            let coordinate = location.coordinate
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let new = Place(name: name, lat: coordinate.latitude, lon: coordinate.longitude, country: country)
                    // Only switch when we moved more than a few km (or the saved place lacks its country).
                    if let old = self.place, abs(old.lat - new.lat) < 0.05, abs(old.lon - new.lon) < 0.05,
                       old.country != nil || country == nil {
                        self.fetch()
                    } else {
                        self.use(new)
                    }
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if self.place == nil { self.status = .needsCity }
            }
        }
    }

    // MARK: Presentation

    var symbol: String {
        guard let code else { return "cloud.sun.fill" }
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    var condition: String {
        guard let code else { return "" }
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Cloudy"
        case 45, 48: return "Fog"
        case 51...57: return "Drizzle"
        case 61...67, 80...82: return "Rain"
        case 71...77, 85, 86: return "Snow"
        case 95...99: return "Thunderstorm"
        default: return ""
        }
    }
}
