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
    let season: Season
    let bodyArea: BodyArea
    let role: GarmentRole
    /// Colour names the classifier model wrote, e.g. "Indigo, Stone".
    /// The stylist reads these to build a look that goes together.
    let colours: String
    /// `nil` when never worn.
    let daysSinceWorn: Int?

    @MainActor
    init(_ item: ClothingItem) {
        id = item.persistentModelID
        name = item.name
        category = item.category
        warmth = item.warmth
        season = item.season
        bodyArea = item.bodyArea
        role = item.role
        colours = item.colours
        daysSinceWorn = item.daysSinceWorn
    }

    init(
        id: PersistentIdentifier,
        name: String,
        category: ClothingCategory,
        warmth: Warmth,
        season: Season = .yearRound,
        bodyArea: BodyArea? = nil,
        role: GarmentRole? = nil,
        colours: String = "",
        daysSinceWorn: Int?
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.warmth = warmth
        self.season = season
        self.bodyArea = bodyArea ?? category.typicalBodyArea
        self.role = role ?? category.typicalRole
        self.colours = colours
        self.daysSinceWorn = daysSinceWorn
    }
}

/// Why the on-device model could not be reached.
///
/// Fit Check has no second way to build a look, so this is a terminal state
/// the home tab renders rather than something the generator papers over.
enum ModelUnavailability: Sendable, Equatable {
    case deviceNotEligible
    case notEnabled
    case modelNotReady
    /// The model was reachable but the request failed — context, guardrails,
    /// or a decoding problem. Carries the framework's own wording.
    case failed(String)

    var title: String {
        switch self {
        case .deviceNotEligible: "Apple Intelligence isn't available"
        case .notEnabled: "Apple Intelligence is switched off"
        case .modelNotReady: "Apple Intelligence is still preparing"
        case .failed: "Couldn't style a look"
        }
    }

    var message: String {
        switch self {
        case .deviceNotEligible:
            "Fit Check builds every outfit on this iPhone's own model, and this device doesn't support it."
        case .notEnabled:
            "Turn it on in Settings › Apple Intelligence & Siri, then come back and try again."
        case .modelNotReady:
            "The model is still downloading in the background. This usually takes a few minutes."
        case .failed(let reason):
            reason
        }
    }

    /// Whether offering "Try again" makes sense: an ineligible device will
    /// never succeed, the other three might.
    var isRetryable: Bool { self != .deviceNotEligible }

    /// Why the system model can't be used right now, or `nil` when it can.
    ///
    /// The one place availability is read: the stylist and the garment
    /// classifier both gate on it, and two copies of this switch would drift
    /// the first time a reason is added or reworded.
    static var current: ModelUnavailability? {
        switch SystemLanguageModel.default.availability {
        case .available:
            nil
        case .unavailable(.deviceNotEligible):
            .deviceNotEligible
        case .unavailable(.appleIntelligenceNotEnabled):
            .notEnabled
        case .unavailable(.modelNotReady):
            .modelNotReady
        case .unavailable:
            // A reason added after this was written: say what is true — the
            // model is out of reach — without guessing why.
            .failed("Apple Intelligence isn't available right now.")
        }
    }

    /// Turns a framework error into something a person can act on.
    ///
    /// `localizedDescription` on these reads "The operation couldn't be
    /// completed. (FoundationModels.LanguageModelSession.GenerationError error
    /// -1.)", which was going straight onto the home screen. A message the
    /// reader cannot act on is worse than a short one.
    init(_ error: LanguageModelSession.GenerationError) {
        switch error {
        case .assetsUnavailable:
            self = .modelNotReady
        case .exceededContextWindowSize:
            self = .failed("There was too much to weigh up at once. Try again, or trim the closet.")
        case .guardrailViolation, .refusal:
            self = .failed("Apple Intelligence declined this one. Try describing the day differently.")
        case .unsupportedLanguageOrLocale:
            self = .failed("Apple Intelligence doesn't support this language yet.")
        case .rateLimited:
            self = .failed("Apple Intelligence is busy. Give it a moment and try again.")
        case .concurrentRequests:
            self = .failed("Another request is still running. Try again in a moment.")
        case .unsupportedGuide, .decodingFailure:
            self = .failed("Apple Intelligence answered with something Fit Check couldn't read. Try again.")
        @unknown default:
            self = .failed("Apple Intelligence couldn't finish this. Try again.")
        }
    }
}

