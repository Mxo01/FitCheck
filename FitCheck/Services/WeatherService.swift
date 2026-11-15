import Foundation
import CoreLocation
import MapKit

/// What the UI needs from the weather, decoupled from the provider's types so
/// views and the generator can be exercised without a network.
struct WeatherSnapshot: Equatable, Sendable {
    var temperature: Double
    var feelsLike: Double
    var high: Double
    var low: Double
    var precipitationChance: Double
    var windSpeed: Double
    var condition: String
    var symbolName: String
    var locationName: String
    var retrievedAt: Date

    /// "14°C overcast" — used in the saved-outfit meta line.
    var summary: String {
        "\(Int(temperature.rounded()))°C \(condition.lowercased())"
    }

    var temperatureLabel: String { "\(Int(temperature.rounded()))°" }
    var feelsLikeLabel: String { "\(Int(feelsLike.rounded()))°" }
    var highLowLabel: String { "\(Int(high.rounded()))° / \(Int(low.rounded()))°" }
    var precipitationLabel: String { "\(Int((precipitationChance * 100).rounded()))%" }
    var windLabel: String { "\(Int(windSpeed.rounded())) km/h" }

    /// A reading older than this stops describing the current conditions,
    /// though it is still worth more than none.
    private static let staleAfter: TimeInterval = 3 * 3600

    /// The prototype surfaces a warning banner once the reading goes stale.
    /// Kept as a `.now` convenience for the callers that only need a yes or no
    /// (RootView's scene-phase refresh); the sheet asks against its own clock.
    var isStale: Bool { isStale(at: .now) }

    /// Pure on purpose: a view can ask it against a ticking clock, and a test
    /// against any date, without either reaching for the wall clock again.
    func isStale(at now: Date) -> Bool {
        now.timeIntervalSince(retrievedAt) > Self.staleAfter
    }

    /// How far behind the clock the reading is, in the banner's wording.
    func ageLabel(at now: Date) -> String {
        let hours = Int(now.timeIntervalSince(retrievedAt) / 3600)
        return hours < 1 ? "just now" : "\(hours) hour\(hours == 1 ? "" : "s") old"
    }

    /// Set when this is a stand-in rather than a real reading, so the UI can
    /// say so instead of presenting invented numbers as fact.
    var isPlaceholder = false

    /// A mild, neutral day. Used so the closet, generation and every other
    /// screen stay usable when the forecast can't be read — the alternative
    /// was blocking the whole app behind it.
    static let placeholder = WeatherSnapshot(
        temperature: 16, feelsLike: 16, high: 19, low: 12,
        precipitationChance: 0, windSpeed: 8,
        condition: "Unknown", symbolName: "cloud",
        locationName: "", retrievedAt: .now, isPlaceholder: true
    )
}

enum WeatherFetchError: LocalizedError {
    case locationDenied
    case locationUnavailable
    case locationTimedOut
    case weatherUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .locationDenied:
            "Location access is off, so Fit Check can't read local conditions."
        case .locationUnavailable:
            "Couldn't determine your location."
        case .locationTimedOut:
            "Location took too long to answer. Check that Location Services is on and try again."
        case .weatherUnavailable(let reason):
            reason
        }
    }
}

/// The piece of CoreLocation the service actually needs, so a test can hand it
/// one that never answers instead of waiting on a real radio.
///
/// The permission status, the last fix the system already has, and the two
/// requests are the whole surface: everything else `CLLocationManager` offers
/// is either set once at init or delivered through the delegate.
protocol LocationFixRequester: AnyObject {
    var authorizationStatus: CLAuthorizationStatus { get }
    var recentLocation: CLLocation? { get }
    func requestWhenInUseAuthorization()
    func requestLocation()
}

extension CLLocationManager: LocationFixRequester {
    /// `location` is what the old staleness check read: a fix the system
    /// already holds is worth reusing while it is still recent.
    var recentLocation: CLLocation? { location }
}

