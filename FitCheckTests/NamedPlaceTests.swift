import CoreLocation
import Testing
@testable import FitCheck

// MARK: - Fakes

/// A stand-in for MapKit: it answers whatever the test told it to and keeps
/// every query it was handed, so a test can prove a query never reached the map
/// at all.
///
/// An empty list is how a dead search looks — the seam's failure is silence,
/// not a thrown error — so `results: []` is the failing case.
@MainActor
private final class CountingPlaceSearch: PlaceSearching {
    private let results: [PlaceSuggestion]
    private(set) var queries: [String] = []

    init(results: [PlaceSuggestion] = []) {
        self.results = results
    }

    /// How many times the map was asked. Zero is the promise of every query too
    /// short to be worth a request.
    var requestCount: Int { queries.count }

    func places(matching query: String) async -> [PlaceSuggestion] {
        queries.append(query)
        return results
    }
}

/// Stands in for CoreLocation, so no radio, no permission prompt and no booted
/// simulator is involved.
///
/// Refused on purpose: a named place already carries its coordinate, so the
/// service has no reason to ask for a fix. A fallback to the device path
/// therefore fails at once instead of waiting on a silent radio, which is what
/// makes the "never asked" assertions mean something.
private final class RecordingLocationRequester: LocationFixRequester {
    let authorizationStatus: CLAuthorizationStatus
    private(set) var authorizationRequests = 0
    private(set) var locationRequests = 0

    init(authorizationStatus: CLAuthorizationStatus = .denied) {
        self.authorizationStatus = authorizationStatus
    }

    var recentLocation: CLLocation? { nil }

    func requestWhenInUseAuthorization() { authorizationRequests += 1 }
    func requestLocation() { locationRequests += 1 }
}

/// Stands in for the map's reverse geocoder, so no naming request leaves the
/// unit target. It answers, and it counts, because the point of every named
/// read is that this was never asked at all.
///
/// The answer is deliberately unlike any place a test names: a reading carrying
/// it instead of the wearer's own wording reads as a wrong label rather than as
/// a coincidence.
private actor RecordingPlaceNamer: PlaceNaming {
    private let answer: String
    private(set) var askedAbout: [CLLocation] = []

    init(answer: String = NamerAnswer.neverShown) {
        self.answer = answer
    }

    /// How many coordinates were sent to the map for a name. Zero is the
    /// promise of a place the wearer already named.
    var callCount: Int { askedAbout.count }

    func name(for location: CLLocation) async -> String {
        askedAbout.append(location)
        return answer
    }
}

/// Stands in for the forecast source: a script of outcomes consumed one per
/// request, with the last entry repeating, so "fails once, then answers" reads
/// off the test instead of being simulated.
private actor ScriptedWeatherProvider: WeatherProvider {
    enum Outcome: Sendable {
        case reading
        case unavailable
    }

    private var script: [Outcome]
    private var recordedCoordinates: [CLLocationCoordinate2D] = []

    init(script: [Outcome]) {
        self.script = script
    }

    /// Every coordinate the service handed over, in call order — the artefact
    /// the privacy rule is checked against.
    var coordinates: [CLLocationCoordinate2D] { recordedCoordinates }

    func current(at coordinate: CLLocationCoordinate2D) async throws -> WeatherReading {
        recordedCoordinates.append(coordinate)
        switch nextOutcome() {
        case .reading:
            return SampleForecast.reading
        case .unavailable:
            throw WeatherFetchError.weatherUnavailable(SampleForecast.failureReason)
        }
    }

    /// The last outcome repeats, so a script shorter than the number of calls a
    /// test makes still answers rather than trapping.
    private func nextOutcome() -> Outcome {
        script.count > 1 ? script.removeFirst() : script.first ?? .unavailable
    }
}

// MARK: - Fixtures

/// The label a stubbed namer hands back. Nothing a test picks is ever called
/// this, so its presence in a reading would mean the wearer's wording was
/// replaced by the map's.
private enum NamerAnswer {
    static let neverShown = "A map's answer, never the wearer's"
}

private enum SampleForecast {
    static let reading = WeatherReading(
        temperature: 14, feelsLike: 12, high: 17, low: 11,
        precipitationChance: 0.2, windSpeed: 11,
        condition: "Overcast", symbolName: "cloud"
    )

    /// Some wording for a failed request, kept as one constant: the tests assert
    /// on the error's case, not on copy they would then be pinning by accident.
    static let failureReason = "The forecast service is unreachable."
}

private enum SamplePlaces {
    static let pisa = PlaceSuggestion(
        name: "Pisa, Italy",
        coordinate: CLLocationCoordinate2D(latitude: 43.72, longitude: 10.40)
    )

    static let lucca = PlaceSuggestion(
        name: "Lucca, Italy",
        coordinate: CLLocationCoordinate2D(latitude: 43.85, longitude: 10.51)
    )
}

/// Two decimals is the promise about what leaves the device; the tolerance only
/// absorbs the binary representation of a decimal, never a third decimal.
private let coordinateTolerance = 1e-9

