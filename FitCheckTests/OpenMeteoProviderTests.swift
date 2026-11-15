import Testing
import Foundation
import CoreLocation
@testable import FitCheck

// MARK: - The stub

/// What the stubbed session hands back, and the requests it was asked for.
///
/// A lock because a `URLProtocol` is loaded off the main actor, and these tests
/// never run on it: the provider is `Sendable` and so is the exchange.
private final class StubExchange: @unchecked Sendable {

    /// Only what the provider branches on: the status it reads, and the
    /// document it decodes.
    enum Answer: Sendable {
        case http(status: Int, body: String)
        /// A response that is not HTTP at all, which the provider has to treat
        /// as unavailable rather than as something worth decoding.
        case notHTTP
    }

    private let lock = NSLock()
    private var answer: Answer?
    private var recorded: [URL] = []

    /// Every request the provider sent, in the order it sent them. Only the URL
    /// is kept: it is the whole of what the app promises to disclose, and a
    /// `URLRequest` loses its body on the way into a protocol handler anyway.
    var requests: [URL] { lock.withLock { recorded } }

    /// Scripts the next answer and clears the log under one lock, so a test
    /// cannot read a request another one left behind.
    func script(_ answer: Answer) {
        lock.withLock {
            self.answer = answer
            recorded = []
        }
    }

    /// Records the request and hands back the scripted answer. `nil` means no
    /// test scripted this one, which is a failure the caller can see rather
    /// than a reading nobody wrote.
    func take(for url: URL) -> Answer? {
        lock.withLock {
            recorded.append(url)
            return answer
        }
    }
}

/// Stands in for the network. The session a provider gets lists this class as
/// its only protocol handler, so the provider's own request is the only thing
/// that runs: no DNS, no TLS, no radio, and no cache to answer from.
private final class StubURLProtocol: URLProtocol {

    /// One exchange for the whole suite, which is why `OpenMeteoProviderTests`
    /// is serialized: two tests scripting a single protocol class at once would
    /// serve each other's canned answer.
    static let exchange = StubExchange()

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let answer = Self.exchange.take(for: url) else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }

        switch answer {
        case .http(let status, let body):
            guard let response = HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
        case .notHTTP:
            let response = URLResponse(
                url: url,
                mimeType: nil,
                expectedContentLength: 0,
                textEncodingName: nil
            )
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data())
        }

        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

// MARK: - Fixture

/// The values every case is built from. The document the stub serves is
/// generated from these constants, and the reading is asserted against the same
/// ones, so neither copy can drift from the other.
private enum Wire {

    /// Finer than the request may carry: two decimals is a little over a
    /// kilometre, and this is the fix that makes the rounding visible.
    static let latitude = 45.472371
    static let longitude = 9.177489
    static let roundedLatitude = "45.47"
    static let roundedLongitude = "9.18"

    /// Computed rather than stored: a coordinate is not a value worth caching.
    static var fix: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static let host = "api.open-meteo.com"
    static let ok = 200

    enum Current {
        static let temperature = 14.6
        static let feelsLike = 13.2
        static let windSpeed = 12.4
        /// Partly cloudy: one of the two groups whose symbol changes after
        /// dark, so a provider that drops `is_day` shows on this payload.
        static let weatherCode = 2
        static let isDay = 1
        static let isNight = 0
    }

    enum Daily {
        static let high = 17.4
        static let low = 9.1
        /// A whole percentage on the wire, a fraction on the reading.
        static let precipitationPercent = 35
    }

    static let precipitationChance = Double(Daily.precipitationPercent) / 100

    enum Sky {
        static let label = "Partly cloudy"
        static let daySymbol = "cloud.sun"
        static let nightSymbol = "cloud.moon"
    }

    /// The two lists the provider names in the request. The order is the
    /// service's business and the set is the promise, so the assertions read
    /// them sorted.
    static let currentItems = [
        "temperature_2m", "apparent_temperature", "weather_code", "wind_speed_10m", "is_day",
    ]
    static let dailyItems = [
        "temperature_2m_max", "temperature_2m_min", "precipitation_probability_max",
    ]

    /// Celsius is Open-Meteo's default and the request leaves it alone; the wind
    /// unit is named outright so the reading never depends on the default. One
    /// forecast day, because the seam only ever reports today.
    static let windSpeedUnit = "kmh"
    static let forecastDays = "1"

