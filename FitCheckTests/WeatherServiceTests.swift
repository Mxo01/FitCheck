import Testing
import Foundation
import CoreLocation
@testable import FitCheck

// MARK: - Fakes

/// A stand-in for CoreLocation that is allowed but silent: the permission is
/// already granted, the system holds no fix worth reusing, and a request for
/// one is dropped on the floor. Nothing here needs a radio, a prompt or a
/// booted simulator's location settings.
private final class SilentLocationUpdates: LocationFixRequester {
    var authorizationStatus: CLAuthorizationStatus { .authorizedWhenInUse }
    var recentLocation: CLLocation? { nil }

    func requestWhenInUseAuthorization() {}
    func requestLocation() {}
}

/// `WeatherFetchError` is not `Equatable`, so the case is matched instead of
/// compared — the alternative would be `LocalizedError` wording, which is copy
/// the tests would then be pinning by accident.
private func isTimedOut(_ error: WeatherFetchError?) -> Bool {
    if case .locationTimedOut? = error { true } else { false }
}

@MainActor
@Suite("Weather service deadline")
struct WeatherServiceTests {

    /// Short enough to be invisible in a test run, long enough that a busy
    /// machine still reaches it. Never the twelve second default: a test must
    /// not be able to hide behind the real wait.
    private let deadline: Duration = .milliseconds(50)

    /// Only the deadline is ever exercised. The fake answers the permission
    /// question without a prompt and never returns a coordinate, so a refresh
    /// can only end by timing out.
    private func makeService() -> WeatherService {
        WeatherService(location: SilentLocationUpdates(), deadline: deadline)
    }

    /// The bug this pins: with no callback and no deadline the fetch waited
    /// forever, so the pill spun and the sheet sat on "Reading conditions".
    /// The refresh now returns, and it returns with something to say.
    @Test("A fix that never arrives fails once and settles the spinner")
    func missingFixTimesOut() async {
        let testSubject = makeService()

        await testSubject.refresh()

        #expect(isTimedOut(testSubject.lastError))
        #expect(!testSubject.isLoading)
        #expect(!testSubject.isRefreshing)
        #expect(testSubject.snapshot == nil)
    }

    /// The deadline task and a late callback race for the same slot. Once the
    /// slot is cleared, a delivery has nobody to resume, and that has to stay
    /// a no-op rather than a trap.
    @Test("A fix delivered after the deadline is inert")
    func lateFixIsIgnored() async {
        let testSubject = makeService()
        await testSubject.refresh()

        let late = CLLocation(latitude: 43.72, longitude: 10.40)
        testSubject.resumeLocation(with: .success(late))
        testSubject.resumeLocation(with: .success(late))

        #expect(testSubject.snapshot == nil)
        #expect(isTimedOut(testSubject.lastError))
        // Still settled: the spurious delivery must not start a spinner.
        #expect(!testSubject.isLoading)
        #expect(!testSubject.isRefreshing)
    }

    /// A timed-out attempt has to hand the in-flight slot back: a retry that
    /// found a finished task in it would await nothing and never run, leaving
    /// the sheet on its error with no way forward.
    @Test("A second refresh after a timed-out one starts afresh and settles again")
    func retryAfterTimeoutSettles() async {
        let testSubject = makeService()
        await testSubject.refresh()
        #expect(isTimedOut(testSubject.lastError))

        await testSubject.refresh()

        #expect(isTimedOut(testSubject.lastError))
        #expect(!testSubject.isRefreshing)
        #expect(!testSubject.isLoading)
        #expect(testSubject.snapshot == nil)
    }
}

// MARK: - How old a reading is

/// The wall clock is only ever a parameter here: every case names a fixed
/// reference date, so none of this depends on when the suite happens to run.
@Suite("Reading age")
struct ReadingAgeTests {

    private enum Seconds {
        static let minute: TimeInterval = 60
        static let hour: TimeInterval = 60 * minute
    }

    /// The three-hour window, restated rather than borrowed from the type under
    /// test: the number is the promise the banner makes, so changing it should
    /// make the table below fail to read.
    private static let staleAfter = 3 * Seconds.hour

    /// One row is one reading's whole promise: whether it reads as stale and
    /// how the banner words its age. The label is what a failure prints, so it
    /// names the boundary rather than the arithmetic.
    ///
    /// Nested rather than file-scoped so the name stays inside this suite, and
    /// internal rather than private because a test takes one as its parameter.
    struct AgeReading: Sendable, CustomStringConvertible {
        let label: String
        let age: TimeInterval
        let isStale: Bool
        let ageLabel: String

        var description: String { label }
    }

    private static let ageReadings = [
        AgeReading(label: "just retrieved", age: 0, isStale: false, ageLabel: "just now"),
        AgeReading(label: "59 minutes old", age: 59 * Seconds.minute,
                   isStale: false, ageLabel: "just now"),
        AgeReading(label: "one hour old", age: Seconds.hour,
                   isStale: false, ageLabel: "1 hour old"),
        AgeReading(label: "two hours old", age: 2 * Seconds.hour,
                   isStale: false, ageLabel: "2 hours old"),
        // The boundary itself: exactly three hours is still worth showing.
        AgeReading(label: "exactly three hours old", age: staleAfter,
                   isStale: false, ageLabel: "3 hours old"),
        AgeReading(label: "a second past three hours", age: staleAfter + 1,
                   isStale: true, ageLabel: "3 hours old"),
    ]

    private static let reference = Date(timeIntervalSince1970: 1_800_000_000)

    private func snapshot(age: TimeInterval, now: Date) -> WeatherSnapshot {
        WeatherSnapshot(
            temperature: 14, feelsLike: 12, high: 17, low: 11,
            precipitationChance: 0.2, windSpeed: 11,
            condition: "Overcast", symbolName: "cloud",
            locationName: "Pisa, Italy",
            retrievedAt: now.addingTimeInterval(-age)
        )
    }

    @Test("A reading is stale only once it is past the three-hour window",
          arguments: Self.ageReadings)
    func stalenessAndWordingFollowTheClock(reading: AgeReading) {
        let now = Self.reference
        let testSubject = snapshot(age: reading.age, now: now)

        #expect(testSubject.isStale(at: now) == reading.isStale)
        #expect(testSubject.ageLabel(at: now) == reading.ageLabel)
    }

    /// RootView reads the no-argument form on a scene-phase refresh, so it has
    /// to agree with the clock-parametered one rather than drift from it.
    @Test("The no-argument check reads the wall clock")
    func noArgumentCheckReadsNow() {
        let fresh = snapshot(age: 0, now: .now)
        let old = snapshot(age: Self.staleAfter + Seconds.minute, now: .now)

        #expect(!fresh.isStale)
        #expect(old.isStale)
        #expect(fresh.isStale == fresh.isStale(at: .now))
        #expect(old.isStale == old.isStale(at: .now))
    }

    /// The placeholder is a stand-in, and code that quotes a temperature reads
    /// the flag before speaking. It is stamped on creation, so it must never
    /// arrive already flagged stale.
    @Test("The placeholder is flagged and never reads as stale")
    func placeholderIsFlaggedAndFresh() {
        let testSubject = WeatherSnapshot.placeholder

        #expect(testSubject.isPlaceholder)
        #expect(!testSubject.isStale)
        #expect(!testSubject.isStale(at: testSubject.retrievedAt))
    }
}

// The suite stops at the location fix on purpose. Open-Meteo and the reverse
// geocoder only run once a coordinate exists, and every case here fails the
// fix first, so no request leaves the device and MapKit is never asked.
