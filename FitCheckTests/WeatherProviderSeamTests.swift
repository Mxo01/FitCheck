import Testing
import Foundation
import CoreLocation
@testable import FitCheck

// MARK: - Fakes

/// A fix the system already holds: the permission is granted, the timestamp is
/// now, and the position carries more precision than a forecast has any reason
/// to see — which is what makes the seam's rounding observable at all.
private final class FixOnHand: LocationFixRequester {
    var authorizationStatus: CLAuthorizationStatus { .authorizedWhenInUse }

    var recentLocation: CLLocation? {
        CLLocation(latitude: SeamFixture.fixLatitude, longitude: SeamFixture.fixLongitude)
    }

    func requestWhenInUseAuthorization() {}
    func requestLocation() {}
}

/// A fake CoreLocation for the permission arms: the status is whatever the test
/// chose, the system holds no fix, and the two requests are counted — which is
/// what makes "asked once" and "never asked" observable at all. It answers
/// neither request, so a fetch can only end at the deadline.
private final class ScriptedPermission: LocationFixRequester {
    let authorizationStatus: CLAuthorizationStatus
    var recentLocation: CLLocation? { nil }

    private(set) var authorizationRequests = 0
    private(set) var locationRequests = 0

    init(authorizationStatus: CLAuthorizationStatus) {
        self.authorizationStatus = authorizationStatus
    }

    func requestWhenInUseAuthorization() { authorizationRequests += 1 }
    func requestLocation() { locationRequests += 1 }
}

/// Where a scripted provider drops the coordinate it was handed, so the test can
/// read it back once the fetch is over. A lock rather than a bare property
/// because the provider is `Sendable` and may be called from any isolation.
private final class CoordinateLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: CLLocationCoordinate2D?

    var coordinate: CLLocationCoordinate2D? {
        lock.withLock { recorded }
    }

    func record(_ coordinate: CLLocationCoordinate2D) {
        lock.withLock { recorded = coordinate }
    }
}

/// Counts how often the placeholder namer was asked, so a test can tell a name
/// that came through the seam from one that was never resolved at all, and
/// keeps the position it was asked about — the map is the second thing a fix
/// reaches, so what it sees is part of the same promise. A lock for the same
/// reason as `CoordinateLog`: the namer is `Sendable`.
private final class NamingLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedCalls = 0
    private var recordedCoordinate: CLLocationCoordinate2D?

    var calls: Int { lock.withLock { recordedCalls } }

    /// The pair the namer was handed, read back once the fetch is over.
    var coordinate: CLLocationCoordinate2D? { lock.withLock { recordedCoordinate } }

    func recordCall() { lock.withLock { recordedCalls += 1 } }

    func record(_ coordinate: CLLocationCoordinate2D) {
        lock.withLock { recordedCoordinate = coordinate }
    }
}

/// What stands in for MapKit: one fixed label for any coordinate, and a note of
/// the position it was handed. The real namer asks Apple's map stack, which
/// cannot answer in the unit target — so every service built here is handed
/// this one instead, and the suite makes no reverse-geocoding call at all.
private struct FixedPlaceNamer: PlaceNaming {
    let asked: NamingLog

    func name(for location: CLLocation) async -> String {
        asked.recordCall()
        asked.record(location.coordinate)
        return SeamFixture.placeLabel
    }
}

/// The only weather in these tests: a reading the test named by hand, or the
/// failure it chose. Nothing here builds a URL, resolves a host, or waits on a
/// radio.
private struct ScriptedWeatherProvider: WeatherProvider {
    enum Answer: Sendable {
        case reading(WeatherReading)
        /// A failure the seam already knows: it must arrive on `lastError` as
        /// itself rather than being flattened into a generic case.
        case typedFailure(WeatherFetchError)
        /// A failure from outside the app's vocabulary — a transport error —
        /// which the service is expected to translate.
        case untypedFailure(URLError)
    }

    let answer: Answer
    let handed: CoordinateLog