    /// The document Open-Meteo would send, with the daily arrays and the day
    /// flag as arguments: a case that moves one entry should not have to restate
    /// the rest of it.
    static func payload(
        temperature: String = "\(Wire.Current.temperature)",
        high: String = "[\(Wire.Daily.high)]",
        low: String = "[\(Wire.Daily.low)]",
        precipitation: String = "[\(Wire.Daily.precipitationPercent)]",
        isDay: Int = Wire.Current.isDay
    ) -> String {
        """
        {
          "current": {
            "temperature_2m": \(temperature),
            "apparent_temperature": \(Wire.Current.feelsLike),
            "weather_code": \(Wire.Current.weatherCode),
            "wind_speed_10m": \(Wire.Current.windSpeed),
            "is_day": \(isDay)
          },
          "daily": {
            "temperature_2m_max": \(high),
            "temperature_2m_min": \(low),
            "precipitation_probability_max": \(precipitation)
          }
        }
        """
    }
}

/// `WeatherFetchError` is not `Equatable`, so the case is matched rather than
/// compared — and the payload is read back, because the wording is what the
/// sheet shows.
private func weatherUnavailableReason(_ error: Error) -> String? {
    if case .weatherUnavailable(let reason)? = error as? WeatherFetchError {
        reason
    } else {
        nil
    }
}

// MARK: - Suite

/// What the app promises on the Open-Meteo path: the position leaves the device
/// as two decimals and nothing else, the answer becomes a reading the sheet can
/// show, and anything short of one arrives as an error — never as half a
/// forecast and never as a trap.
@Suite("Open-Meteo provider", .serialized)
struct OpenMeteoProviderTests {

    /// A provider wired to the stub and to nothing else. The configuration is
    /// ephemeral and lists the stub as its only protocol handler, so no request
    /// resolves a host, opens a socket, or reads a cache left by a previous run.
    private func makeProvider(answer: StubExchange.Answer) -> OpenMeteoProvider {
        StubURLProtocol.exchange.script(answer)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

        return OpenMeteoProvider(session: URLSession(configuration: configuration))
    }

    /// A daily array as the model can leave it, and the reading it must still
    /// produce. A quiet day is the ordinary case: the window can be empty, and
    /// an entry inside it can be null, so a reading has no room to be missing.
    struct DailyFallback: Sendable, CustomStringConvertible {
        let label: String
        let high: String
        let low: String
        let precipitation: String
        let expectedHigh: Double
        let expectedLow: Double
        let expectedPrecipitationChance: Double

        var description: String { label }
    }

    /// A body the decoder has to refuse, and a name for the shape it is: each
    /// one is something the service could plausibly send once upstream is
    /// broken.
    struct MalformedPayload: Sendable, CustomStringConvertible {
        let label: String
        let body: String

        var description: String { label }
    }

    private static let dailyFallbacks = [
        DailyFallback(
            label: "an empty daily window falls back to the current temperature",
            high: "[]",
            low: "[]",
            precipitation: "[]",
            expectedHigh: Wire.Current.temperature,
            expectedLow: Wire.Current.temperature,
            expectedPrecipitationChance: 0
        ),
        DailyFallback(
            label: "a null chance entry reads as no chance",
            high: "[\(Wire.Daily.high)]",
            low: "[\(Wire.Daily.low)]",
            precipitation: "[null]",
            expectedHigh: Wire.Daily.high,
            expectedLow: Wire.Daily.low,
            expectedPrecipitationChance: 0
        ),
        DailyFallback(
            label: "a reported chance is a whole percentage on the wire",
            high: "[\(Wire.Daily.high)]",
            low: "[\(Wire.Daily.low)]",
            precipitation: "[60]",
            expectedHigh: Wire.Daily.high,
            expectedLow: Wire.Daily.low,
            expectedPrecipitationChance: 0.6
        ),
    ]

    /// One row of the daylight table: the flag the service sends, and the sky
    /// the sheet must show for it. The pairing is named here rather than
    /// inferred from the order of two lists, which is how a day flag once
    /// asserted the night symbol.
    struct DaylightCase: Sendable, CustomStringConvertible {
        let label: String
        let isDay: Int
        let symbol: String

        var description: String { label }
    }

