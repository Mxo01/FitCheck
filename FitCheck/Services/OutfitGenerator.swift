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
    /// `nil` when nothing was recorded: the model judges from the rest.
    let season: Season?
    let bodyArea: BodyArea?
    let role: GarmentRole?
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
        season: Season? = nil,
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
        self.bodyArea = bodyArea
        self.role = role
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

    /// The one catalog these sentences live in.
    private static let table = "Services"

    /// The title as the screen writes it.
    ///
    /// The English `title` above stays for the stored cases the suite compares;
    /// what a person reads is resolved here, in the language on screen.
    func title(_ l: Localization) -> String {
        switch self {
        case .deviceNotEligible: l("Apple Intelligence isn't available", table: Self.table)
        case .notEnabled: l("Apple Intelligence is switched off", table: Self.table)
        case .modelNotReady: l("Apple Intelligence is still preparing", table: Self.table)
        case .failed: l("Couldn't style a look", table: Self.table)
        }
    }

    /// The sentence under the title, in the wearer's language.
    ///
    /// `.failed` deliberately drops its payload here. That string is the
    /// framework's own English and it is data — the `message` property still
    /// carries it for logs and tests — while the screen gets one calm sentence
    /// of its own rather than a technical reason it cannot act on.
    func message(_ l: Localization) -> String {
        switch self {
        case .deviceNotEligible:
            l("Fit Check builds every outfit on this iPhone's own model, and this device doesn't support it.", table: Self.table)
        case .notEnabled:
            l("Turn it on in Settings › Apple Intelligence & Siri, then come back and try again.", table: Self.table)
        case .modelNotReady:
            l("The model is still downloading in the background. This usually takes a few minutes.", table: Self.table)
        case .failed:
            l("Apple Intelligence couldn't finish this. Try again.", table: Self.table)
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

/// One answer from the stylist: what to wear, and what it says about it.
///
/// Everything here is the model's. Whether the look is complete — whether the
/// closet can dress someone for this at all — is its judgement too, read off
/// the same listing it chose from.
struct Look: Sendable, Equatable {
    var ids: [PersistentIdentifier]
    var isComplete: Bool
    /// A short name for the look, used when it is saved.
    var title: String
    /// Shown under the collage: why it suits the moment or, for an incomplete
    /// look, what the closet is missing.
    var message: String
}

/// The outcome of a generation attempt.
enum GenerationOutcome: Sendable {
    case look(Look)
    case unavailable(ModelUnavailability)
}

/// Picks a look from the closet using Apple Intelligence.
///
/// The app gathers facts — the wearer's words, the time, the place, the
/// weather, their preferences, the closet — and `StylistPrompt` writes them
/// into one template. Every judgement after that is the model's: which
/// garments, whether the day calls for a layer, which accessories belong,
/// whether the closet can finish the look at all.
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
        /// 0 = runs cold (dress warmer), 100 = runs hot.
        var coldSensitivity: Int
        var preferredStyle: String
        /// How much of a look the wearer asked for. The instructions read it,
        /// and so does the schema's element cap: one value, three effects.
        var lookScope: UserSettings.LookScope
        /// The language the title and the message must be written in, as the
        /// catalog code the interface resolved to (`Localization.modelLanguage`,
        /// which is English when the model cannot speak the one on screen).
        ///
        /// Required, and deliberately without a default: a caller that forgot it
        /// would get an English answer on an Italian screen and no compiler
        /// complaint to say so.
        var language: String
        /// Garments to pass over — the look currently on screen.
        var excluding: Set<PersistentIdentifier> = []
        /// The moment being dressed for. The model reads the season, the
        /// daylight and the kind of day off this and the place.
        var now: Date = .now
        /// The language the *interface* is speaking, so the guard's own copy —
        /// the empty-closet sentence — is written in it. `language` above is
        /// the model's; the two differ when the model cannot answer in the
        /// one on screen, and the closet notice follows the screen.
        var localization: Localization = .english
    }

    /// Upper bound on how many garments are described to the model.
    ///
    /// A context-window limit, not a styling decision: the prompt has to fit.
    /// Beyond it the most recently added garments are described.
    static let catalogueLimit = 60

    /// The sentence the home tab shows when the closet holds nothing.
    ///
    /// A function rather than a literal because it is the wearer's copy, and
    /// the generator's own English is only the source language of the key.
    static func emptyClosetMessage(_ l: Localization) -> String {
        l("Your closet is empty, so there is nothing to build a look from yet.", table: "Services")
    }

    static func generate(_ request: Request) async -> GenerationOutcome {
        // Nothing to describe: there is literally no catalogue to send, and a
        // schema with no garment codes cannot be built.
        guard !request.garments.isEmpty else {
            return .look(Look(
                ids: [],
                isComplete: false,
                title: "",
                message: emptyClosetMessage(request.localization)
            ))
        }

        if let reason = ModelUnavailability.current {
            return .unavailable(reason)
        }

        let catalogue = Catalogue(request.garments, limit: catalogueLimit)

        do {
            let session = LanguageModelSession(
                instructions: StylistPrompt.instructions(
                    for: request.lookScope,
                    language: request.language
                )
            )
            let response = try await session.respond(
                to: StylistPrompt.render(request, catalogue: catalogue),
                schema: try catalogue.schema(maximumElements: request.lookScope.maximumElements),
                includeSchemaInPrompt: true,
                // High enough that two taps on Style Me rarely agree, low
                // enough that the look still reads as considered.
                options: GenerationOptions(temperature: 0.9)
            )
            return .look(look(from: response.content, catalogue: catalogue))
        } catch let error as LanguageModelSession.GenerationError {
            return .unavailable(ModelUnavailability(error))
        } catch {
            // Anything else — a schema that wouldn't build, a cancelled task.
            return .unavailable(.failed("Apple Intelligence couldn't finish this. Try again."))
        }
    }

    // MARK: - Reading the answer

    /// Property names shared by the schema and the reader.
    enum Key {
        static let garments = "garmentIDs"
        static let isComplete = "isComplete"
        static let title = "title"
        static let message = "message"
    }

    /// Reads the answer as it is. Nothing here second-guesses the model; it
    /// only turns codes back into garments.
    static func look(from content: GeneratedContent, catalogue: Catalogue) -> Look {
        let codes = (try? content.value([String].self, forProperty: Key.garments)) ?? []
        // The schema limits which codes exist, not how often one appears, and
        // the same garment twice would draw two tiles.
        var seen = Set<String>()
        let ids = codes
            .filter { seen.insert($0).inserted }
            .compactMap { catalogue.garment(for: $0)?.id }

        return Look(
            ids: ids,
            isComplete: (try? content.value(Bool.self, forProperty: Key.isComplete)) ?? false,
            title: text(content, Key.title),
            message: text(content, Key.message)
        )
    }

    private static func text(_ content: GeneratedContent, _ key: String) -> String {
        ((try? content.value(String.self, forProperty: key)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Catalogue

    /// The closet as the model sees it: short codes it can emit, and the
    /// per-request schema that restricts it to exactly those codes.
    struct Catalogue {
        private let byCode: [String: GarmentSnapshot]
        private let codeByID: [PersistentIdentifier: String]
        /// How many garments were actually described, after the context cap.
        let describedCount: Int
        let listing: String

        init(_ garments: [GarmentSnapshot], limit: Int) {
            let described = Array(garments.prefix(limit))

            var byCode: [String: GarmentSnapshot] = [:]
            var codeByID: [PersistentIdentifier: String] = [:]
            var rows = ["code | category | name | colours | warmth | season | covers | role | last worn"]

            for (index, garment) in described.enumerated() {
                let code = String(format: "g%02d", index + 1)
                byCode[code] = garment
                codeByID[garment.id] = code

                // Unrecorded is said as such: the model judges the garment
                // from what *is* known rather than from a default posing as a
                // reading.
                rows.append([
                    code,
                    garment.category.label,
                    garment.name,
                    garment.colours.isEmpty ? "unrecorded" : garment.colours,
                    garment.warmth.label,
                    garment.season?.label ?? "unrecorded",
                    garment.bodyArea?.label ?? "unrecorded",
                    garment.role?.label ?? "unrecorded",
                    garment.daysSinceWorn.map { "\($0) days ago" } ?? "never",
                ].joined(separator: " | "))
            }

            self.byCode = byCode
            self.codeByID = codeByID
            self.describedCount = described.count
            self.listing = rows.joined(separator: "\n")
        }

        var codes: [String] { byCode.keys.sorted() }

        func garment(for code: String) -> GarmentSnapshot? { byCode[code] }

        func codes(for ids: Set<PersistentIdentifier>) -> [String] {
            ids.compactMap { codeByID[$0] }.sorted()
        }

        /// Built fresh per request, because the valid ids are this closet's.
        ///
        /// `maximumElements` is the look scope's own cap, passed by `generate`
        /// from the same value the instructions quote — one number, so the
        /// sentence the model reads and the answer it may emit cannot disagree.
        /// The default is the Semplice cap, which is what a bare call means.
        func schema(
            maximumElements: Int = UserSettings.LookScope.simpleMaximumElements
        ) throws -> GenerationSchema {
            let garmentID = DynamicGenerationSchema(
                name: "GarmentID",
                description: "A code from the closet listing",
                anyOf: codes
            )

            let root = DynamicGenerationSchema(
                name: "Look",
                description: "An outfit assembled from the wearer's own clothes",
                properties: [
                    .init(
                        name: Key.garments,
                        description: "The chosen garments, in the order they are put on",
                        schema: DynamicGenerationSchema(
                            arrayOf: DynamicGenerationSchema(referenceTo: "GarmentID"),
                            minimumElements: 1,
                            maximumElements: maximumElements
                        )
                    ),
                    .init(
                        name: Key.isComplete,
                        description: "Whether these garments fully dress the wearer for the moment",
                        schema: DynamicGenerationSchema(type: Bool.self)
                    ),
                    .init(
                        name: Key.title,
                        description: "A name for the look, two to four words",
                        schema: DynamicGenerationSchema(type: String.self)
                    ),
                    .init(
                        name: Key.message,
                        description: "One sentence for the wearer, at most 25 words",
                        schema: DynamicGenerationSchema(type: String.self)
                    ),
                ]
            )

            return try GenerationSchema(root: root, dependencies: [garmentID])
        }
    }
}