/// Reads current conditions for the device's location from Open-Meteo.
///
/// This is the one thing in the app that talks to a server. WeatherKit would
/// keep it inside Apple's stack, but it needs a paid Apple Developer
/// membership to sign at all, which put the whole feature behind a
/// subscription. Open-Meteo needs no account and no key.
///
/// The trade is that a coordinate leaves the device. It is rounded to two
/// decimals — a little over a kilometre — before it goes anywhere, which is
/// far coarser than the fix itself and makes no practical difference to a
/// temperature reading.
///
/// Both the location fix and the forecast are per-request: the app has no
/// background modes and nothing is cached off-device.
@MainActor
@Observable
final class WeatherService: NSObject {
    private(set) var snapshot: WeatherSnapshot?
    private(set) var lastError: WeatherFetchError?
    private(set) var isLoading = false

    /// Always yields something usable: the real reading when there is one, a
    /// clearly-flagged neutral day otherwise. Generation reads this so the app
    /// never dead-ends on a missing forecast.
    var effectiveSnapshot: WeatherSnapshot { snapshot ?? .placeholder }

    private let locationManager: any LocationFixRequester
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?
    /// The deadline racing a pending fix, if any.
    private var locationTimeoutTask: Task<Void, Never>?
    /// The refresh in flight, if any. Callers arriving meanwhile wait on it
    /// instead of starting a second one.
    private var inFlight: Task<Void, Never>?
    /// Identifies which `refresh()` installed `inFlight`, so the call that owns
    /// the slot is the only one that clears it.
    private var inFlightOwner: UUID?

    /// Whether a refresh is in flight. A read-only view of the slot above, so
    /// the shared-fetch rule can be observed without watching the spinner.
    var isRefreshing: Bool { inFlight != nil }

    /// How long a fix is given before the fetch gives up on it.
    ///
    /// A fix normally lands in a second or two. The wait needs a ceiling all
    /// the same: the permission prompt can be left unanswered, and indoors the
    /// radio can stay without a sky view, and neither callback ever arrives.
    /// Twelve seconds is well past a slow first fix and short enough that
    /// nobody reads the sheet as frozen.
    private let locationTimeout: Duration

    init(
        location: any LocationFixRequester = CLLocationManager(),
        deadline: Duration = .seconds(12)
    ) {
        locationManager = location
        locationTimeout = deadline
        super.init()
        // Only a real manager has a delegate to wire and an accuracy to set; a
        // stand-in answers the requests itself.
        if let manager = location as? CLLocationManager {
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyKilometer
        }
    }

    /// Reads the forecast again. Concurrent calls share one fetch.
    ///
    /// Launch and a first tap on Style Me both refresh, and while the
    /// location prompt is up the two overlap. A second fetch used to replace
    /// the first's pending location continuation, which then never resumed —
    /// its task hung for good and the spinner went out early under it.
    func refresh() async {
        if let inFlight {
            await inFlight.value
            return
        }

        let owner = UUID()
        inFlightOwner = owner
        let task = Task { await fetch() }
        inFlight = task

        // Whatever `fetch()` does — return, be cancelled, or one day let an
        // error escape — this caller settles the slot exactly once, and `defer`
        // is what makes that true on every exit path. The owner check keeps a
        // later refresh's task from being wiped by an earlier one unwinding.
        defer {
            if inFlightOwner == owner {
                inFlight = nil
                inFlightOwner = nil
            }
        }

        await task.value
    }

    private func fetch() async {
        isLoading = true
        defer { isLoading = false }

        do {
            let location = try await currentLocation()
            let reading = try await OpenMeteo.current(at: location.coordinate)
            let placeName = await reverseGeocode(location)

            snapshot = WeatherSnapshot(
                temperature: reading.temperature,
                feelsLike: reading.feelsLike,
                high: reading.high,
                low: reading.low,
                precipitationChance: reading.precipitationChance,
                windSpeed: reading.windSpeed,
                condition: reading.condition,
                symbolName: reading.symbolName,
                locationName: placeName,
                retrievedAt: .now
            )
            lastError = nil
        } catch let error as WeatherFetchError {
            lastError = error
        } catch {
            lastError = .weatherUnavailable(error.localizedDescription)
        }
    }

