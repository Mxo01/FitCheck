import Foundation

/// What Fit Check says to Apple Intelligence when it asks for an outfit.
///
/// Two parts, both plain text. `instructions` is fixed: who the model is and
/// what it decides. `render` is the template, one per request: the wearer's
/// own words, enriched with every fact the model needs to judge the moment.
///
/// The app supplies facts and never conclusions. There is no "it's cold, so a
/// coat" here and no list of what a complete outfit contains — the model reads
/// 6°C, a Tuesday morning in Milan and the closet, and decides.
enum StylistPrompt {

    static let instructions = """
        You are the stylist for Fit Check, an iOS app that dresses someone \
        from the clothes they own. You make every decision about the outfit.

        You receive the wearer's request, the date, time and place, the \
        weather, their preferences and their closet. Use all of it:
        • The request comes first. It may be in any language and may be empty.
        • Read the season, the daylight and the kind of day from the date, \
        the time and the place.
        • Dress for the weather as the wearer will feel it.
        • Each garment row says what is known about it. "unrecorded" means \
        nobody said — judge that garment from its category and name.
        • Pick pieces that go together in colour and formality.
        • Favour garments not worn recently. Avoid the ones on screen now: \
        the wearer asked for something different.

        Answer with:
        • garmentIDs: the garments to wear, in the order they go on. Only \
        codes from the closet.
        • isComplete: true only if those garments dress the wearer fully and \
        properly for this moment. If the closet cannot manage that, choose the \
        best you can anyway and answer false.
        • title: a name for the look, two to four words.
        • message: one calm sentence in British English, at most 25 words. If \
        the look is complete, say why it suits the moment. If not, say what \
        the closet is missing. No exclamation marks.
        """

    /// The prompt for one request. Every line is a fact the app knows; none
    /// is a decision.
    static func render(_ request: OutfitGenerator.Request, catalogue: OutfitGenerator.Catalogue) -> String {
        let weather = request.weather
        let ask = request.occasion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let onScreen = catalogue.codes(for: request.excluding)

        return """
            REQUEST
            \(ask.isEmpty ? "Nothing specific. Dress them for the day." : ask)

            WHEN AND WHERE
            \(request.now.formatted(moment)), \(weather.locationName.isEmpty ? "place unknown" : weather.locationName)

            WEATHER
            \(weather.isPlaceholder ? "Unknown: no forecast is available. Do not mention a temperature." : describe(weather))

            WEARER
            Prefers a \(request.preferredStyle.lowercased()) style. Feels the cold at \
            \(request.coldSensitivity) on a scale from 0 (always cold) to 100 (always warm).

            ON SCREEN NOW
            \(onScreen.isEmpty ? "Nothing." : onScreen.joined(separator: ", "))

            CLOSET
            \(catalogue.listing)
            """
    }

    /// "Wednesday, 14 October 2026 at 8:12" — fixed to one locale so the
    /// model reads the same shape on every device.
    private static let moment = Date.FormatStyle(date: .complete, time: .shortened)
        .locale(Locale(identifier: "en_GB"))

    private static func describe(_ weather: WeatherSnapshot) -> String {
        "\(weather.condition), \(degrees(weather.temperature)) (feels like \(degrees(weather.feelsLike))), "
            + "today between \(degrees(weather.low)) and \(degrees(weather.high)), "
            + "wind \(Int(weather.windSpeed.rounded())) km/h, "
            + "\(Int((weather.precipitationChance * 100).rounded()))% chance of rain."
    }

    private static func degrees(_ value: Double) -> String {
        "\(Int(value.rounded()))°C"
    }
}
