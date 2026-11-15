import Foundation
import CoreLocation
import WeatherKit

/// WeatherKit's reading of the sky, written against the same seam as
/// Open-Meteo.
///
/// It compiles and it is deliberately not wired: `WeatherProviderKind.active` is
/// `.openMeteo`. WeatherKit is listed by Apple under the paid Developer Program
/// only, so a free signing profile cannot carry its entitlement and this code
/// cannot be exercised — the request fails at runtime, which is also why it has
/// no unit tests: a test would have to fake what it is meant to prove. Flipping
/// is an `entitlements.properties` entry, the App ID capability, and one value.
struct WeatherKitProvider: WeatherProvider {

    func current(at coordinate: CLLocationCoordinate2D) async throws -> WeatherReading {
        // Module-qualified: this app's own `WeatherService` owns that name here.
        //
        // The seam has already rounded this coordinate to two decimals, so it
        // leaves the device as coarsely here as it does on the Open-Meteo path;
        // what differs is that WeatherKit keeps it inside Apple's stack.
        let weather = try await WeatherKit.WeatherService.shared.weather(
            for: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        )

        let now = weather.currentWeather
        // The first daily row is the current calendar day in the device's zone,
        // which is what "today's high and low" means on the sheet.
        let today = weather.dailyForecast.first

        return WeatherReading(
            temperature: now.temperature.converted(to: .celsius).value,
            feelsLike: now.apparentTemperature.converted(to: .celsius).value,
            high: (today?.highTemperature ?? now.temperature).converted(to: .celsius).value,
            low: (today?.lowTemperature ?? now.temperature).converted(to: .celsius).value,
            // Already a 0…1 fraction, which is the unit the seam carries.
            precipitationChance: today?.precipitationChance ?? 0,
            windSpeed: now.wind.speed.converted(to: .kilometersPerHour).value,
            // Wording and SF Symbol straight from WeatherKit: the WMO table is
            // Open-Meteo's, and translating into it here would invent a code
            // this provider never had.
            condition: now.condition.description,
            symbolName: now.symbolName
        )
    }
}
