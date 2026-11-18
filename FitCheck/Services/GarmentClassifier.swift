import Foundation
import Vision
import UIKit
import FoundationModels

/// What the review screen prefills after a capture — every field is a guess
/// the user can correct before saving.
struct GarmentCandidate: Equatable {
    var name: String
    var category: ClothingCategory
    var warmth: Warmth
    /// `nil` when nobody has said; the stylist judges from the rest.
    var season: Season?
    var bodyArea: BodyArea?
    var role: GarmentRole?
    var colours: String
    var cutout: UIImage?
    var original: UIImage?
}

/// The description Apple Intelligence writes for a captured garment.
///
/// `@Generable` turns this into a schema the sampler is held to, and the
/// `.anyOf` guides pin the two enum fields to values the app actually knows —
/// so a mistyped category is not something to validate afterwards, it is a
/// token the model cannot emit.
@Generable(description: "A description of one garment photographed for a wardrobe app")
struct GarmentDescription {
    /// Asked for first, and deliberately before any judgement: the model that
    /// writes down what it can see — knit or weave, sheen, pattern, hardware,
    /// stitching — reads the picture once more before it chooses a category.
    @Guide(
        description: "What is visibly true of how the garment is made or what it is made of — knit, weave, sheen, pattern, seams, hardware — in at most fifteen words, before saying what it is"
    )
    var observation: String

    @Guide(
        description: "Which kind of garment this is",
        .anyOf(ClothingCategory.allCases.map(\.rawValue))
    )
    var category: String

    @Guide(
        description: "How much insulation it provides — a linen shirt is Light, a jumper over a shirt is Mid layer, a wool coat is Warm, a down parka is Heavy",
        .anyOf(Warmth.allCases.map(\.rawValue))
    )
    var warmth: String

    @Guide(
        description: "The part of the year it is worth suggesting in — a light jacket is Spring, linen and shorts are Summer, a woollen jumper or a trench is Autumn, a parka and boots are Winter, jeans and sneakers are Year-round",
        .anyOf(Season.allCases.map(\.rawValue))
    )
    var season: String

    @Guide(
        description: "The part of the body it covers",
        .anyOf(BodyArea.allCases.map(\.rawValue))
    )
    var bodyArea: String

    @Guide(
        description: "Whether a complete outfit needs one of these, wears it over the essentials, or only adds it when invited",
        .anyOf(GarmentRole.allCases.map(\.rawValue))
    )
    var role: String

    @Guide(description: "One or two colour names, comma separated, never as hex")
    var colours: String

    @Guide(description: "A short shop-style name of two or three words")
    var name: String
}

/// One label Vision's general-purpose classifier returned, with the
/// confidence it attached to it.
///
/// The confidence rides along because it is evidence: "coat 0.73, coat 0.04"
/// says which reading to prefer without the app deciding anything.
struct LabelConfidence: Equatable, Sendable {
    let identifier: String
    /// 0...1, as Vision reports it.
    let confidence: Double
}

/// Everything measured about one capture, before any judgement is made.
///
/// The adapter fills it in from Vision and the segmenter; `prompt(for:)`
/// renders it and is pure. Building the text from a value rather than from an
/// image is what lets the evidence block be tested without a photograph.
struct GarmentEvidence: Equatable, Sendable {
    var labels: [LabelConfidence]
    var colours: [ColourShare]
    /// Width ÷ height of the cut-out's bounding box; `nil` when the cut-out
    /// could not be read.
    var aspectRatio: Double?
}

enum ClassificationError: LocalizedError {
    case modelUnavailable(ModelUnavailability)

    var errorDescription: String? {
        switch self {
        case .modelUnavailable(let reason): reason.message
        }
    }

    var code: String { "ai_unavailable" }

    var reason: ModelUnavailability {
        switch self {
        case .modelUnavailable(let reason): reason
        }
    }
}

/// Describes a photographed garment: what it is, what it covers, how warm,
/// which season, whether a look needs it, what colour, and what to call it.
///
/// Two on-device models in sequence. Vision reads the picture and returns
/// labels with their confidence; `GarmentSegmenter` measures the dominant
/// colours as hex values with the share of the garment each covers. Apple
/// Intelligence then turns that evidence into the fields the review screen
/// shows — and on iOS 27 it also sees the cut-out itself, attached to the same
/// prompt, while iOS 26 reads the measurements alone.
///
/// Nothing here maps labels to categories by keyword, and nothing decides what
/// a colour is called. Those were tables, and a table has never seen the
/// garment: "trench coat" had to be listed before "coat" or it resolved to a
/// top, and a name was two strings glued together. The model reads the same
/// evidence and judges it.
struct GarmentClassifier {