    func current(at coordinate: CLLocationCoordinate2D) async throws -> WeatherReading {
        handed.record(coordinate)
        switch answer {
        case .reading(let reading): return reading
        case .typedFailure(let error): throw error
        case .untypedFailure(let error): throw error
        }
    }
}

// MARK: - Fixture

private enum SeamFixture {
    /// A position with more decimals than two: at full precision it names a
    /// single doorway, which is what must not travel.
    static let fixLatitude = 45.472371
    static let fixLongitude = 9.177489

    /// What the cable into the provider must carry instead — a little over a
    /// kilometre, the resolution the reading is identical at.
    static let roundedLatitude = 45.47
    static let roundedLongitude = 9.18

    /// Values no placeholder would hold, so a stand-in showing through the
    /// snapshot is impossible to mistake for a real reading.
    static let reading = WeatherReading(
        temperature: 14.6,
        feelsLike: 13.2,
        high: 17.4,
        low: 9.1,
        precipitationChance: 0.35,
        windSpeed: 12,
        condition: "Overcast",
        symbolName: "cloud.fill"
    )

    /// The payload is what tells this apart from an untyped failure the service
    /// wrapped: `weatherUnavailable` is the same case both ways.
    static let typedFailureMessage = "The forecast service answered 503."
    static let typedFailure = WeatherFetchError.weatherUnavailable(typedFailureMessage)
    static let untypedFailure = URLError(.notConnectedToInternet)

    /// The label the stand-in namer hands back. Real wording, but no map ever
    /// produced it: seeing it on the snapshot is how a test knows the seam was
    /// asked rather than bypassed.
    static let placeLabel = "Pisa, Italy"

    /// Only ever reached if the fix on hand is missed: short enough to fail in
    /// milliseconds, never the twelve second default a regression could hide
    /// behind.
    static let deadline: Duration = .milliseconds(50)

    /// The two statuses that mean "the wearer said no". Both end the fetch the
    /// same way, so they are one table rather than two copies of one test.
    static let refusedPermissions: [CLAuthorizationStatus] = [.denied, .restricted]

    /// Every decimal here is chosen so rounding and truncating disagree: 13.6
    /// has to read as "14°", 0.625 as "63%", and 12.5 as "13 km/h". A label
    /// that dropped the fraction instead of rounding it fails all three.
    static let displaySnapshot = WeatherSnapshot(
        temperature: 13.6,
        feelsLike: 12.4,
        high: 17.5,
        low: 9.4,
        precipitationChance: 0.625,
        windSpeed: 12.5,
        condition: "Overcast",
        symbolName: "cloud.fill",
        locationName: placeLabel,
        retrievedAt: Date(timeIntervalSince1970: 1_800_000_000)
    )

    /// One row is one failure case and the sentence the sheet owes the wearer
    /// for it. The last row is the payload row: the reason travels verbatim,
    /// not as a canned sentence that swallowed it.
    static let errorWordings: [ErrorWording] = [
        ErrorWording(
            label: "access refused",
            error: .locationDenied,
            sentence: "Location access is off, so Fit Check can't read local conditions."
        ),
        ErrorWording(
            label: "no position found",
            error: .locationUnavailable,
            sentence: "Couldn't determine your location."
        ),
        ErrorWording(
            label: "the fix never arrived",
            error: .locationTimedOut,
            sentence: "Location took too long to answer. Check that Location Services is on and try again."
        ),
        ErrorWording(
            label: "the forecast failed with a reason",
            error: typedFailure,
            sentence: typedFailureMessage
        ),
    ]
}

/// A row of the error-wording table: the case, what it means, and the sentence
/// it must produce. Named so a failure says which case broke.
private struct ErrorWording: Sendable, CustomStringConvertible {
    let label: String
    let error: WeatherFetchError
    let sentence: String

    var description: String { label }
}

/// `WeatherFetchError` is not `Equatable`, so the case is matched rather than
/// compared — and the payload is read back, because a message that survived the
/// seam is the point.
private func weatherUnavailableReason(_ error: WeatherFetchError?) -> String? {
    if case .weatherUnavailable(let reason)? = error { reason } else { nil }
}

