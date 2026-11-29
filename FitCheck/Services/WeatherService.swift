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

    /// The sky in the wearer's language, for the screens that show it.
    ///
    /// The provider answers the condition in English — Open-Meteo's WMO
    /// vocabulary, WeatherKit's own wording — and it is stored that way,
    /// because it describes the reading rather than a piece of copy:
    /// `summary` goes into a saved outfit and must not change with the
    /// language on screen afterwards. The word a person reads is therefore
    /// resolved here, where the reading is drawn, through the `Weather`
    /// catalog and in the language the screen is already speaking.
    ///
    /// A condition with no entry comes back as the provider wrote it, which is
    /// what a provider whose wording has not been catalogued yet does: the
    /// word still describes the sky, it just hasn't been translated.
    func conditionLabel(_ l: Localization) -> String {
        l(String.LocalizationValue(condition), table: "Weather")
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
        let hours = hoursBehind(at: now)
        return hours < 1 ? "just now" : "\(hours) hour\(hours == 1 ? "" : "s") old"
    }

    /// The age as the stale banner words it, from the `Weather` catalog.
    ///
    /// The plural belongs in the catalog rather than in a suffix: "1 hour old"
    /// and "2 hours old" are one key with variations, and Italian puts the
    /// number and the unit the other way round, so an assembled sentence
    /// cannot follow it.
    func ageCopy(_ l: Localization, at now: Date) -> String {
        let hours = hoursBehind(at: now)
        guard hours >= 1 else {
            return l("This reading was taken just now.", table: "Weather")
        }
        return l("This reading is \(hours) hours old.", table: "Weather")
    }

    private func hoursBehind(at now: Date) -> Int {
        Int(now.timeIntervalSince(retrievedAt) / 3600)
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

/// A failure to read the forecast, carried as a value rather than a sentence.
///
/// The wording lives in the `Services` catalog and the lookup happens where the
/// language is known — the sheet, through `sentence(_:_:)` — because a service
/// has no `Localization` to read: resolving one here would speak the device's
/// language instead of the one the wearer picked.
enum WeatherFetchError: LocalizedError {
    case locationDenied
    case locationUnavailable
    case locationTimedOut
    case weatherUnavailable(String)

    /// The one catalog these sentences live in.
    private static let table = "Services"

    /// The keys, written once so every reader below resolves the same wording.
    private enum Key {
        static let locationDenied: String.LocalizationValue =
            "Location access is off, so Fit Check can't read local conditions."
        static let locationUnavailable: String.LocalizationValue =
            "Couldn't determine your location."
        static let locationTimedOut: String.LocalizationValue =
            "Location took too long to answer. Check that Location Services is on and try again."
        /// The sheet's stand-in for a failure it has not recorded yet.
        static let noReading: String.LocalizationValue =
            "Fit Check couldn't read local conditions."
        /// What the sheet says when the provider's answer failed. The
        /// provider's own English detail stays on the error, not on screen.
        static let weatherUnavailable: String.LocalizationValue =
            "Fit Check couldn't read the forecast. Try again."
    }

    /// The sentence this failure is shown with, in the wearer's language.
    ///
    /// `.weatherUnavailable` carries the provider's raw reason, which is
    /// English technical detail — it is kept on the error for logs and tests,
    /// and the screen gets one calm sentence it can act on instead.
    func message(_ localization: Localization) -> String {
        switch self {
        case .locationDenied:
            localization.string(Key.locationDenied, table: Self.table)
        case .locationUnavailable:
            localization.string(Key.locationUnavailable, table: Self.table)
        case .locationTimedOut:
            localization.string(Key.locationTimedOut, table: Self.table)
        case .weatherUnavailable:
            localization.string(Key.weatherUnavailable, table: Self.table)
        }
    }

    /// The sheet's failure line: this failure's sentence, or the stand-in when
    /// no failure has been recorded yet.
    static func sentence(_ error: WeatherFetchError?, _ localization: Localization) -> String {
        error?.message(localization) ?? localization.string(Key.noReading, table: table)
    }

    /// The `LocalizedError` sentence.
    ///
    /// Nothing on screen reads this any more — the sheet asks `message(_:)`
    /// with the language it resolved, which the conformance cannot know. It
    /// still answers in the catalog's source language, and `.weatherUnavailable`
    /// keeps the provider's own wording verbatim: this is the string a log or
    /// a test reads to know what actually failed.
    var errorDescription: String? {
        switch self {
        case .weatherUnavailable(let reason): return reason
        case .locationDenied, .locationUnavailable, .locationTimedOut: return message(.english)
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

/// The one thing the service asks of the map: what to call a coordinate.
///
/// It is a protocol for the same reason as `LocationFixRequester`: naming a
/// place goes through Apple's map stack, which cannot answer in the unit
/// target, so a test that drives a fetch with a fake provider would otherwise
/// still be waiting on MapKit.
protocol PlaceNaming: Sendable {
    /// "Pisa, Italy". An empty string when the map has no answer — a name is a
    /// nicety on the sheet, never a reason for a reading to fail.
    func name(for location: CLLocation) async -> String
}

/// The real naming: MapKit answers it, so the coordinate leaves the device
/// through Apple's map stack exactly as a lookup in Maps would.
///
/// `MKReverseGeocodingRequest` rather than `CLGeocoder`, which is deprecated as
/// of iOS 26.
struct MapKitPlaceNamer: PlaceNaming {

    func name(for location: CLLocation) async -> String {
        guard let request = MKReverseGeocodingRequest(location: location) else { return "" }
        guard let item = try? await request.mapItems.first else { return "" }

        let address = item.address
        return [address?.shortAddress, item.name]
            .compactMap(\.self)
            .first ?? ""
    }
}

/// How much of a position may leave the device.
///
/// Two decimals is a little over a kilometre, and a reading is identical at that
/// resolution, so nothing finer has any reason to travel — not to the forecast
/// and not to the map that names the place. The rule sits here, above the
/// service's single gate, rather than in a provider or the namer: whoever is
/// asked must not get to decide how much of a position it sees, and a second
/// implementation added to either seam inherits it for free.
enum CoordinatePrecision {
    /// The decimals a coordinate keeps. Two is a little over a kilometre.
    static let decimalPlaces = 2

    /// The factor a coordinate is multiplied by to round at that place.
    private static let scale = pow(10, Double(decimalPlaces))

    /// The pair rounded to `decimalPlaces`, on both axes.
    static func rounded(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: (coordinate.latitude * scale).rounded() / scale,
            longitude: (coordinate.longitude * scale).rounded() / scale
        )
    }
}

/// Reads current conditions for the device's location, through whichever
/// `WeatherProvider` the build was handed.
///
/// This is the one thing in the app that talks to a server, and who it talks to
/// is a seam: `WeatherProviderKind.active` decides. Today that is Open-Meteo —
/// keyless, no account, and the only provider a free signing profile can carry.
/// The release path is WeatherKit, which keeps the coordinate inside Apple's
/// stack but needs the paid Developer Program.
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
    /// Where the forecast comes from. Defaulted at the call site so the app
    /// says nothing and a test can hand over a stand-in.
    private let provider: any WeatherProvider
    /// What to call a coordinate the device reported. Defaulted for the same
    /// reason as `provider`: the fallback is MapKit, and a test that is not
    /// asking about a place name should not be spending one.
    private let naming: any PlaceNaming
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

    /// A place the wearer named by hand, used instead of the device's fix.
    ///
    /// Session-only: naming a place is the fallback for a refused location, not
    /// a home city saved in Settings, so it is gone on the next launch and
    /// nothing about it is written down.
    private var namedPlace: String?
    /// The coordinate that came with `namedPlace`, kept apart from the label so
    /// a reading never depends on re-resolving the name.
    private var namedCoordinate: CLLocationCoordinate2D?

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
        deadline: Duration = .seconds(12),
        provider: any WeatherProvider = WeatherProviderKind.active.make(),
        naming: any PlaceNaming = MapKitPlaceNamer()
    ) {
        locationManager = location
        locationTimeout = deadline
        self.provider = provider
        self.naming = naming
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

    /// Reads the forecast for a place the wearer named, rather than for the
    /// device.
    ///
    /// The place is stored before the fetch starts, so everything that refreshes
    /// afterwards — the retry, a scene coming back — keeps reading the same
    /// place instead of falling back to a fix that may never arrive. Naming
    /// another place replaces it.
    func readForecast(at coordinate: CLLocationCoordinate2D, place: String) async {
        namedPlace = place
        namedCoordinate = coordinate
        await refresh()
    }

    private func fetch() async {
        isLoading = true
        defer { isLoading = false }

        do {
            let place = try await readingPlace()
            let reading = try await provider.current(at: place.coordinate)

            snapshot = WeatherSnapshot(
                temperature: reading.temperature,
                feelsLike: reading.feelsLike,
                high: reading.high,
                low: reading.low,
                precipitationChance: reading.precipitationChance,
                windSpeed: reading.windSpeed,
                // Open-Meteo names the sky in English and it is kept that way:
                // the condition is what the reading says, and `summary` stores
                // it verbatim for a saved outfit. The screen resolves its own
                // wording through `conditionLabel(_:)`.
                condition: reading.condition,
                symbolName: reading.symbolName,
                locationName: place.name,
                retrievedAt: .now
            )
            lastError = nil
        } catch let error as WeatherFetchError {
            lastError = error
        } catch {
            lastError = .weatherUnavailable(error.localizedDescription)
        }
    }

    /// The coordinate to describe and the name to show for it, both already
    /// reduced to what may leave the device.
    ///
    /// A named place wins over a fix and is never renamed: the wearer's own
    /// wording is better than anything the map would answer, and it costs no
    /// request. With no name stored this is the device path, which asks the
    /// place namer — and gets an empty name when the map has nothing to say.
    ///
    /// Rounding happens here, before either seam is handed the pair, so the map
    /// and the forecast see the same coarse coordinate instead of each deciding
    /// how much of a position to take.
    private func readingPlace() async throws -> (coordinate: CLLocationCoordinate2D, name: String) {
        if let namedCoordinate, let namedPlace {
            return (CoordinatePrecision.rounded(namedCoordinate), namedPlace)
        }

        let fix = try await currentLocation()
        let coordinate = CoordinatePrecision.rounded(fix.coordinate)
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return (coordinate, await naming.name(for: location))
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

// Probe marker: this line only exists to trigger CI; never merged.