    static func classify(cutout: UIImage, original: UIImage, language: String) async throws -> GarmentCandidate {
        if let reason = ModelUnavailability.current {
            throw ClassificationError.modelUnavailable(reason)
        }

        let labels = await visionLabels(for: cutout)
        let evidence = GarmentEvidence(
            labels: labels,
            colours: GarmentSegmenter.colourShares(in: cutout),
            aspectRatio: cutout.cgImage.map { Double($0.width) / Double($0.height) }
        )

        let session = LanguageModelSession(instructions: instructions(language: language))

        do {
            let description = try await describe(evidence, cutout: cutout, in: session)
            return try candidate(from: description, cutout: cutout, original: original)
        } catch let error as LanguageModelSession.GenerationError {
            throw ClassificationError.modelUnavailable(ModelUnavailability(error))
        } catch is CancellationError {
            // The user backed out. Not a model failure, and not something to
            // put an error screen in front of them for.
            throw CancellationError()
        } catch {
            throw ClassificationError.modelUnavailable(
                .failed("Apple Intelligence couldn't finish this. Try again.")
            )
        }
    }

    /// The live inference, and the only part of this file that needs a model.
    ///
    /// On iOS 27 the cut-out itself goes in with the text: `Attachment` is
    /// `PromptRepresentable`, so the photograph and the measurements arrive as
    /// one prompt. On iOS 26 — the deployment target — the enriched text
    /// evidence is the whole prompt, which is why every measurement above has
    /// to stand on its own.
    ///
    /// The attachment is behind `#if compiler(>=6.4)` because `Attachment` and
    /// `ImageAttachmentContent` arrive with the iOS 27 SDK, and Swift has no
    /// way to test for an SDK version. CI runs Xcode 26.6 with the iOS 26 SDK,
    /// where those names do not exist, so the guarded branch is not compiled
    /// there at all; Xcode 27 ships Swift 6.4, so the device path keeps it.
    private static func describe(
        _ evidence: GarmentEvidence,
        cutout: UIImage,
        in session: LanguageModelSession
    ) async throws -> GarmentDescription {
        let text = prompt(for: evidence)

        // Low: this is a reading of one photograph, not a creative act. Two
        // people photographing the same jumper should agree.
        let options = GenerationOptions(temperature: 0.3)

        #if compiler(>=6.4)
        if #available(iOS 27, *), let cgImage = cutout.cgImage {
            let prompt: Prompt = Prompt {
                text
                Attachment<ImageAttachmentContent>(cgImage)
            }
            return try await session.respond(
                to: prompt,
                generating: GarmentDescription.self,
                options: options
            ).content
        }
        #endif