    /// "Pisa, Italy". Uses MapKit's request type — `CLGeocoder` is deprecated
    /// as of iOS 26. A failure here is not fatal: the sheet just omits the
    /// place name.
    private func reverseGeocode(_ location: CLLocation) async -> String {
        guard let request = MKReverseGeocodingRequest(location: location) else { return "" }
        guard let item = try? await request.mapItems.first else { return "" }

        let address = item.address
        return [address?.shortAddress, item.name]
            .compactMap(\.self)
            .first ?? ""
    }

    private func currentLocation() async throws -> CLLocation {
        let status = locationManager.authorizationStatus
        switch status {
        case .denied, .restricted:
            throw WeatherFetchError.locationDenied
        case .notDetermined:
            break
        default:
            if let existing = locationManager.recentLocation,
               existing.timestamp.timeIntervalSinceNow > -600 {
                return existing
            }
        }

        return try await withCheckedThrowingContinuation { continuation in
            locationContinuation = continuation
            // The deadline goes up before the request: a continuation left
            // waiting on a callback that never comes used to hang this fetch
            // for good, with the pill spinning and the sheet on "Reading
            // conditions".
            scheduleLocationTimeout()

            if status == .notDetermined {
                // Ask, and let the answer drive the rest: the authorisation
                // callback requests the fix once allowed, or fails this
                // continuation if refused. Requesting a fix straight away, as
                // before, failed before the user had answered — and the fix
                // that followed their "Allow" then had nobody waiting for it.
                locationManager.requestWhenInUseAuthorization()
            } else {
                locationManager.requestLocation()
            }
        }
    }

    private func scheduleLocationTimeout() {
        locationTimeoutTask?.cancel()
        // Read the deadline here: a task body reaching back for it through
        // `self` would be reading whatever the property holds by then.
        let deadline = locationTimeout
        locationTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: deadline)
            // A cancelled sleep returns at once; the deadline is over because
            // the fix already landed, so there is nothing to fail.
            guard !Task.isCancelled else { return }
            self?.resumeLocation(with: .failure(WeatherFetchError.locationTimedOut))
        }
    }

    /// The only way a pending fix ends, whichever side won the race. Clearing
    /// the continuation first is what makes a late callback a no-op, and
    /// cancelling the deadline here is what keeps a handled fix from leaving a
    /// task behind to fire into an empty slot.
    ///
    /// Internal rather than private so a test can deliver a fix nobody is
    /// waiting for and prove it is inert.
    func resumeLocation(with result: Result<CLLocation, Error>) {
        guard let continuation = locationContinuation else { return }
        locationContinuation = nil
        locationTimeoutTask?.cancel()
        locationTimeoutTask = nil
        continuation.resume(with: result)
    }
}

extension WeatherService: CLLocationManagerDelegate {
    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        guard let location = locations.last else { return }
        Task { @MainActor in resumeLocation(with: .success(location)) }
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        Task { @MainActor in
            resumeLocation(with: .failure(WeatherFetchError.locationUnavailable))
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Read the status here rather than capturing `manager` itself —
        // CLLocationManager is not Sendable, so it must not cross into the
        // MainActor task.
        let status = manager.authorizationStatus
        Task { @MainActor in
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                // Only on someone's behalf: this callback also fires when the
                // manager is created, with nobody waiting on a fix.
                if locationContinuation != nil { locationManager.requestLocation() }
            case .denied, .restricted:
                resumeLocation(with: .failure(WeatherFetchError.locationDenied))
            default:
                break
            }
        }
    }
}

// MARK: - Open-Meteo

/// The forecast provider. Free, keyless, and asked for metric units outright
/// so nothing here has to convert.
enum OpenMeteo {

    struct Reading: Sendable {
        var temperature: Double
        var feelsLike: Double
        var high: Double
        var low: Double
        var precipitationChance: Double
        var windSpeed: Double
        var condition: String
        var symbolName: String
    }

