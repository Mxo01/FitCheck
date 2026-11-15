import Foundation
import SwiftData

/// The saved-outfits store: filing a look, finding it again, and removing it.
///
/// This lives outside the view because the rules are not visual — when a look
/// is already filed, what counts as the same look, what happens to a row that
/// has already gone — and a view body is unreachable from the unit target.
@MainActor
enum OutfitLibrary {

    /// The saved row holding exactly this look, if there is one.
    ///
    /// A look's identity is the set of garment ids it holds, not its name: the
    /// name comes from the model, so it can neither be compared across saves
    /// nor trusted to stay the same, while the garments are the thing the
    /// wearer actually picked.
    static func existing(
        matching items: [ClothingItem],
        in context: ModelContext
    ) -> Outfit? {
        let ids = Set(items.map(\.persistentModelID))
        guard !ids.isEmpty, let saved = try? context.fetch(FetchDescriptor<Outfit>()) else {
            return nil
        }
        return saved.first { Set($0.items.map(\.persistentModelID)) == ids }
    }

    /// Files a look, or returns the row that already holds it.
    ///
    /// Saving twice is one save: tapping the heart again is common enough —
    /// after a redraw, or because the filled heart never registered — and a
    /// second row for the same pieces just clutters Outfits. An existing row
    /// comes back untouched, with no insert and no save behind it.
    ///
    /// `nil` when there is nothing to file: an outfit row holding no garments
    /// is not a look.
    static func save(
        _ items: [ClothingItem],
        name: String,
        weatherSummary: String,
        in context: ModelContext
    ) -> Outfit? {
        guard !items.isEmpty else { return nil }
        if let alreadySaved = existing(matching: items, in: context) { return alreadySaved }

        let outfit = Outfit(name: name, weatherSummary: weatherSummary, items: items)
        context.insert(outfit)
        try? context.save()
        return outfit
    }

    /// Deletes the row behind `id`, if it is still there.
    ///
    /// The row is re-resolved from the id rather than held: it may already be
    /// gone — deleted from the Outfits tab while the look was on screen — and a
    /// deleted model read here would trap. Returns whether anything was
    /// deleted, so the caller can stay quiet rather than claim a removal that
    /// had already happened elsewhere.
    @discardableResult
    static func remove(_ id: PersistentIdentifier, in context: ModelContext) -> Bool {
        let row = (try? context.fetch(FetchDescriptor<Outfit>()))?
            .first { $0.persistentModelID == id }
        guard let row else { return false }

        context.delete(row)
        try? context.save()
        return true
    }
}
