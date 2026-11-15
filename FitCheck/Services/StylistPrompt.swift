import Foundation

/// What Fit Check says to Apple Intelligence when it asks for an outfit.
///
/// Two parts, both plain text. `instructions(for:)` is fixed per look scope:
/// who the model is, how much of a look this wearer asked for, and what it
/// decides. `render` is the template, one per request: the wearer's own words,
/// enriched with every fact the model needs to judge the moment.
///
/// The app supplies facts and never conclusions. There is no "it's cold, so a
/// coat" here and no list of which pieces a complete outfit needs — the model
/// reads 6°C, a Tuesday morning in Milan and the closet, and decides. Saying
/// what a complete look *covers* is still a fact about the wearer's own
/// definition of complete, not a pick: the garment names stay the model's.
enum StylistPrompt {

    /// The instructions for one request. The scope picks how much of a look
    /// the wearer asked for and the language picks the words the answer is
    /// written in; everything else is the same prompt either way.
    static func instructions(for scope: UserSettings.LookScope, language: String) -> String {
        """
        \(role)

        \(completeness(for: scope))

        \(answer)

        \(answerLanguage(language))
        """
    }

    private static let role = """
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
        """

    /// The one paragraph that differs between the two scopes.
    ///
    /// Both state the cap the schema enforces, so the instruction and the
    /// limit on the answer are the same number. Neither names a garment.
    private static func completeness(for scope: UserSettings.LookScope) -> String {
        switch scope {
        case .simple:
            """
            HOW MUCH LOOK
            This wearer chose "Semplice": the essentials, and one layer only \
            when the day calls for it. At most \(scope.maximumElements) \
            garments, and fewer is a better answer than a padded one.
            An accessory belongs only when the weather demands it — rain, \
            cold, or strong sun. Otherwise leave accessories out entirely. \
            Never choose a piece to fill a count.
            """
        case .complete:
            """
            HOW MUCH LOOK
            This wearer chose "Completo": complete the look by body area. The \
            areas are head (which includes the ears), eyes, neck, upper body, \
            lower body, hands and feet. At most \(scope.maximumElements) \
            garments.
            Cover every area the closet can dress and skip only the ones it \
            cannot. Two garments never cover the same area: one top, one \
            bottom, one pair of shoes, one piece per area.
            The "covers" column of each row says the area that garment covers. \
            Jewellery is a single category spread across several areas — \
            earrings cover head, rings cover hands, a necklace covers neck — \
            so read that column to tell them apart. Two pieces of jewellery \
            are duplicates only when they cover the same area.
            """
        }
    }

    private static let answer = """
        Answer with:
        • garmentIDs: the garments to wear, in the order they go on. Only \
        codes from the closet.
        • isComplete: true only if those garments dress the wearer fully and \
        properly for this moment. If the closet cannot manage that, choose the \
        best you can anyway and answer false.
        • title: a name for the look, two to four words.
        • message: one calm sentence, at most 25 words. If the look is \
        complete, say why it suits the moment. If not, say what the closet is \
        missing. No exclamation marks.
        """

    /// The one sentence that decides the answer's language.
    ///
    /// The instructions themselves stay English: they are the prompt, and a
    /// prompt translated per request would be a second thing to keep true.
    /// Naming the language here is what makes an Italian request come back in
    /// Italian, and an English one in English.
    private static func answerLanguage(_ language: String) -> String {
        """
        ANSWER LANGUAGE
        Write the title and the message in \(languageName(for: language)), \
        whatever language the request is in.
        """
    }

    /// The English name of a language code, for the sentence above.
    ///
    /// English because the instructions are English: an Italian name inside an
    /// English prompt reads as text to copy instead of as a rule. One table, so
    /// a third catalog language is one row here rather than a new arm in a
    /// switch, and a code the table does not carry is asked of `Locale` instead
    /// of being guessed.
    static func languageName(for language: String) -> String {
        if let known = englishNames[language] { return known }
        return Locale(identifier: "en_GB").localizedString(forIdentifier: language) ?? language
    }

    private static let englishNames = ["en": "English", "it": "Italian"]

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
            \(request.now.formatted(moment(in: request.language))), \(weather.locationName.isEmpty ? "place unknown" : weather.locationName)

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

    /// "Wednesday, 14 October 2026 at 8:12" — the moment written the way the
    /// language of the request writes it, so an Italian prompt carries an
    /// Italian date instead of an English one.
    private static func moment(in language: String) -> Date.FormatStyle {
        Date.FormatStyle(date: .complete, time: .shortened)
            .locale(Locale(identifier: language))
    }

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