private func sameCoordinate(_ lhs: CLLocationCoordinate2D, _ rhs: CLLocationCoordinate2D) -> Bool {
    abs(lhs.latitude - rhs.latitude) <= coordinateTolerance
        && abs(lhs.longitude - rhs.longitude) <= coordinateTolerance
}

/// `PlaceSuggestion` carries a coordinate rather than being `Equatable`, so a
/// suggestion list is compared field by field, in order.
private func samePlaces(_ lhs: [PlaceSuggestion], _ rhs: [PlaceSuggestion]) -> Bool {
    guard lhs.count == rhs.count else { return false }

    return lhs.indices.allSatisfy { index in
        let left = lhs[index]
        let right = rhs[index]
        return left.name == right.name && sameCoordinate(left.coordinate, right.coordinate)
    }
}

private func isLocationDenied(_ error: WeatherFetchError?) -> Bool {
    if case .some(.locationDenied) = error { true } else { false }
}

private func isProviderUnavailable(_ error: WeatherFetchError?) -> Bool {
    if case .some(.weatherUnavailable) = error { true } else { false }
}

// MARK: - Query tables

/// A query that is not worth a request: only its length decides, so the table is
/// the boundary and nothing else.
struct UnusableQuery: Sendable, CustomStringConvertible {
    let label: String
    let query: String

    var description: String { label }
}

private let unusableQueries = [
    UnusableQuery(label: "empty", query: ""),
    UnusableQuery(label: "spaces only", query: "   "),
    UnusableQuery(label: "whitespace and a newline only", query: "\n\t "),
    UnusableQuery(label: "one letter", query: "P"),
    UnusableQuery(label: "one letter once trimmed", query: "  P  "),
]

/// A query the map can use: the minimum itself, and something well past it, to
/// show the trim reaches the searcher and the threshold is inclusive.
struct UsableQuery: Sendable, CustomStringConvertible {
    let label: String
    let query: String
    let trimmed: String

    var description: String { label }
}

private let usableQueries = [
    UsableQuery(label: "exactly the minimum length", query: "  UK  ", trimmed: "UK"),
    UsableQuery(label: "a town and its region", query: "  Pisa, Italy  ", trimmed: "Pisa, Italy"),
]

/// One named read's whole promise: what the wearer picked, and the two-decimal
/// point that is allowed to reach the provider.
struct PickedPlace: Sendable, CustomStringConvertible {
    let label: String
    let name: String
    let picked: CLLocationCoordinate2D
    let forecastAt: CLLocationCoordinate2D

    var description: String { label }
}

private let pickedPlaces = [
    PickedPlace(
        label: "rounded down",
        name: SamplePlaces.pisa.name,
        picked: CLLocationCoordinate2D(latitude: 43.7212, longitude: 10.4049),
        forecastAt: CLLocationCoordinate2D(latitude: 43.72, longitude: 10.40)
    ),
    PickedPlace(
        label: "rounded up",
        name: SamplePlaces.lucca.name,
        picked: CLLocationCoordinate2D(latitude: 43.8466, longitude: 10.5051),
        forecastAt: CLLocationCoordinate2D(latitude: 43.85, longitude: 10.51)
    ),
]

// MARK: - Place lookup

@MainActor
@Suite("Place lookup")
struct PlaceLookupTests {

    /// One letter matches half the map, so a query below the threshold must be
    /// answered locally: the searcher is never touched.
    @Test("A query below the minimum spends no request", arguments: unusableQueries)
    func shortQuerySpendsNoRequest(entry: UnusableQuery) async {
        let searcher = CountingPlaceSearch(results: [SamplePlaces.pisa])
        let testSubject = PlaceLookup(searcher: searcher)

        let suggestions = await testSubject.search(entry.query)

        #expect(suggestions.isEmpty)
        #expect(searcher.requestCount == 0)
    }

    /// The trim happens before the request, so the map is asked once, with the
    /// query the wearer meant, and its answer is passed on untouched.
    @Test("A usable query is trimmed and asked once", arguments: usableQueries)
    func usableQueryIsTrimmedAndAskedOnce(entry: UsableQuery) async {
        let expected = [SamplePlaces.pisa, SamplePlaces.lucca]
        let searcher = CountingPlaceSearch(results: expected)
        let testSubject = PlaceLookup(searcher: searcher)

        let suggestions = await testSubject.search(entry.query)

        #expect(searcher.requestCount == 1)
        #expect(searcher.queries == [entry.trimmed])
        #expect(samePlaces(suggestions, expected))
    }

    /// The seam answers a dead search with an empty list. The sheet must read
    /// that as "nothing": an invented place would put a forecast on a
    /// coordinate nobody chose.
    @Test("A failed search returns nothing")
    func failedSearchReturnsNothing() async {
        let searcher = CountingPlaceSearch(results: [])
        let testSubject = PlaceLookup(searcher: searcher)

        let suggestions = await testSubject.search(SamplePlaces.pisa.name)

        #expect(suggestions.isEmpty)
        // Asked, and empty: the failure is the map's answer, not a skipped call.
        #expect(searcher.requestCount == 1)
    }