    static func current(at coordinate: CLLocationCoordinate2D) async throws -> Reading {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            // Two decimals is a little over a kilometre. The reading is
            // identical at that resolution and the request carries less.
            .init(name: "latitude", value: String(format: "%.2f", coordinate.latitude)),
            .init(name: "longitude", value: String(format: "%.2f", coordinate.longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "wind_speed_unit", value: "kmh"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "1")
        ]

        guard let url = components.url else {
            throw WeatherFetchError.weatherUnavailable("Couldn't build the forecast request.")
        }

        let (data, response) = try await URLSession.shared.data(from: url)

        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw WeatherFetchError.weatherUnavailable(
                "The weather service answered with an error (\(code))."
            )
        }

        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let sky = Sky(code: payload.current.weatherCode, isDay: payload.current.isDay == 1)

        return Reading(
            temperature: payload.current.temperature,
            feelsLike: payload.current.feelsLike,
            high: payload.daily.high.first ?? payload.current.temperature,
            low: payload.daily.low.first ?? payload.current.temperature,
            // Reported as a percentage, and absent when the model has nothing
            // to say about the day.
            precipitationChance: Double(payload.daily.precipitationChance.first.flatMap { $0 } ?? 0) / 100,
            windSpeed: payload.current.windSpeed,
            condition: sky.label,
            symbolName: sky.symbolName
        )
    }

    // MARK: Wire format

    private struct Payload: Decodable {
        let current: Current
        let daily: Daily

        struct Current: Decodable {
            let temperature: Double
            let feelsLike: Double
            let weatherCode: Int
            let windSpeed: Double
            let isDay: Int

            enum CodingKeys: String, CodingKey {
                case temperature = "temperature_2m"
                case feelsLike = "apparent_temperature"
                case weatherCode = "weather_code"
                case windSpeed = "wind_speed_10m"
                case isDay = "is_day"
            }
        }

        struct Daily: Decodable {
            let high: [Double]
            let low: [Double]
            let precipitationChance: [Int?]

            enum CodingKeys: String, CodingKey {
                case high = "temperature_2m_max"
                case low = "temperature_2m_min"
                case precipitationChance = "precipitation_probability_max"
            }
        }
    }

    /// WMO weather codes, which is how Open-Meteo describes the sky, mapped to
    /// wording and an SF Symbol. WeatherKit handed both over ready-made.
    struct Sky {
        let label: String
        let symbolName: String

        init(code: Int, isDay: Bool) {
            switch code {
            case 0:
                label = "Clear"
                symbolName = isDay ? "sun.max" : "moon.stars"
            case 1:
                label = "Mainly clear"
                symbolName = isDay ? "sun.max" : "moon.stars"
            case 2:
                label = "Partly cloudy"
                symbolName = isDay ? "cloud.sun" : "cloud.moon"
            case 3:
                label = "Overcast"
                symbolName = "cloud"
            case 45, 48:
                label = "Fog"
                symbolName = "cloud.fog"
            case 51, 53, 55:
                label = "Drizzle"
                symbolName = "cloud.drizzle"
            case 56, 57:
                label = "Freezing drizzle"
                symbolName = "cloud.sleet"
            case 61, 63:
                label = "Rain"
                symbolName = "cloud.rain"
            case 65:
                label = "Heavy rain"
                symbolName = "cloud.heavyrain"
            case 66, 67:
                label = "Freezing rain"
                symbolName = "cloud.sleet"
            case 71, 73, 75, 77:
                label = "Snow"
                symbolName = "cloud.snow"
            case 80, 81:
                label = "Rain showers"
                symbolName = "cloud.rain"
            case 82:
                label = "Heavy showers"
                symbolName = "cloud.heavyrain"
            case 85, 86:
                label = "Snow showers"
                symbolName = "cloud.snow"
            case 95:
                label = "Thunderstorm"
                symbolName = "cloud.bolt.rain"
            case 96, 99:
                label = "Thunderstorm with hail"
                symbolName = "cloud.bolt.rain"
            default:
                label = "Unknown"
                symbolName = "cloud"
            }
        }
    }
}
