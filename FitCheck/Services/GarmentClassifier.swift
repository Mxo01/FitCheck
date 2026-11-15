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
    @Guide(
        description: "Which kind of garment this is",
        .anyOf(ClothingCategory.allCases.map(\.rawValue))
    )
    var category: String

    @Guide(
        description: "How much insulation it provides",
        .anyOf(Warmth.allCases.map(\.rawValue))
    )
    var warmth: String

    @Guide(
        description: "The part of the year it is worth suggesting in",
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
/// Two on-device models in sequence. Vision reads the picture and returns raw
/// labels from its general-purpose classifier; `GarmentSegmenter` measures the
/// dominant colours as hex values. Apple Intelligence then turns that evidence
/// into the four fields the review screen shows.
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
        let swatches = GarmentSegmenter.dominantSwatches(in: cutout)

        let session = LanguageModelSession(instructions: instructions(language: language))

        do {
            let response = try await session.respond(
                to: prompt(labels: labels, swatches: swatches),
                generating: GarmentDescription.self,
                // Low: this is a reading of one photograph, not a creative act.
                // Two people photographing the same jumper should agree.
                options: GenerationOptions(temperature: 0.3)
            )
            return try candidate(from: response.content, cutout: cutout, original: original)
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

    // MARK: - Vision

    /// Raw labels from Vision's general-purpose classifier — the evidence the
    /// language model reads. The threshold is deliberately low and the limit
    /// high: more weak signals describe a garment better than one strong one.
    private static func visionLabels(for image: UIImage, limit: Int = 12) async -> [String] {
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
            .map { $0.identifier.lowercased() }
    }

    // MARK: - Prompting

    private static let role = """
        You identify clothing for Fit Check, a wardrobe app, from evidence about \
        a single photographed garment laid flat on a surface.

        You are given labels from an image classifier and the garment's dominant \
        colours as hex values. The labels are noisy and unranked: several will be \
        wrong, and some describe the surface rather than the garment. Read them \
        together rather than trusting any one.

        Decide, from that evidence alone:
        • what kind of garment it is, and what part of the body it covers;
        • how warm it is to wear, and the part of the year to suggest it in;
        • whether a complete outfit needs one of these ("Essential"), whether it \
        goes over them when the day is cold ("Layer"), or whether it is only \
        worn when the weather or the occasion invites it ("Accessory");
        • what colours it is. Name them the way a clothing label would — never \
        as hex, and at most two.

        Judge each of these from the garment in front of you rather than from \
        its kind: a waistcoat and a parka are both worn over a shirt and are \
        not the same decision, and a linen shirt and an oxford shirt are both \
        tops that belong in different months.

        The name should read like a shop listing: the lead colour or material, \
        then the garment. Two or three words. No punctuation, no brand names.
        """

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

    /// The evidence for one capture: what Vision saw and what the segmenter
    /// sampled, and nothing else.
    ///
    /// There is no language parameter here because the prompt body says nothing
    /// about language — that sentence belongs to `instructions`, where it sits
    /// above the answer rather than beside the evidence. Pure and internal for
    /// the same reason as the instructions: strings in, a string out.
    static func prompt(labels: [String], swatches: [String]) -> String {
        var lines: [String] = []

        lines.append(labels.isEmpty
            ? "Image classifier labels: none — the classifier recognised nothing."
            : "Image classifier labels, unranked: \(labels.joined(separator: ", "))")

        lines.append(swatches.isEmpty
            ? "Dominant colours: none could be sampled."
            : "Dominant colours, most of the garment first: \(swatches.joined(separator: ", "))")

        return lines.joined(separator: "\n")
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