    /// A row is identified by its label, which is what lets the sheet list two
    /// places of the same kind without one replacing the other.
    @Test("A suggestion is identified by its label")
    func suggestionIsIdentifiedByItsLabel() {
        let testSubject = SamplePlaces.pisa

        #expect(testSubject.id == testSubject.name)
    }
}

// MARK: - Named place

@MainActor
@Suite("Named place forecast")
struct NamedPlaceTests {

    /// Short enough that a regression fails fast instead of waiting on the real
    /// twelve seconds. Nothing here should reach the fix at all.
    private let deadline: Duration = .milliseconds(50)

    private func makeService(
        provider: ScriptedWeatherProvider,
        location: RecordingLocationRequester = RecordingLocationRequester(),
        namer: RecordingPlaceNamer = RecordingPlaceNamer()
    ) -> WeatherService {
        WeatherService(location: location, deadline: deadline, provider: provider, naming: namer)
    }

    /// The pick already carries its coordinate, so the permission, the fix and
    /// the reverse geocoder are all skipped: the provider is handed the rounded
    /// point and the sheet shows the wearer's own wording.
    ///
    /// A failed device read runs first, so "the error is cleared" is a claim
    /// about a real error rather than about a nil that was never set.
    @Test("A named place reads its own point without a location fix", arguments: pickedPlaces)
    func namedPlaceSkipsTheFix(place: PickedPlace) async throws {
        let provider = ScriptedWeatherProvider(script: [.reading])
        let location = RecordingLocationRequester()
        let namer = RecordingPlaceNamer()
        let testSubject = makeService(provider: provider, location: location, namer: namer)

        await testSubject.refresh()
        #expect(isLocationDenied(testSubject.lastError))
        #expect(testSubject.snapshot == nil)

        await testSubject.readForecast(at: place.picked, place: place.name)

        let snapshot = try #require(testSubject.snapshot)
        // The wearer's wording, not the namer's: a label the map might prefer is
        // the one thing this path must not show.
        #expect(snapshot.locationName == place.name)
        #expect(snapshot.locationName != NamerAnswer.neverShown)
        #expect(snapshot.temperature == SampleForecast.reading.temperature)
        #expect(testSubject.lastError == nil)

        // Never asked: not for permission, not for a fix, not for a name.
        #expect(location.authorizationRequests == 0)
        #expect(location.locationRequests == 0)
        let namingRequests = await namer.callCount
        #expect(namingRequests == 0)

        let handed = await provider.coordinates
        #expect(handed.count == 1)
        let forecastAt = try #require(handed.first)
        #expect(sameCoordinate(forecastAt, place.forecastAt))
    }

    /// An old reading is worth more than a blank sheet, so a failed read must
    /// leave the snapshot exactly as it was and say what went wrong instead.
    @Test("A failed read keeps the previous reading")
    func failedReadKeepsPreviousReading() async throws {
        let provider = ScriptedWeatherProvider(script: [.reading, .unavailable])
        let namer = RecordingPlaceNamer()
        let testSubject = makeService(provider: provider, namer: namer)

        await testSubject.readForecast(
            at: SamplePlaces.pisa.coordinate,
            place: SamplePlaces.pisa.name
        )
        let previous = try #require(testSubject.snapshot)

        await testSubject.readForecast(
            at: SamplePlaces.lucca.coordinate,
            place: SamplePlaces.lucca.name
        )

        #expect(testSubject.snapshot == previous)
        #expect(isProviderUnavailable(testSubject.lastError))
        #expect(!testSubject.isLoading)
        #expect(!testSubject.isRefreshing)
        let namingRequests = await namer.callCount
        #expect(namingRequests == 0)
    }

    /// The retry is the same gesture the sheet offers, so a read that works must
    /// put the service back in health rather than leave the old error behind.
    @Test("A successful read after a failure clears the error")
    func successClearsTheError() async throws {
        let provider = ScriptedWeatherProvider(script: [.unavailable, .reading])
        let namer = RecordingPlaceNamer()
        let testSubject = makeService(provider: provider, namer: namer)

        await testSubject.readForecast(
            at: SamplePlaces.pisa.coordinate,
            place: SamplePlaces.pisa.name
        )
        #expect(isProviderUnavailable(testSubject.lastError))
        #expect(testSubject.snapshot == nil)

        await testSubject.readForecast(
            at: SamplePlaces.pisa.coordinate,
            place: SamplePlaces.pisa.name
        )

        #expect(testSubject.lastError == nil)
        let snapshot = try #require(testSubject.snapshot)
        #expect(snapshot.locationName == SamplePlaces.pisa.name)
        #expect(!testSubject.isLoading)
        #expect(!testSubject.isRefreshing)
        let namingRequests = await namer.callCount
        #expect(namingRequests == 0)
    }
}