    private static let daylightCases = [
        DaylightCase(
            label: "a daytime flag shows the day sky",
            isDay: Wire.Current.isDay,
            symbol: Wire.Sky.daySymbol
        ),
        DaylightCase(
            label: "a night flag shows the night sky",
            isDay: Wire.Current.isNight,
            symbol: Wire.Sky.nightSymbol
        ),
    ]

    private static let malformedPayloads = [
        MalformedPayload(label: "a truncated document", body: "{\"current\": {"),
        MalformedPayload(label: "an empty body", body: ""),
        MalformedPayload(
            label: "a document with no current block",
            body: """
            {"daily": {"temperature_2m_max": [17.4], "temperature_2m_min": [9.1], \
            "precipitation_probability_max": [35]}}
            """
        ),
        // A string where the degree reading goes, which is valid JSON and the
        // wrong type: the decoder must refuse it just the same.
        MalformedPayload(label: "a temperature that is not a number", body: Wire.payload(temperature: #""warm""#)),
    ]

    @Test("A full payload lands on every field of the reading")
    func payloadMapsOntoTheReading() async throws {
        let testSubject = makeProvider(answer: .http(status: Wire.ok, body: Wire.payload()))

        let reading = try await testSubject.current(at: Wire.fix)

        #expect(reading.temperature == Wire.Current.temperature)
        #expect(reading.feelsLike == Wire.Current.feelsLike)
        #expect(reading.high == Wire.Daily.high)
        #expect(reading.low == Wire.Daily.low)
        #expect(reading.precipitationChance == Wire.precipitationChance)
        #expect(reading.windSpeed == Wire.Current.windSpeed)
        #expect(reading.condition == Wire.Sky.label)
        #expect(reading.symbolName == Wire.Sky.daySymbol)
    }

    /// The daily window is a promise the sheet keeps even when the model has
    /// nothing to say: a missing high is the current temperature, and a missing
    /// chance is no chance rather than a decode failure.
    @Test("Daily values that are missing fall back instead of failing", arguments: Self.dailyFallbacks)
    func missingDailyFallsBack(_ fallback: DailyFallback) async throws {
        let testSubject = makeProvider(
            answer: .http(
                status: Wire.ok,
                body: Wire.payload(
                    high: fallback.high,
                    low: fallback.low,
                    precipitation: fallback.precipitation
                )
            )
        )

        let reading = try await testSubject.current(at: Wire.fix)

        #expect(reading.high == fallback.expectedHigh)
        #expect(reading.low == fallback.expectedLow)
        #expect(reading.precipitationChance == fallback.expectedPrecipitationChance)
    }

    /// `is_day` arrives as an integer and is the only thing that decides which
    /// symbol the sheet shows after dark.
    @Test("is_day decides which sky the reading reports", arguments: Self.daylightCases)
    func dayFlagPicksTheSky(_ daylight: DaylightCase) async throws {
        let testSubject = makeProvider(
            answer: .http(status: Wire.ok, body: Wire.payload(isDay: daylight.isDay))
        )

        let reading = try await testSubject.current(at: Wire.fix)

        #expect(reading.condition == Wire.Sky.label)
        #expect(reading.symbolName == daylight.symbol)
    }

    /// The privacy promise, pinned where the position leaves the device: two
    /// decimals is the whole rule, and this is the request that has to carry it.
    /// If the rounding moves out of the provider, or the provider starts
    /// forwarding the raw fix, a doorway travels instead of a town.
    @Test("The request carries a rounded coordinate and asks in metric for one day")
    func requestIsRoundedAndMetric() async throws {
        let testSubject = makeProvider(answer: .http(status: Wire.ok, body: Wire.payload()))

        _ = try await testSubject.current(at: Wire.fix)

        let sent = StubURLProtocol.exchange.requests
        #expect(sent.count == 1, "One reading sent \(sent.count) requests.")
        let url = try #require(sent.first)
        #expect(url.host() == Wire.host)

        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        // A duplicated parameter would send two values behind one name, so the
        // first wins here and the value checks stay honest.
        let query = Dictionary(
            queryItems.map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { first, _ in first }
        )

        #expect(query["latitude"] == Wire.roundedLatitude)
        #expect(query["longitude"] == Wire.roundedLongitude)
        // Nothing finer than the two decimals above may survive into the URL.
        #expect(!url.absoluteString.contains("45.4723"))
        #expect(query["wind_speed_unit"] == Wire.windSpeedUnit)
        #expect(query["forecast_days"] == Wire.forecastDays)
        #expect(
            query["current"]?.split(separator: ",").map(String.init).sorted() == Wire.currentItems.sorted()
        )
        #expect(
            query["daily"]?.split(separator: ",").map(String.init).sorted() == Wire.dailyItems.sorted()
        )
    }