/// The outcome of a generation attempt.
enum GenerationOutcome: Sendable {
    case outfit(ids: [PersistentIdentifier], reason: String)
    /// Nothing in the closet covers some part of the body, so no complete
    /// look exists. `partial` carries what the model would wear anyway, so the
    /// "Show a partial look" escape hatch costs no second request.
    case noMatch(missing: [ClothingCategory], partial: [PersistentIdentifier])
    case unavailable(ModelUnavailability)
}

/// Picks a look from the closet using Apple Intelligence.
///
/// Every judgement is the model's: which garments, whether the day calls for a
/// layer, which accessories belong, what the occasion means. There is no
/// scoring, no temperature band and no keyword table here — the closet, the
/// forecast and the wearer's preferences go in as text, and a choice comes back.
///
/// What keeps that safe is `DynamicGenerationSchema`: the schema is built per
/// request from the ids actually in the closet, so the sampler can only emit a
/// garment the wearer owns. Inventing one is not a rule the model is asked to
/// follow, it is a token it cannot produce.
struct OutfitGenerator {

    struct Request: Sendable {
        var garments: [GarmentSnapshot]
        var weather: WeatherSnapshot
        /// Free-text ask from the composer, in any language.
        var occasion: String?
        /// 0 = runs cold (dress warmer), 100 = runs hot. Passed to the model
        /// as-is; how much it should shift the choice is the model's call.
        var coldSensitivity: Int
        var preferredStyle: String
        /// Garments to pass over — the look currently on screen. A preference,
        /// not a rule: the model is told to avoid them where it reasonably can.
        var excluding: Set<PersistentIdentifier> = []
    }

    /// Upper bound on how many garments are described to the model.
    ///
    /// This is a context-window limit, not a styling decision: the prompt has
    /// to fit. Beyond this the most recently added are described, since a
    /// closet that large is being actively curated at its newest end — plus,
    /// whatever their age, the newest garment for each part of the body.
    static let catalogueLimit = 60

    static func generate(_ request: Request) async -> GenerationOutcome {
        // Nothing to describe and nothing to choose from. Not a judgement —
        // there is literally no catalogue to send — and checked first, so an
        // empty closet asks for a garment rather than blaming the model.
        guard !request.garments.isEmpty else {
            return .noMatch(missing: [], partial: [])
        }

        if let reason = ModelUnavailability.current {
            return .unavailable(reason)
        }

        let catalogue = Catalogue(request.garments, limit: catalogueLimit)

        do {
            let schema = try catalogue.schema()
            let session = LanguageModelSession(instructions: Self.instructions)

            let response = try await session.respond(
                to: prompt(for: request, catalogue: catalogue),
                schema: schema,
                includeSchemaInPrompt: true,
                // High enough that two taps on Style Me rarely agree, low
                // enough that the look still reads as considered.
                options: GenerationOptions(temperature: 0.9)
            )

            return outcome(from: response.content, catalogue: catalogue)
        } catch let error as LanguageModelSession.GenerationError {
            return .unavailable(ModelUnavailability(error))
        } catch {
            // Anything else — a schema that wouldn't build, a cancelled task.
            return .unavailable(.failed("Apple Intelligence couldn't finish this. Try again."))
        }
    }

    // MARK: - Reading the answer