        return try await session.respond(
            to: text,
            generating: GarmentDescription.self,
            options: options
        ).content
    }

    // MARK: - Vision

    /// Raw labels from Vision's general-purpose classifier — the evidence the
    /// language model reads, with the confidence Vision gave each one. The
    /// threshold is deliberately low and the limit high: more weak signals
    /// describe a garment better than one strong one.
    private static func visionLabels(for image: UIImage, limit: Int = 12) async -> [LabelConfidence] {
        guard let cgImage = image.cgImage else { return [] }

        let request = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage)

        do {
            try handler.perform([request])
        } catch {
            return []
        }

        return (request.results ?? [])
            .filter { $0.confidence > 0.05 }
            .prefix(limit)
            .map {
                LabelConfidence(
                    identifier: $0.identifier.lowercased(),
                    confidence: Double($0.confidence)
                )
            }
    }

    // MARK: - Prompting

    private static let role = """
        You identify clothing for Fit Check, a wardrobe app, from evidence about \
        a single photographed garment laid flat on a surface.

        You are given labels from an image classifier with the confidence it gave \
        each one, the garment's dominant colours with the share of its visible \
        area each covers, and the shape of its cut-out. The labels are noisy: \
        several will be wrong, and some describe the surface rather than the \
        garment. A colour at a few per cent is a highlight or a shadow, not the \
        garment's own colour. Read the whole evidence together rather than \
        trusting any one reading.

        Then, in this order:
        • say what is visibly true of the garment — how it is made, what it looks \
        made of — before deciding anything about it;
        • decide what kind of garment it is, and what part of the body it covers;
        • decide how warm it is to wear, and the part of the year to suggest it in — \
        the warmth and season entries under VOCABULARY say which garments belong \
        to each;
        • decide whether a complete outfit needs one of these ("Essential"), whether \
        it goes over them when the day is cold ("Layer"), or whether it is only \
        worn when the weather or the occasion invites it ("Accessory");
        • name its colours. Say them the way a clothing label would — never as \
        hex, and at most two.

        VOCABULARY
        Every value below is fixed: answer with the raw value exactly as written, \
        never with a synonym of it.

        \(vocabulary)

        Judge each answer from the garment in front of you rather than from its \
        kind: a waistcoat and a parka are both worn over a shirt and are not the \
        same decision, and a linen shirt and an oxford shirt are both tops that \
        belong in different months.

        The name should read like a shop listing: the lead colour or material, \
        then the garment. Two or three words. No punctuation, no brand names.
        """

    /// Every value the five guides pin, one line each, with a one-line
    /// meaning: a model told that "Belts" exists is still guessing what this
    /// app means by "Waist", and a guess about a stored value is a wrong answer
    /// the review screen has to undo.
    ///
    /// Built from `allCases` and an exhaustive `definition(of:)` per enum, so a
    /// new category cannot arrive in the schema without arriving here.
    static var vocabulary: String {
        [
            block("category", ClothingCategory.allCases.map { "• \($0.rawValue): \(definition(of: $0))" }),
            block("warmth", Warmth.allCases.map { "• \($0.rawValue): \(definition(of: $0))" }),
            block("season", Season.allCases.map { "• \($0.rawValue): \(definition(of: $0))" }),
            block("bodyArea", BodyArea.allCases.map { "• \($0.rawValue): \(definition(of: $0))" }),
            block("role", GarmentRole.allCases.map { "• \($0.rawValue): \(definition(of: $0))" }),
        ].joined(separator: "\n\n")
    }

    private static func block(_ title: String, _ lines: [String]) -> String {
        ([title] + lines).joined(separator: "\n")
    }

    private static func definition(of category: ClothingCategory) -> String {
        switch category {
        case .outerwear: "a coat, jacket or similar worn as the outside layer"
        case .tops: "a shirt, blouse, jumper or T-shirt worn on the upper body"
        case .bottoms: "trousers, jeans, a skirt or shorts, worn on the lower body"
        case .shoes: "footwear worn outdoors"
        case .hats: "headwear"
        case .scarves: "a scarf or wrap worn at the neck"
        case .glasses: "spectacles or sunglasses"
        case .jewellery: "a ring, necklace, earring or bracelet"
        case .belts: "a belt worn at the waist over the bottoms"
        case .socks: "hosiery worn on the feet inside shoes"
        }
    }

    private static func definition(of warmth: Warmth) -> String {
        switch warmth {
        case .light: "the lightest level — a linen shirt or a T-shirt"
        case .midLayer: "worn over a shirt — a jumper over a shirt"
        case .warm: "a warm piece — a wool coat or a thick knit"
        case .heavy: "the heaviest level — a down parka or a padded coat"
        }
    }

    private static func definition(of season: Season) -> String {
        switch season {
        case .spring: "mild weather — a light jacket"
        case .summer: "hot weather — linen or shorts"
        case .autumn: "cool weather — a woollen jumper or a trench"
        case .winter: "cold weather — a parka or boots"
        case .yearRound: "worn in any season — jeans, sneakers, belts or socks"
        }
    }

    private static func definition(of area: BodyArea) -> String {
        switch area {
        case .head: "the head"
        case .eyes: "the eyes — glasses and sunglasses"
        case .neck: "the neck"
        case .upperBody: "the torso, shoulders and arms"
        case .waist: "the waist, over the bottoms"
        case .lowerBody: "the hips and legs"
        case .hands: "the hands"
        case .feet: "the feet"
        case .wholeBody: "a one-piece garment covering the torso and the legs together"
        }
    }

    private static func definition(of role: GarmentRole) -> String {
        switch role {
        case .essential: "no complete outfit without one of these"
        case .layer: "worn over the essentials when the day is cold"
        case .accessory: "never required; worn when the weather or the occasion invites it"
        }
    }

    /// The instructions for one capture: English, like every prompt here, plus
    /// the one sentence that decides which language the *wearer* reads.
    ///
    /// Only the name and the colour names are the wearer's to read. The
    /// category, warmth, season, body area and role are the app's own stored
    /// values, so they keep the raw values their guides pin — a translated
    /// "Essential" would not parse back into `GarmentRole`.
    ///
    /// Internal and pure on purpose: a language code in, a string out, with no
    /// model, no image and no I/O. Behind `classify` this sentence would only be
    /// reachable from a capture taken on a device that carries the model, and
    /// neither CI nor the Simulator does — so the one line that decides what
    /// language a garment comes back in could never be checked.
    static func instructions(language: String) -> String {
        """
        \(role)

        \(answerLanguage(language))
        """
    }

    private static func answerLanguage(_ language: String) -> String {
        """
        ANSWER LANGUAGE
        Write the name and the colour names in \(StylistPrompt.languageName(for: language)). \
        Leave category, warmth, season, bodyArea and role exactly as the values \
        their guides list, in English.
        """
    }

    /// The evidence for one capture: the labels Vision returned with the
    /// confidence it gave them, the colours the segmenter measured with their
    /// share of the garment, and the cut-out's own shape, and nothing else.
    ///
    /// There is no language parameter here because the prompt body says nothing
    /// about language — that sentence belongs to `instructions`, where it sits
    /// above the answer rather than beside the evidence. Pure and internal for
    /// the same reason as the instructions: a value in, a string out.
    static func prompt(for evidence: GarmentEvidence) -> String {
        [
            labelsLine(evidence.labels),
            coloursLine(evidence.colours),
            shapeLine(evidence.aspectRatio),
        ].joined(separator: "\n")
    }

    private static func labelsLine(_ labels: [LabelConfidence]) -> String {
        guard !labels.isEmpty else {
            return "Image classifier labels: none — the classifier recognised nothing."
        }
        let readings = labels.map { "\($0.identifier) \(percent($0.confidence))" }
        return "Image classifier labels, most confident first: \(readings.joined(separator: ", "))"
    }

    private static func coloursLine(_ colours: [ColourShare]) -> String {
        guard !colours.isEmpty else {
            return "Dominant colours: none could be sampled."
        }
        let readings = colours.map { "\($0.hex) \(percent($0.share)) of the visible area" }
        return "Dominant colours, most of the garment first: \(readings.joined(separator: ", "))"
    }

    /// The cut-out's proportions. Stated as a ratio with the axis named and the
    /// shape said in words, because a bare 0.52 leaves the model to guess
    /// whether it is looking at a tall garment or a wide one.
    private static func shapeLine(_ aspectRatio: Double?) -> String {
        guard let aspectRatio else {
            return "Cut-out shape: not measurable — judge the silhouette from the labels."
        }
        let stance: String
        if aspectRatio < 1 {
            stance = "taller than wide"
        } else if aspectRatio > 1 {
            stance = "wider than tall"
        } else {
            stance = "about square"
        }
        return "Cut-out shape: \(String(format: "%.2f", aspectRatio)) width ÷ height, so \(stance)."
    }

    private static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    // MARK: - Reading the answer

    private static func candidate(
        from description: GarmentDescription,
        cutout: UIImage,
        original: UIImage
    ) throws -> GarmentCandidate {
        // The guides pin every enum to known raw values. An answer that still
        // doesn't parse is reported as unreadable rather than replaced with an
        // answer the app made up.
        guard let category = ClothingCategory(rawValue: description.category),
              let warmth = Warmth(rawValue: description.warmth) else {
            throw ClassificationError.modelUnavailable(
                .failed("Apple Intelligence answered with something Fit Check couldn't read. Try again.")
            )
        }
        return GarmentCandidate(
            name: description.name.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            warmth: warmth,
            season: Season(rawValue: description.season),
            bodyArea: BodyArea(rawValue: description.bodyArea),
            role: GarmentRole(rawValue: description.role),
            colours: description.colours.trimmingCharacters(in: .whitespacesAndNewlines),
            cutout: cutout,
            original: original
        )
    }
}