    /// The service refuses in the status, not in the body, so the code is what
    /// the sheet's wording has to carry.
    @Test("A failing status throws weatherUnavailable naming the code", arguments: [400, 404, 503])
    func failingStatusMentionsTheCode(_ status: Int) async {
        let testSubject = makeProvider(answer: .http(status: status, body: Wire.payload()))

        do {
            let reading = try await testSubject.current(at: Wire.fix)
            Issue.record("A \(status) answer produced a reading at \(reading.temperature)°.")
        } catch {
            let reason = weatherUnavailableReason(error)
            #expect(reason?.contains("\(status)") == true, "The error must name the status: \(error)")
        }
    }

    /// A response that never was HTTP has no status to report, and it still is
    /// not a forecast: it must fail as unavailable rather than reach the decoder.
    @Test("An answer that is not HTTP is unavailable rather than decoded")
    func nonHTTPAnswerIsUnavailable() async {
        let testSubject = makeProvider(answer: .notHTTP)

        do {
            let reading = try await testSubject.current(at: Wire.fix)
            Issue.record("A non-HTTP answer produced a reading at \(reading.temperature)°.")
        } catch {
            let reason = weatherUnavailableReason(error)
            #expect(reason?.contains("error (0)") == true, "The error must report the missing status: \(error)")
        }
    }

    /// A body that is not the document it claims to be is the decoder's
    /// failure, not the weather's: dressing it as `weatherUnavailable` would put
    /// decoder jargon on the sheet. It has to come back as itself, and take the
    /// whole reading down rather than leave half a forecast behind.
    @Test("A malformed payload throws instead of returning half a reading", arguments: Self.malformedPayloads)
    func malformedPayloadThrows(_ payload: MalformedPayload) async throws {
        let testSubject = makeProvider(answer: .http(status: Wire.ok, body: payload.body))

        await #expect(throws: DecodingError.self) {
            try await testSubject.current(at: Wire.fix)
        }
    }
}

// MARK: - Weather codes

/// The WMO table, read as the sheet reads it: every code the app can meet has
/// wording and a symbol, the symbol changes after dark only where the sky does,
/// and a code nobody has seen still produces a reading.
@Suite("Weather codes")
struct WeatherCodeTests {

    /// One row of the table: the code, the wording it must read as, and the
    /// symbol for each half of the day. Where the two symbols agree the sky does
    /// not change after dark, and the row says so instead of the test guessing.
    struct SkyCase: Sendable, CustomStringConvertible {
        let code: Int
        let label: String
        let daySymbol: String
        let nightSymbol: String

        var description: String { "code \(code) (\(label))" }
    }

