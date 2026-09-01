import Foundation
import SwiftData
import FoundationModels

/// A Sendable projection of a `ClothingItem`.
///
/// SwiftData models are bound to their context and are not `Sendable`, so the
/// generator never sees one. The caller snapshots on the main actor, the
/// generator works on values, and the returned ids are mapped back.
struct GarmentSnapshot: Sendable, Identifiable {
    let id: PersistentIdentifier
    let name: String
    let category: ClothingCategory
    let warmth: Warmth
    /// `nil` when never worn.
    let daysSinceWorn: Int?

    @MainActor
    init(_ item: ClothingItem) {
        id = item.persistentModelID
        name = item.name
        category = item.category
        warmth = item.warmth
        daysSinceWorn = item.daysSinceWorn
    }

    init(
        id: PersistentIdentifier,
        name: String,
        category: ClothingCategory,
        warmth: Warmth,
        daysSinceWorn: Int?
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.warmth = warmth
        self.daysSinceWorn = daysSinceWorn
    }
}

/// The outcome of a generation attempt, mirroring the prototype's terminal
/// home states.
/// There is deliberately no failure case: selection is plain Swift over the
/// closet, and the one part that can be unavailable — Apple Intelligence,
/// which only writes the rationale — falls back to a composed sentence. A
/// generation attempt always ends in one of these two.
enum GenerationOutcome: Sendable {
    case outfit(ids: [PersistentIdentifier], reason: String)
    /// The closet lacks whole essential categories, so no complete look exists.
    case noMatch(missing: [ClothingCategory])
}

/// Picks a look from the closet for the day's conditions.
///
/// Selection is done in Swift — the model is not trusted to invent garments
/// that aren't in the closet. Apple Intelligence is used for the part it is
/// actually good at: explaining the choice in a sentence. When the model is
/// unavailable the explanation falls back to a composed string, so generation
/// never hard-fails just because Apple Intelligence is off.
struct OutfitGenerator {

    struct Request: Sendable {
        var garments: [GarmentSnapshot]
        var weather: WeatherSnapshot
        /// Free-text ask from the composer, e.g. "Dinner with friends".
        var occasion: String?
        /// 0 = runs cold (dress warmer), 100 = runs hot.
        var coldSensitivity: Int
        var preferredStyle: String
        /// Garments to pass over — the look currently on screen. Skipping is
        /// pointless if it hands back what the user just skipped.
        var excluding: Set<PersistentIdentifier> = []
    }

    static func generate(_ request: Request) async -> GenerationOutcome {
        let missing = ClothingCategory.essentials.filter { category in
            !request.garments.contains { $0.category == category }
        }
        guard missing.isEmpty else { return .noMatch(missing: missing) }

        let picks = selectGarments(for: request)
        guard !picks.isEmpty else {
            return .noMatch(missing: ClothingCategory.essentials)
        }

        let reason = await explain(picks: picks, request: request)
        return .outfit(ids: picks.map(\.id), reason: reason)
    }

    /// A partial look for when the closet is missing categories — the
    /// "Show a partial look" escape hatch.
    static func partial(_ request: Request) -> [PersistentIdentifier] {
        selectGarments(for: request).map(\.id)
    }

    // MARK: Selection

    private static func selectGarments(for request: Request) -> [GarmentSnapshot] {
        // Shift the target warmth band by how the user runs: someone who runs
        // cold gets a warmer band than the raw temperature implies.
        let shift = Double(50 - request.coldSensitivity) / 25.0
        let feelsLike = request.weather.feelsLike - shift
        let band = Warmth.suited(toFeelsLike: feelsLike)

        let look = ClothingCategory.layeringOrder.compactMap { category -> GarmentSnapshot? in
            let pool = request.garments.filter { $0.category == category }
            guard !pool.isEmpty else { return nil }

            // Outerwear is optional: skip it when the day doesn't call for a
            // layer, rather than forcing a coat into a mild forecast.
            if category == .outerwear, band.lowerBound < 2 { return nil }

            return best(from: pool, excluding: request.excluding, band: band)
        }

        return look + accessories(for: request, feelsLike: feelsLike, band: band)
    }

    /// Accessories are never part of a complete outfit, so each one has to be
    /// *asked for* by the day or the occasion before it is considered. A mild
    /// afternoon with nothing written in the box yields a plain look, which is
    /// the point: a scarf suggested at 20°C is noise.
    private static func accessories(
        for request: Request,
        feelsLike: Double,
        band: ClosedRange<Int>
    ) -> [GarmentSnapshot] {
        ClothingCategory.accessories.compactMap { category -> GarmentSnapshot? in
            guard wants(category, feelsLike: feelsLike, request: request) else { return nil }
            let pool = request.garments.filter { $0.category == category }
            guard !pool.isEmpty else { return nil }
            return best(from: pool, excluding: request.excluding, band: band)
        }
    }