private func isLocationDenied(_ error: WeatherFetchError?) -> Bool {
    if case .locationDenied? = error { true } else { false }
}

private func isLocationTimedOut(_ error: WeatherFetchError?) -> Bool {
    if case .locationTimedOut? = error { true } else { false }
}

// MARK: - Suite

/// What the app promises at the seam: whoever answers the forecast, and whoever
/// names the place, gets one position rounded to two decimals; a reading comes
/// back as a snapshot, and a failure comes back as an error the sheet can read —
/// never a trap.
@MainActor
@Suite("Weather provider seam")
struct WeatherProviderSeamTests {

    /// The device path, driven by a fake location, a fake provider and a fake
    /// place namer. Every collaborator is a stand-in, so nothing here reaches
    /// CoreLocation, MapKit or the network.
    private func makeService(
        location: any LocationFixRequester = FixOnHand(),
        provider: ScriptedWeatherProvider,
        naming: FixedPlaceNamer = FixedPlaceNamer(asked: NamingLog())
    ) -> WeatherService {
        WeatherService(
            location: location,
            deadline: SeamFixture.deadline,
            provider: provider,
            naming: naming
        )
    }

    @Test("A reading crosses the seam and lands on the snapshot")
    func readingCrossesTheSeam() async throws {
        let asked = NamingLog()
        let testSubject = makeService(
            provider: ScriptedWeatherProvider(answer: .reading(SeamFixture.reading), handed: CoordinateLog()),
            naming: FixedPlaceNamer(asked: asked)
        )

        await testSubject.refresh()

        let snapshot = try #require(testSubject.snapshot)
        #expect(snapshot.temperature == SeamFixture.reading.temperature)
        #expect(snapshot.feelsLike == SeamFixture.reading.feelsLike)
        #expect(snapshot.high == SeamFixture.reading.high)
        #expect(snapshot.low == SeamFixture.reading.low)
        #expect(snapshot.precipitationChance == SeamFixture.reading.precipitationChance)
        #expect(snapshot.windSpeed == SeamFixture.reading.windSpeed)
        #expect(snapshot.condition == SeamFixture.reading.condition)
        #expect(snapshot.symbolName == SeamFixture.reading.symbolName)
        // The name is the stand-in's, and the stand-in is what answered: the
        // seam is used, and no map stack was reached to fill this in.
        #expect(snapshot.locationName == SeamFixture.placeLabel)
        #expect(asked.calls == 1)
        #expect(!snapshot.isPlaceholder)
        #expect(testSubject.lastError == nil)
        #expect(!testSubject.isLoading)
        #expect(!testSubject.isRefreshing)
    }