    /// Every code the table handles, one row each — including 42, which it does
    /// not handle and which must therefore read as unknown rather than trap.
    private static let skyCases = [
        SkyCase(code: 0, label: "Clear", daySymbol: "sun.max", nightSymbol: "moon.stars"),
        SkyCase(code: 1, label: "Mainly clear", daySymbol: "sun.max", nightSymbol: "moon.stars"),
        SkyCase(code: 2, label: "Partly cloudy", daySymbol: "cloud.sun", nightSymbol: "cloud.moon"),
        SkyCase(code: 3, label: "Overcast", daySymbol: "cloud", nightSymbol: "cloud"),
        SkyCase(code: 45, label: "Fog", daySymbol: "cloud.fog", nightSymbol: "cloud.fog"),
        SkyCase(code: 48, label: "Fog", daySymbol: "cloud.fog", nightSymbol: "cloud.fog"),
        SkyCase(code: 51, label: "Drizzle", daySymbol: "cloud.drizzle", nightSymbol: "cloud.drizzle"),
        SkyCase(code: 53, label: "Drizzle", daySymbol: "cloud.drizzle", nightSymbol: "cloud.drizzle"),
        SkyCase(code: 55, label: "Drizzle", daySymbol: "cloud.drizzle", nightSymbol: "cloud.drizzle"),
        SkyCase(code: 56, label: "Freezing drizzle", daySymbol: "cloud.sleet", nightSymbol: "cloud.sleet"),
        SkyCase(code: 57, label: "Freezing drizzle", daySymbol: "cloud.sleet", nightSymbol: "cloud.sleet"),
        SkyCase(code: 61, label: "Rain", daySymbol: "cloud.rain", nightSymbol: "cloud.rain"),
        SkyCase(code: 63, label: "Rain", daySymbol: "cloud.rain", nightSymbol: "cloud.rain"),
        SkyCase(code: 65, label: "Heavy rain", daySymbol: "cloud.heavyrain", nightSymbol: "cloud.heavyrain"),
        SkyCase(code: 66, label: "Freezing rain", daySymbol: "cloud.sleet", nightSymbol: "cloud.sleet"),
        SkyCase(code: 67, label: "Freezing rain", daySymbol: "cloud.sleet", nightSymbol: "cloud.sleet"),
        SkyCase(code: 71, label: "Snow", daySymbol: "cloud.snow", nightSymbol: "cloud.snow"),
        SkyCase(code: 73, label: "Snow", daySymbol: "cloud.snow", nightSymbol: "cloud.snow"),
        SkyCase(code: 75, label: "Snow", daySymbol: "cloud.snow", nightSymbol: "cloud.snow"),
        SkyCase(code: 77, label: "Snow", daySymbol: "cloud.snow", nightSymbol: "cloud.snow"),
        SkyCase(code: 80, label: "Rain showers", daySymbol: "cloud.rain", nightSymbol: "cloud.rain"),
        SkyCase(code: 81, label: "Rain showers", daySymbol: "cloud.rain", nightSymbol: "cloud.rain"),
        SkyCase(code: 82, label: "Heavy showers", daySymbol: "cloud.heavyrain", nightSymbol: "cloud.heavyrain"),
        SkyCase(code: 85, label: "Snow showers", daySymbol: "cloud.snow", nightSymbol: "cloud.snow"),
        SkyCase(code: 86, label: "Snow showers", daySymbol: "cloud.snow", nightSymbol: "cloud.snow"),
        SkyCase(code: 95, label: "Thunderstorm", daySymbol: "cloud.bolt.rain", nightSymbol: "cloud.bolt.rain"),
        SkyCase(
            code: 96,
            label: "Thunderstorm with hail",
            daySymbol: "cloud.bolt.rain",
            nightSymbol: "cloud.bolt.rain"
        ),
        SkyCase(
            code: 99,
            label: "Thunderstorm with hail",
            daySymbol: "cloud.bolt.rain",
            nightSymbol: "cloud.bolt.rain"
        ),
        SkyCase(code: 42, label: "Unknown", daySymbol: "cloud", nightSymbol: "cloud"),
    ]

    /// One test per row: a code the app meets and the table leaves unnamed is a
    /// code that reaches the sheet as nothing at all.
    @Test("Every weather code reads as the sky the table names", arguments: Self.skyCases)
    func codeReadsAsItsSky(_ sky: SkyCase) {
        let testSubject = OpenMeteo.Sky(code: sky.code, isDay: true)

        #expect(testSubject.label == sky.label)
        #expect(testSubject.symbolName == sky.daySymbol)
    }

    /// The same rows after dark. The wording does not change with the hour, and
    /// the codes that name two symbols are the two clear skies — a code that put
    /// a sun on a night reading shows here.
    @Test("After dark a code keeps its wording and takes its night symbol", arguments: Self.skyCases)
    func nightKeepsTheWordingAndSwapsTheSymbol(_ sky: SkyCase) {
        let testSubject = OpenMeteo.Sky(code: sky.code, isDay: false)

        #expect(testSubject.label == sky.label)
        #expect(testSubject.symbolName == sky.nightSymbol)
    }

    /// The table is the list of codes covered, so a duplicated row is the one
    /// way a code could be left out without anybody noticing.
    @Test("No code is listed twice")
    func everyCodeAppearsOnce() {
        let codes = Self.skyCases.map(\.code)

        #expect(Set(codes).count == codes.count)
    }
}