    private static func wants(
        _ category: ClothingCategory,
        feelsLike: Double,
        request: Request
    ) -> Bool {
        let occasion = (request.occasion ?? "").lowercased()
        func asks(_ words: [String]) -> Bool {
            words.contains { occasion.contains($0) }
        }

        switch category {
        // Thresholds are in *adjusted* degrees, so someone who runs cold
        // reaches for a scarf earlier than someone who runs hot.
        case .scarves: return feelsLike <= 11
        case .hats: return feelsLike <= 6
        case .socks: return feelsLike <= 13
        // Bright and mild. Sunglasses on a cold clear morning are a stretch,
        // and a placeholder forecast names no condition at all.
        case .glasses:
            guard !request.weather.isPlaceholder, feelsLike > 13 else { return false }
            let sky = request.weather.condition.lowercased()
            return sky.contains("clear") || sky.contains("sun")
        case .jewellery:
            return asks(["dinner", "date", "party", "drinks", "wedding", "formal", "evening"])
        case .belts:
            return asks(["office", "work", "meeting", "interview", "smart", "formal"])
        case .outerwear, .tops, .bottoms, .shoes: return false
        }
    }

    /// The best garment in a category that isn't one the user just skipped.
    ///
    /// The exclusion is a preference, not a rule: a closet with a single pair
    /// of shoes would otherwise lose its shoes on the first skip, and an
    /// incomplete look is worse than a repeated one.
    private static func best(
        from pool: [GarmentSnapshot],
        excluding: Set<PersistentIdentifier>,
        band: ClosedRange<Int>
    ) -> GarmentSnapshot? {
        let fresh = pool.filter { !excluding.contains($0.id) }
        let candidates = fresh.isEmpty ? pool : fresh

        return candidates.max { lhs, rhs in
            score(lhs, band: band) < score(rhs, band: band)
        }
    }

    /// Higher is better. Warmth fit dominates; recency breaks ties so the
    /// same shirt doesn't come back three days running.
    private static func score(_ garment: GarmentSnapshot, band: ClosedRange<Int>) -> Double {
        let warmthFit: Double = band.contains(garment.warmth.rank)
            ? 10
            : -Double(min(
                abs(garment.warmth.rank - band.lowerBound),
                abs(garment.warmth.rank - band.upperBound)
            )) * 3

        // Never worn sorts as "long ago" so new garments surface early.
        let restDays = Double(garment.daysSinceWorn ?? 30)
        let recency = min(restDays, 30) / 6

        // A small deterministic jitter keeps repeat taps from returning an
        // identical look while staying stable within one generation.
        let jitter = Double(abs(garment.name.hashValue % 100)) / 400

        return warmthFit + recency + jitter
    }

    // MARK: Explanation

    private static func explain(picks: [GarmentSnapshot], request: Request) async -> String {
        // With no real forecast there is nothing for the model to reason
        // about, and inviting it to would produce invented weather.
        guard !request.weather.isPlaceholder,
              case .available = SystemLanguageModel.default.availability else {
            return fallbackReason(picks: picks, request: request)
        }

        let session = LanguageModelSession(instructions: """
            You explain outfit choices for Fit Check, an on-device iOS styling app.
            Write exactly one sentence, at most 22 words, in a calm and factual British
            English register. Mention the weather and why the layers suit it. Never
            invent garments beyond the ones listed, never use exclamation marks, and
            never address the reader as "you look".
            """)

        let garments = picks
            .map { "\($0.name) (\($0.category.label), \($0.warmth.label))" }
            .joined(separator: "; ")
        let occasion = request.occasion.map { "The wearer asked for: \($0)." } ?? ""

        let prompt = """
            Weather: \(Int(request.weather.temperature.rounded()))°C, \
            feels like \(Int(request.weather.feelsLike.rounded()))°C, \
            \(request.weather.condition.lowercased()).
            Preferred style: \(request.preferredStyle).
            \(occasion)
            Chosen garments: \(garments).
            """

        do {
            let response = try await session.respond(
                to: prompt,
                options: GenerationOptions(temperature: 0.7)
            )
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? fallbackReason(picks: picks, request: request) : text
        } catch {
            return fallbackReason(picks: picks, request: request)
        }
    }

    /// Used when Apple Intelligence is unavailable or declines to answer.
    private static func fallbackReason(picks: [GarmentSnapshot], request: Request) -> String {
        // Never quote a temperature that was invented as a stand-in.
        guard !request.weather.isPlaceholder else {
            if let occasion = request.occasion, !occasion.isEmpty {
                return "Picked for “\(occasion)” from pieces you haven't worn recently. Local conditions aren't available, so this assumes a mild day."
            }
            return "Picked from pieces you haven't worn recently. Local conditions aren't available, so this assumes a mild day."
        }

        let temperature = Int(request.weather.temperature.rounded())
        let condition = request.weather.condition.lowercased()

        if let occasion = request.occasion, !occasion.isEmpty {
            return "For “\(occasion)” at \(temperature)°C and \(condition), this reads put-together without overdressing."
        }
        if picks.contains(where: { $0.category == .outerwear }) {
            return "\(condition.capitalized) and \(temperature)°C: a mid layer you can shed by the afternoon."
        }
        return "Built for \(temperature)°C and \(condition) from pieces you haven't worn recently."
    }
}