    /// The privacy promise, pinned where it is made. Two decimals is the whole
    /// rule, and it belongs to the one call into the provider: if it moves back
    /// inside a provider — or a provider starts forwarding the raw fix — this
    /// goes red, and a position finer than a kilometre leaves the device.
    @Test("The provider is handed a coordinate rounded to two decimals")
    func roundingHoldsAtTheSeam() async throws {
        let log = CoordinateLog()
        let testSubject = makeService(
            provider: ScriptedWeatherProvider(answer: .reading(SeamFixture.reading), handed: log)
        )

        await testSubject.refresh()

        let handed = try #require(log.coordinate)
        let regression = "The coordinate the provider receives is not rounded to two decimals: the rounding rule moved out of WeatherService (or a provider now forwards the raw fix), so a position finer than a kilometre leaves the device."

        #expect(
            handed.latitude == SeamFixture.roundedLatitude,
            "\(regression) Expected \(SeamFixture.roundedLatitude), got \(handed.latitude)."
        )
        #expect(
            handed.longitude == SeamFixture.roundedLongitude,
            "\(regression) Expected \(SeamFixture.roundedLongitude), got \(handed.longitude)."
        )
    }

    /// The other thing a fix leaves the device for: the map, to name the place.
    /// It used to be handed the raw fix while the provider got the rounded one,
    /// so one reading sent two positions out — the coarse pair and the exact
    /// doorway. The gate rounds before either seam, so a raw fix reaching
    /// MapKit goes red here, on the same promise as the test above.
    @Test("The place namer is handed the same rounded coordinate as the provider")
    func namerSeesTheRoundedCoordinate() async throws {
        let handed = CoordinateLog()
        let asked = NamingLog()
        let testSubject = makeService(
            provider: ScriptedWeatherProvider(answer: .reading(SeamFixture.reading), handed: handed),
            naming: FixedPlaceNamer(asked: asked)
        )

        await testSubject.refresh()

        let named = try #require(asked.coordinate)
        let regression = "The CLLocation handed to the place namer is not rounded to two decimals: a raw fix reaches MapKit, so a position finer than a kilometre leaves the device on the map lookup."

        #expect(
            named.latitude == SeamFixture.roundedLatitude,
            "\(regression) Expected \(SeamFixture.roundedLatitude), got \(named.latitude)."
        )
        #expect(
            named.longitude == SeamFixture.roundedLongitude,
            "\(regression) Expected \(SeamFixture.roundedLongitude), got \(named.longitude)."
        )

        // One pair, not two. The provider and the namer must not each be given a
        // position the other never saw, because then neither call can say how
        // much of a fix it was allowed to take.
        let forecast = try #require(handed.coordinate)
        #expect(
            forecast.latitude == named.latitude && forecast.longitude == named.longitude,
            "The provider was handed (\(forecast.latitude), \(forecast.longitude)) and the namer (\(named.latitude), \(named.longitude)): one reading sent two coordinates out, so the rounding rule is decided in more than one place."
        )

        // The name still crosses the seam, so the assertions above are about a
        // real naming call rather than one that never landed.
        let snapshot = try #require(testSubject.snapshot)
        #expect(snapshot.locationName == SeamFixture.placeLabel)
        #expect(asked.calls == 1)
    }

    @Test("A typed provider failure reaches lastError unchanged")
    func typedFailureSurvivesTheSeam() async {
        let testSubject = makeService(
            provider: ScriptedWeatherProvider(
                answer: .typedFailure(SeamFixture.typedFailure),
                handed: CoordinateLog()
            )
        )

        await testSubject.refresh()

        #expect(weatherUnavailableReason(testSubject.lastError) == SeamFixture.typedFailureMessage)
        #expect(testSubject.snapshot == nil)
        #expect(!testSubject.isLoading)
        #expect(!testSubject.isRefreshing)
    }

    /// A transport error is the common failure once the network is gone, and it
    /// must reach the sheet as wording somebody can act on, not as a raw
    /// `NSError` dump and not as a crash.
    @Test("An untyped provider failure becomes a readable weather error")
    func untypedFailureIsTranslated() async {
        let testSubject = makeService(
            provider: ScriptedWeatherProvider(
                answer: .untypedFailure(SeamFixture.untypedFailure),
                handed: CoordinateLog()
            )
        )

        await testSubject.refresh()

        let reason = weatherUnavailableReason(testSubject.lastError)
        #expect(reason == SeamFixture.untypedFailure.localizedDescription)
        #expect(reason?.isEmpty == false)
        #expect(reason?.contains("Error Domain") == false)
        #expect(testSubject.snapshot == nil)
        #expect(!testSubject.isLoading)
        #expect(!testSubject.isRefreshing)
    }

    // MARK: - What a failure says

    /// `LocalizedError` is what the sheet reads, so every case owes the wearer a
    /// sentence rather than a case name. Pinned as the literal copy because that
    /// wording is the promise; the payload row is what proves a wrapped reason
    /// is not replaced by a generic sentence on the way out.
    @Test(
        "Every weather failure explains itself in the sheet's wording",
        arguments: SeamFixture.errorWordings
    )
    fileprivate func errorDescriptionIsTheDocumentedSentence(row: ErrorWording) {
        #expect(row.error.errorDescription == row.sentence)
    }

    // MARK: - What the generator reads

    /// Generation reads `effectiveSnapshot` rather than `snapshot`, so the app
    /// never dead-ends on a missing forecast — and the stand-in is flagged, so
    /// nothing quotes an invented temperature as if it had been measured.
    @Test("With no reading the generator is handed the flagged placeholder")
    func noReadingStandsInWithTheFlaggedPlaceholder() {
        let testSubject = makeService(
            provider: ScriptedWeatherProvider(answer: .reading(SeamFixture.reading), handed: CoordinateLog())
        )

        let effective = testSubject.effectiveSnapshot
        #expect(testSubject.snapshot == nil)
        #expect(effective == .placeholder)
        #expect(effective.isPlaceholder)
    }

    @Test("A real reading displaces the placeholder")
    func realReadingDisplacesThePlaceholder() async throws {
        let testSubject = makeService(
            provider: ScriptedWeatherProvider(answer: .reading(SeamFixture.reading), handed: CoordinateLog())
        )
        #expect(testSubject.effectiveSnapshot.isPlaceholder)

        await testSubject.refresh()

        let reading = try #require(testSubject.snapshot)
        let effective = testSubject.effectiveSnapshot
        #expect(effective == reading)
        #expect(!effective.isPlaceholder)
        #expect(effective != .placeholder)
    }

    // MARK: - What the permission answers

    /// A refusal is answerable without the radio: the status alone ends the
    /// fetch. Asking for authorisation here would put a prompt on screen for a
    /// decision the wearer already made, and asking for a fix would leave a
    /// continuation waiting on a callback that can never come.
    @Test(
        "A refused permission fails at once without asking again",
        arguments: SeamFixture.refusedPermissions
    )
    func refusedPermissionFailsWithoutAsking(status: CLAuthorizationStatus) async {
        let location = ScriptedPermission(authorizationStatus: status)
        let handed = CoordinateLog()
        let testSubject = makeService(
            location: location,
            provider: ScriptedWeatherProvider(answer: .reading(SeamFixture.reading), handed: handed)
        )

        await testSubject.refresh()

        #expect(isLocationDenied(testSubject.lastError))
        #expect(location.authorizationRequests == 0)
        #expect(location.locationRequests == 0)
        #expect(handed.coordinate == nil)
        #expect(testSubject.snapshot == nil)
        #expect(!testSubject.isLoading)
        #expect(!testSubject.isRefreshing)
    }

    /// An unanswered prompt is the one path with no callback at all, so the
    /// deadline is the only thing that ends it. Asking for the fix up front
    /// failed before the wearer had answered, which is the regression this
    /// pins: one authorisation request, no fix request, and a timeout.
    @Test("An undetermined permission is asked once, then the deadline decides")
    func undeterminedPermissionAsksOnceThenTimesOut() async {
        let location = ScriptedPermission(authorizationStatus: .notDetermined)
        let handed = CoordinateLog()
        let testSubject = makeService(
            location: location,
            provider: ScriptedWeatherProvider(answer: .reading(SeamFixture.reading), handed: handed)
        )

        await testSubject.refresh()

        #expect(location.authorizationRequests == 1)
        #expect(location.locationRequests == 0)
        #expect(isLocationTimedOut(testSubject.lastError))
        #expect(handed.coordinate == nil)
        #expect(testSubject.snapshot == nil)
        #expect(!testSubject.isLoading)
        #expect(!testSubject.isRefreshing)
    }

    // MARK: - What the labels read

    /// The labels are the only place a fractional reading becomes a whole
    /// number, and they round rather than truncate: 13.6 reads as "14°", not
    /// "13°". The condition is lowercased so it sits inside the sentence.
    @Test("The labels round the reading for display")
    func labelsRoundTheReading() {
        let testSubject = SeamFixture.displaySnapshot

        #expect(testSubject.summary == "14°C overcast")
        #expect(testSubject.temperatureLabel == "14°")
        #expect(testSubject.feelsLikeLabel == "12°")
        #expect(testSubject.highLowLabel == "18° / 9°")
        #expect(testSubject.precipitationLabel == "63%")
        #expect(testSubject.windLabel == "13 km/h")
    }
}