    static func outcome(
        from content: GeneratedContent,
        catalogue: Catalogue
    ) -> GenerationOutcome {
        let codes = (try? content.value([String].self, forProperty: Key.garments)) ?? []
        let rationale = ((try? content.value(String.self, forProperty: Key.rationale)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // The schema restricts codes to ones in the catalogue, so this maps
        // cleanly; compactMap covers a duplicate or a stray all the same.
        var seen = Set<String>()
        let picks = codes
            .filter { seen.insert($0).inserted }
            .compactMap { catalogue.garment(for: $0) }
        let ids = picks.map(\.id)

        // Whether the closet *can* dress someone is a fact about the closet,
        // read off the whole of it, not something to take the model's word
        // for: asked, it named gaps in closets that had no gap, and accessory
        // categories nobody needs.
        let gaps = catalogue.closetGaps
        guard gaps.isEmpty else {
            return .noMatch(missing: gaps, partial: ids)
        }

        // The closet can make a complete look, so a choice that leaves part
        // of the body uncovered is the model falling short, not the closet.
        // Presenting it as a finished outfit is the one thing not to do.
        guard Coverage.isComplete(picks) else {
            return .unavailable(.failed("Apple Intelligence left part of the look out. Try again."))
        }

        return .outfit(ids: ids, reason: rationale)
    }

    // MARK: - Prompting

    /// Property names shared by the schema and the reader.
    enum Key {
        static let garments = "garmentIDs"
        static let rationale = "rationale"
    }

    private static let instructions = """
        You are the stylist for Fit Check, an iOS app that dresses someone from \
        the clothes they own. You choose the outfit; nothing else in the app does.

        Every garment carries its own description, written when it was \
        photographed. Read those columns rather than assuming from the category:

        • "role" says what it contributes. A look is complete when the body is \
        covered by garments marked "Essential". A "Layer" goes over those when \
        the day is cold enough to want one. An "Accessory" is never required — \
        reach for one only when the weather or the occasion genuinely asks. A \
        scarf on a mild afternoon is noise.
        • "covers" says where on the body it sits. Two garments covering the \
        same area rarely go on together, a layer excepted.
        • "season" says the part of the year it belongs to. Something out of \
        season needs a reason.
        • Pick pieces that work together: colours that sit well side by side, \
        and a formality that matches the occasion and the wearer's style.
        • Favour garments the wearer hasn't worn recently, and avoid any listed \
        as "currently on screen" unless dropping one would leave the look \
        incomplete.

        A complete outfit covers the upper body, the lower body (or both at \
        once, for a dress or a jumpsuit) and the feet. If the closet cannot \
        manage that, still put your best incomplete selection in garmentIDs.

        Refer to garments only by the codes given. Never name a garment that is \
        not in the list.

        For rationale: exactly one sentence, at most 22 words, in calm factual \
        British English. Mention the conditions and why these pieces suit them. \
        No exclamation marks, and never open with "you look".
        """

    private static func prompt(for request: Request, catalogue: Catalogue) -> String {
        let weather = request.weather
        var lines: [String] = []

        if weather.isPlaceholder {
            // Never hand over invented numbers as if they were a reading.
            lines.append("Conditions: unknown — no forecast is available. Assume a mild, unremarkable day and do not mention a temperature.")
        } else {
            lines.append("""
                Conditions: \(Int(weather.temperature.rounded()))°C, feels like \
                \(Int(weather.feelsLike.rounded()))°C, \(weather.condition.lowercased()), \
                wind \(Int(weather.windSpeed.rounded())) km/h, \
                \(Int((weather.precipitationChance * 100).rounded()))% chance of rain.
                """)
        }

        lines.append("""
            Wearer: prefers a \(request.preferredStyle.lowercased()) register. On a \
            cold-to-hot scale of 0 to 100 where 50 is average, they run \
            \(request.coldSensitivity) — judge for yourself how much that should \
            shift the warmth of what you pick.
            """)

        if let occasion = request.occasion?.trimmingCharacters(in: .whitespacesAndNewlines),
           !occasion.isEmpty {
            // Verbatim and unparsed: the ask may be in any language.
            lines.append("They asked for: \"\(occasion)\"")
        }

        let onScreen = catalogue.codes(for: request.excluding)
        if !onScreen.isEmpty {
            lines.append("Currently on screen (they tapped for something else): \(onScreen.joined(separator: ", "))")
        }

        lines.append("Closet:\n\(catalogue.listing)")

        return lines.joined(separator: "\n\n")
    }

    // MARK: - Catalogue

    /// The closet as the model sees it: short codes it can emit, and the
    /// per-request schema that restricts it to exactly those codes.
    ///
    /// Not private: this is the layer that makes an unconstrained model safe,
    /// so it carries the tests.
    struct Catalogue {
        private let byCode: [String: GarmentSnapshot]
        private let codeByID: [PersistentIdentifier: String]
        /// How many garments were actually described, after the context cap.
        let describedCount: Int
        let listing: String
        /// Categories the *whole* closet — not just the described part —
        /// needs a garment from before any complete look exists.
        let closetGaps: [ClothingCategory]

        init(_ garments: [GarmentSnapshot], limit: Int) {
            let described = Self.fitting(garments, limit: limit)

            var byCode: [String: GarmentSnapshot] = [:]
            var codeByID: [PersistentIdentifier: String] = [:]
            var rows: [String] = []

            for (index, garment) in described.enumerated() {
                let code = String(format: "g%02d", index + 1)
                byCode[code] = garment
                codeByID[garment.id] = code

                let colours = garment.colours.isEmpty ? "unrecorded colour" : garment.colours
                let worn: String
                switch garment.daysSinceWorn {
                case nil: worn = "never worn"
                case 0: worn = "worn today"
                case 1: worn = "worn yesterday"
                case let days?: worn = "worn \(days) days ago"
                }

                let describe = [
                    code,
                    garment.category.label,
                    garment.name,
                    colours,
                    garment.warmth.label,
                    garment.season.label,
                    "covers " + garment.bodyArea.label.lowercased(),
                    garment.role.label,
                    worn,
                ]
                rows.append(describe.joined(separator: " | "))
            }

            self.byCode = byCode
            self.codeByID = codeByID
            self.describedCount = described.count
            self.closetGaps = Coverage.allCases
                .filter { area in !garments.contains(where: area.isCovered(by:)) }
                .map(\.missingCategory)
            self.listing = ([
                "code | category | name | colours | warmth | season | covers | role | last worn"
            ] + rows).joined(separator: "\n")
        }

        /// The garments to describe when the closet outgrows the prompt.
        ///
        /// Newest first, as the caller orders them — but never at the cost of
        /// a whole part of the body. Cutting purely by age left a closet whose
        /// only shoes were among its oldest garments with no shoes in the
        /// prompt at all, so the model could never finish a look from it.
        static func fitting(_ garments: [GarmentSnapshot], limit: Int) -> [GarmentSnapshot] {
            guard garments.count > limit else { return garments }

            var kept = Set<PersistentIdentifier>()
            for area in Coverage.allCases {
                if let newest = garments.first(where: area.isCovered(by:)) {
                    kept.insert(newest.id)
                }
            }
            for garment in garments where kept.count < limit {
                kept.insert(garment.id)
            }
            return garments.filter { kept.contains($0.id) }
        }

        var codes: [String] { byCode.keys.sorted() }

        func garment(for code: String) -> GarmentSnapshot? { byCode[code] }

        func codes(for ids: Set<PersistentIdentifier>) -> [String] {
            ids.compactMap { codeByID[$0] }.sorted()
        }

        /// Built fresh per request, because the valid ids are this closet's.
        func schema() throws -> GenerationSchema {
            let garmentID = DynamicGenerationSchema(
                name: "GarmentID",
                description: "A code from the closet listing",
                anyOf: codes
            )

            let root = DynamicGenerationSchema(
                name: "OutfitChoice",
                description: "An outfit assembled from the wearer's own clothes",
                properties: [
                    .init(
                        name: Key.garments,
                        description: "The chosen garments, in the order they layer",
                        schema: DynamicGenerationSchema(
                            arrayOf: DynamicGenerationSchema(referenceTo: "GarmentID"),
                            minimumElements: 0,
                            maximumElements: 8
                        )
                    ),
                    .init(
                        name: Key.rationale,
                        description: "One sentence, at most 22 words",
                        schema: DynamicGenerationSchema(type: String.self)
                    ),
                ]
            )

            return try GenerationSchema(
                root: root,
                dependencies: [garmentID]
            )
        }
    }
}

// MARK: - Coverage

/// The parts of the body a complete look has to cover.
///
/// This is the one structural fact the app checks rather than asks about: a
/// look with no shoes is not a look, whatever the rationale says. Which
/// garment covers each part is still entirely the model's choice.
enum Coverage: CaseIterable {
    case upperBody
    case lowerBody
    case feet

    /// An accessory never completes a look — socks are not shoes — but any
    /// essential or layer that sits on the right part of the body does.
    func isCovered(by garment: GarmentSnapshot) -> Bool {
        guard garment.role != .accessory else { return false }
        switch self {
        case .upperBody: return garment.bodyArea == .upperBody || garment.bodyArea == .wholeBody
        case .lowerBody: return garment.bodyArea == .lowerBody || garment.bodyArea == .wholeBody
        case .feet: return garment.bodyArea == .feet
        }
    }

    /// What to suggest adding when nothing in the closet covers this part.
    var missingCategory: ClothingCategory {
        switch self {
        case .upperBody: .tops
        case .lowerBody: .bottoms
        case .feet: .shoes
        }
    }

    static func isComplete(_ garments: [GarmentSnapshot]) -> Bool {
        allCases.allSatisfy { area in garments.contains(where: area.isCovered(by:)) }
    }
}
