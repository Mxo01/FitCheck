import Foundation
import CoreLocation

/// Open-Meteo's forecast behind the provider seam. Free, keyless, and asked for
/// metric units outright so nothing here has to convert.
///
/// The trade is that a coordinate leaves the device. It arrives here already
/// rounded by the gate in `WeatherService`, which is where the rule lives: a
/// little over a kilometre is far coarser than the fix itself and makes no
/// practical difference to a temperature reading. This request formats with the
/// same `CoordinatePrecision.decimalPlaces` anyway — belt-and-braces, so it
/// stays coarse even if the guarantee upstream ever regresses.
struct OpenMeteoProvider: WeatherProvider {

    /// The session is injected so the request can be pointed at a stub and
    /// exercised without the unit target ever reaching the network. The default
    /// keeps `WeatherProviderKind.make()` — the only production caller — as it
    /// was.
    init(session: URLSession = .shared) {
        self.session = session
    }

    private let session: URLSession

    func current(at coordinate: CLLocationCoordinate2D) async throws -> WeatherReading {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            // Two decimals is a little over a kilometre. The reading is
            // identical at that resolution and the request carries less.
            .init(name: "latitude", value: text(coordinate.latitude)),
            .init(name: "longitude", value: text(coordinate.longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "wind_speed_unit", value: "kmh"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "1")
        ]

        guard let url = components.url else {
            throw WeatherFetchError.weatherUnavailable("Couldn't build the forecast request.")
        }

        let (data, response) = try await session.data(from: url)

        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw WeatherFetchError.weatherUnavailable(
                "The weather service answered with an error (\(code))."
            )
        }

        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let sky = OpenMeteo.Sky(code: payload.current.weatherCode, isDay: payload.current.isDay == 1)

        return WeatherReading(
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

    /// One axis as the request writes it: the seam's precision, never a literal
    /// that could drift from the rule the gate applies.
    private func text(_ value: Double) -> String {
        String(format: "%.\(CoordinatePrecision.decimalPlaces)f", value)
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
}

/// The WMO vocabulary, which is how Open-Meteo describes the sky and the only
/// provider that does. It keeps its own name because no other provider speaks
/// codes: WeatherKit hands over wording and a symbol ready-made.
enum OpenMeteo {

    /// WMO weather codes mapped to wording and an SF Symbol.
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
