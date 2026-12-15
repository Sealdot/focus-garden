#if os(macOS)
import AppKit
import CoreLocation
import Combine

enum SkyWeather: CaseIterable {
    case clear, partlyCloudy, overcast, fog, rain, snow, storm

    init?(code: Int) {
        switch code {
        case 0, 1: self = .clear
        case 2: self = .partlyCloudy
        case 3: self = .overcast
        case 45, 48: self = .fog
        case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82: self = .rain
        case 71, 73, 75, 77, 85, 86: self = .snow
        case 95, 96, 99: self = .storm
        default: return nil
        }
    }

    var name: String {
        switch self {
        case .clear: return tr("晴", "Clear")
        case .partlyCloudy: return tr("多云", "Partly cloudy")
        case .overcast: return tr("阴", "Overcast")
        case .fog: return tr("雾", "Fog")
        case .rain: return tr("雨", "Rain")
        case .snow: return tr("雪", "Snow")
        case .storm: return tr("雷雨", "Thunderstorm")
        }
    }
}

struct WeatherReading: Decodable {
    private struct Current: Decodable {
        let time: TimeInterval
        let weather_code: Int
    }
    private let current: Current

    func condition(at date: Date) -> SkyWeather? {
        guard (-300...3600).contains(date.timeIntervalSince1970 - current.time) else { return nil }
        return SkyWeather(code: current.weather_code)
    }

    static func url(for site: SkySite) -> URL {
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        url.queryItems = [
            URLQueryItem(name: "latitude", value: String(site.latitude)),
            URLQueryItem(name: "longitude", value: String(site.longitude)),
            URLQueryItem(name: "current", value: "weather_code"),
            URLQueryItem(name: "timeformat", value: "unixtime")
        ]
        return url.url!
    }

    static func fetch(_ site: SkySite) async throws -> WeatherReading {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url(for: site))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}

/// Shared by the desktop and its menu preview. Only the switch is persisted.
/// No location request on first launch, and no network activity on animation ticks.
@MainActor final class LocalWeather: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    static let shared = LocalWeather()
    private let defaults: UserDefaults
    private let makeManager: () -> CLLocationManager
    private let fetch: (SkySite) async throws -> WeatherReading
    private let key = "shijing.brew.localWeather"
    @Published private(set) var enabled: Bool
    @Published private(set) var site: SkySite?
    @Published private(set) var reading: WeatherReading?
    @Published private(set) var status: Status = .idle
    enum Status { case idle, locating, denied, unavailable, loading, offline, ready }
    private var manager: CLLocationManager?
    private var request: Task<Void, Never>?
    private var timer: Timer?
    private var wake: AnyCancellable?
    private var lastAttempt = Date.distantPast

    init(defaults: UserDefaults = LibraryProfile.defaults,
         makeManager: @escaping () -> CLLocationManager = { CLLocationManager() },
         fetch: @escaping (SkySite) async throws -> WeatherReading = WeatherReading.fetch) {
        self.makeManager = makeManager
        self.fetch = fetch
        self.defaults = defaults
        enabled = defaults.bool(forKey: key)
        super.init()
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: key)
        if value { start(userInitiated: true) } else { stop() }
    }

    func start(userInitiated: Bool = false) {
        guard enabled, manager == nil else { return }
        let manager = makeManager()
        self.manager = manager
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.delegate = self
        // macOS asks permission on the first requestLocation(). A reset of
        // system consent should never produce an unsolicited prompt at startup.
        if manager.authorizationStatus == .notDetermined && !userInitiated {
            setEnabled(false)
            return
        }
        locate()
        timer = Timer.scheduledTimer(withTimeInterval: 20 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshIfNeeded() }
        }
        timer?.tolerance = 60
        wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.refreshIfNeeded() }
    }

    func stop() {
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
        timer?.invalidate()
        timer = nil
        wake = nil
        clear()
        status = .idle
    }

    private func clear() {
        request?.cancel()
        request = nil
        site = nil
        reading = nil
    }

    private func refreshIfNeeded() {
        let elapsed = Date().timeIntervalSince(lastAttempt)
        guard elapsed >= 15 * 60 || elapsed < 0 else { return }
        if elapsed > 3600 || elapsed < 0 { clear() }
        locate()
    }

    private func locate() {
        guard let manager, enabled else { return }
        switch manager.authorizationStatus {
        case .denied, .restricted:
            clear()
            status = .denied
        case .notDetermined where status != .idle:
            setEnabled(false)
        default:
            lastAttempt = Date()
            status = .locating
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard self.manager === manager else { return }
        switch manager.authorizationStatus {
        case .restricted, .denied:
            clear()
            status = .denied
        case .notDetermined:
            if status != .locating { setEnabled(false) }
        default:
            if status == .denied || status == .unavailable { locate() }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard self.manager === manager else { return }
        clear()
        status = (error as? CLError)?.code == .denied ? .denied : .unavailable
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard self.manager === manager, enabled, status == .locating else { return }
        guard let fix = locations.last, fix.horizontalAccuracy >= 0,
              abs(fix.timestamp.timeIntervalSinceNow) < 15 * 60,
              let cell = SkySite(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude) else {
            clear()
            status = .unavailable
            return
        }
        if site != cell { clear() }
        site = cell
        status = .loading
        request?.cancel()
        request = Task { [weak self, fetch] in
            guard !Task.isCancelled else { return }
            let update = try? await fetch(cell)
            guard !Task.isCancelled, let self, self.site == cell else { return }
            if let update, update.condition(at: Date()) != nil {
                self.reading = update
                self.status = .ready
            } else {
                self.reading = nil
                self.status = .offline
            }
        }
    }

    var summary: String {
        switch status {
        case .idle: return tr("使用大致位置", "Approx. location")
        case .locating: return tr("正在定位…", "Locating…")
        case .denied: return tr("请在系统设置允许定位", "Allow in System Settings")
        case .unavailable: return tr("定位不可用", "No location")
        case .loading: return tr("正在更新…", "Updating…")
        case .offline: return tr("天气暂不可用", "Weather offline")
        case .ready: return reading?.condition(at: Date())?.name ?? tr("等待更新", "Waiting")
        }
    }
}
#endif
