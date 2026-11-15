import CoreLocation

/// One forecast reading, in the vocabulary the rest of the app already speaks.
///
/// Deliberately thinner than `WeatherSnapshot`: the place name, the retrieval
/// stamp and the display labels are the app's business, not a provider's, so
/// they stay on the snapshot.
struct WeatherReading: Sendable {
    var temperature: Double
    var feelsLike: Double
    var high: Double
    var low: Double
    var precipitationChance: Double
    var windSpeed: Double
    var condition: String
    var symbolName: String
}

/// The one way conditions are read. Everything above this seam — the snapshot,
/// the placeholder, the staleness window — is unaware of who answered.
protocol WeatherProvider: Sendable {
    func current(at coordinate: CLLocationCoordinate2D) async throws -> WeatherReading
}

/// Which provider a build uses.
///
/// The release path is WeatherKit, because the coordinate then never leaves
/// Apple's stack. Today's builds use Open-Meteo because the WeatherKit
/// capability needs the paid Apple Developer Program, and this project has no
/// membership: a WeatherKit build could not be signed onto the phone at all.
/// Open-Meteo's free tier is **non-commercial only**, so shipping a paid app on
/// it would break its licence — a second, independent reason the flip is
/// mandatory before release.
///
/// The flip is three things: add `entitlements.properties` with the WeatherKit
/// capability in `project.yml` and regenerate, enable WeatherKit on the App ID,
/// and change `active` below.
enum WeatherProviderKind: Sendable {
    case openMeteo
    case weatherKit

    static let active: WeatherProviderKind = .openMeteo

    func make() -> any WeatherProvider {
        switch self {
        case .openMeteo: OpenMeteoProvider()
        case .weatherKit: WeatherKitProvider()
        }
    }
}
