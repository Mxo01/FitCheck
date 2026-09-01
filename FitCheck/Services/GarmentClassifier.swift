import Foundation
import Vision
import UIKit

/// What the review screen prefills after a capture — every field is a guess
/// the user can correct before saving.
struct GarmentCandidate: Equatable {
    var name: String
    var category: ClothingCategory
    var warmth: Warmth
    var colours: String
    var cutout: UIImage?
    var original: UIImage?
}

/// Guesses a garment's category from the photo using Vision's on-device
/// image classifier, then infers a plausible name and warmth.
///
/// The classifier is general-purpose, so its labels are mapped onto our four
/// categories by keyword. Confidence is deliberately not surfaced: the review
/// screen already frames these as guesses to correct.
struct GarmentClassifier {

    static func classify(cutout: UIImage, original: UIImage) async -> GarmentCandidate {
        let labels = await topLabels(for: cutout)
        let category = category(from: labels)
        let colours = GarmentSegmenter.dominantColours(in: cutout)

        return GarmentCandidate(
            name: name(from: labels, category: category, colours: colours),
            category: category,
            warmth: warmth(for: category, labels: labels),
            colours: colours,
            cutout: cutout,
            original: original
        )
    }

    // MARK: Vision

    private static func topLabels(for image: UIImage, limit: Int = 12) async -> [String] {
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

    // MARK: Mapping

    /// Keyword sets ordered most-specific first — "trench coat" must resolve
    /// to outerwear before "coat" is considered as a top.
    private static let categoryKeywords: [(ClothingCategory, [String])] = [
        (.shoes, ["shoe", "sneaker", "boot", "loafer", "sandal", "heel",
                  "trainer", "footwear", "moccasin", "clog"]),
        (.outerwear, ["jacket", "coat", "parka", "blazer", "overcoat", "anorak",
                      "windbreaker", "raincoat", "cardigan", "overshirt", "vest"]),
        (.bottoms, ["trouser", "pant", "jean", "denim", "short", "skirt",
                    "chino", "legging", "slack"]),
        (.tops, ["shirt", "t-shirt", "tee", "sweater", "jumper", "hoodie",
                 "pullover", "blouse", "top", "knit", "sweatshirt", "polo"]),
    ]

    private static func category(from labels: [String]) -> ClothingCategory {
        for (category, keywords) in categoryKeywords {
            if labels.contains(where: { label in
                keywords.contains { label.contains($0) }
            }) {
                return category
            }
        }
        return .tops
    }

    private static let warmthKeywords: [(Warmth, [String])] = [
        (.heavy, ["parka", "overcoat", "puffer", "down", "wool coat"]),
        (.warm, ["sweater", "jumper", "knit", "fleece", "hoodie", "boot", "wool"]),
        (.midLayer, ["jacket", "blazer", "cardigan", "overshirt", "denim"]),
        (.light, ["t-shirt", "tee", "linen", "short", "sandal", "polo"]),
    ]

    private static func warmth(for category: ClothingCategory, labels: [String]) -> Warmth {
        for (warmth, keywords) in warmthKeywords {
            if labels.contains(where: { label in
                keywords.contains { label.contains($0) }
            }) {
                return warmth
            }
        }
        return category == .outerwear ? .midLayer : .allSeason
    }

    /// "Olive Wool Overshirt" — dominant colour plus the classifier's own
    /// noun, title-cased. Falls back to the category when nothing usable
    /// came back.
    private static func name(
        from labels: [String],
        category: ClothingCategory,
        colours: String
    ) -> String {
        let noun = labels.first { label in
            categoryKeywords.contains { _, keywords in
                keywords.contains { label.contains($0) }
            }
        }

        let base = (noun ?? category.label.lowercased())
            .split(separator: ",").first.map(String.init) ?? category.label
        let titled = base
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")

        let leadColour = colours.split(separator: ",").first.map {
            $0.trimmingCharacters(in: .whitespaces)
        }

        guard let leadColour, !leadColour.isEmpty else { return titled }
        return "\(leadColour) \(titled)"
    }
}
