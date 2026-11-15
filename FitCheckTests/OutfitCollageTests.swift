import Foundation
import SwiftData
import Testing
@testable import FitCheck

// MARK: - Collage

/// A saved look makes two promises: ordering may rearrange the garments but
/// never drops one, and the collage window is a declared limit with the rest
/// counted rather than lost.
@Suite("Outfit collage")
struct OutfitCollageTests {

    /// Builds an in-memory container so garments get a real persistent id,
    /// the same way the `ClothingItem` suite does.
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    /// The garments this suite dresses its looks in. One case per piece, so a
    /// failure names the garment instead of an index.
    enum Garment: String, Sendable {
        case coat = "Wool Coat"
        case tee = "White Tee"
        case shirt = "Oxford Shirt"
        case jeans = "Blue Jeans"
        case sneakers = "Sneakers"
        case scarf = "Wool Scarf"
        case belt = "Leather Belt"

        var category: ClothingCategory {
            switch self {
            case .coat: .outerwear
            case .tee, .shirt: .tops
            case .jeans: .bottoms
            case .sneakers: .shoes
            case .scarf: .scarves
            case .belt: .belts
            }
        }

        var warmth: Warmth {
            switch self {
            case .coat: .heavy
            case .tee, .shirt: .light
            case .scarf: .warm
            case .jeans, .sneakers, .belt: .allSeason
            }
        }
    }

    /// One look as it was added, and the order the collage is expected to
    /// stack it in.
    struct OrderingFixture: Sendable {
        let name: String
        let added: [Garment]
        let expected: [Garment]
    }

    /// Six pieces — more than the collage shows, so the window and the "+N"
    /// pill both have something to do.
    private static let sixPieceLook: [Garment] = [
        .coat, .tee, .jeans, .sneakers, .scarf, .belt,
    ]

    private static let orderingFixtures: [OrderingFixture] = [
        OrderingFixture(
            name: "Reverse insertion still stacks outerwear behind the rest",
            added: [.sneakers, .jeans, .tee, .coat],
            expected: [.coat, .tee, .jeans, .sneakers]
        ),
        OrderingFixture(
            name: "An unranked garment follows every ranked one",
            added: [.scarf, .jeans, .coat],
            expected: [.coat, .jeans, .scarf]
        ),
        OrderingFixture(
            name: "Two unranked garments keep the order they were added",
            added: [.belt, .sneakers, .scarf, .tee],
            expected: [.tee, .sneakers, .belt, .scarf]
        ),
    ]

    private func makeItem(_ garment: Garment, in context: ModelContext) -> ClothingItem {
        let item = ClothingItem(
            name: garment.rawValue,
            category: garment.category,
            warmth: garment.warmth
        )
        context.insert(item)
        return item
    }

    private func makeLook(_ garments: [Garment], in context: ModelContext) -> Outfit {
        let outfit = Outfit(name: "Test Look", items: garments.map { makeItem($0, in: context) })
        context.insert(outfit)
        return outfit
    }

    // MARK: - Ordering

    /// The defect this batch fixed: ordering took one garment per ranked
    /// category, so the second top never reached the collage at all.
    @Test("Two garments of the same category both survive, in the order they were added")
    func sameCategorySurvives() throws {
        let context = try makeContext()
        let outfit = makeLook([.tee, .shirt], in: context)
        let testSubject = outfit

        #expect(testSubject.orderedItems.count == 2)
        #expect(
            testSubject.orderedItems.map(\.name) == [Garment.tee.rawValue, Garment.shirt.rawValue]
        )
    }

    @Test(
        "Ranked garments lead in layering order and the unranked follow",
        arguments: Self.orderingFixtures
    )
    func rankedGarmentsLead(fixture: OrderingFixture) throws {
        let context = try makeContext()
        let outfit = makeLook(fixture.added, in: context)
        let testSubject = outfit

        // Reordering may never cost a garment.
        #expect(testSubject.orderedItems.count == fixture.added.count, "\(fixture.name)")
        #expect(
            testSubject.orderedItems.map(\.name) == fixture.expected.map(\.rawValue),
            "\(fixture.name)"
        )
    }

    /// `sorted` is not stable, so the tie-break on the original index is the
    /// only thing keeping two tops either side of a bottom in their own order.
    @Test("Two tops either side of a bottom keep their relative order")
    func orderingIsStable() throws {
        let context = try makeContext()
        let outfit = makeLook([.tee, .jeans, .shirt], in: context)
        let testSubject = outfit

        #expect(
            testSubject.orderedItems.map(\.name)
                == [Garment.tee.rawValue, Garment.shirt.rawValue, Garment.jeans.rawValue]
        )
    }

    /// The accessory fixture the ordering suite keeps, asserted through the
    /// window instead of the list: the tile strip has to reach the scarf.
    @Test("The accessory survives the four-tile window and ends last")
    func accessorySurvivesTheWindow() throws {
        let context = try makeContext()
        let outfit = makeLook([.tee, .jeans, .sneakers, .scarf], in: context)
        let testSubject = outfit

        let collage = testSubject.collage()

        #expect(collage.overflow == 0)
        #expect(collage.visible.last?.category == .scarves)
        #expect(
            collage.visible.map(\.name)
                == [Garment.tee, Garment.jeans, Garment.sneakers, Garment.scarf].map(\.rawValue)
        )
    }

    // MARK: - Collage window

    @Test("The collage shows four tiles by default and counts the rest")
    func defaultWindow() throws {
        let context = try makeContext()
        let outfit = makeLook(Self.sixPieceLook, in: context)
        let testSubject = outfit

        let ordered = testSubject.orderedItems
        let collage = testSubject.collage()

        #expect(Outfit.collageTileLimit == 4)
        #expect(collage.visible.count == Outfit.collageTileLimit)
        #expect(collage.visible.map(\.name) == ordered.prefix(Outfit.collageTileLimit).map(\.name))
        #expect(collage.overflow == ordered.count - collage.visible.count)
    }

    @Test("A limit shows that many tiles and counts the remainder", arguments: [1, 2, 4, 6, 9])
    func windowForLimit(limit: Int) throws {
        let context = try makeContext()
        let outfit = makeLook(Self.sixPieceLook, in: context)
        let testSubject = outfit

        let ordered = testSubject.orderedItems
        let collage = testSubject.collage(limit: limit)

        #expect(collage.visible.count == min(ordered.count, limit))
        #expect(collage.overflow == ordered.count - collage.visible.count)
        // The window is the head of the ordered look, not a re-pick.
        #expect(collage.visible.map(\.name) == ordered.prefix(limit).map(\.name))
        // Tiles plus the "+N" pill add up to the whole look.
        #expect(collage.visible.count + collage.overflow == ordered.count)
    }

    /// Deleting a garment nullifies the relationship rather than cascading, so
    /// an outfit can end up holding nothing — the window has to survive that.
    @Test("An outfit that lost every piece draws an empty collage")
    func emptyLook() throws {
        let context = try makeContext()
        let outfit = makeLook([], in: context)
        let testSubject = outfit

        let collage = testSubject.collage()

        #expect(collage.visible.isEmpty)
        #expect(collage.overflow == 0)
    }

    // MARK: - Saved-at label

    /// The language the caption is asserted in.
    ///
    /// Pinned rather than inherited: the date and the "Saved" copy both follow
    /// the interface language, so an assertion that read the machine's own
    /// would fail on a simulator set to anything else.
    private static let english = Localization.english

    /// One saved look as the closet cell captions it: the weather suffix is
    /// `nil` when the look was saved without conditions.
    struct MetaFixture: Sendable {
        let name: String
        let weatherSummary: String
        let weatherSuffix: String?
    }

    private static let metaFixtures: [MetaFixture] = [
        MetaFixture(
            name: "A look saved without conditions shows the date alone",
            weatherSummary: "",
            weatherSuffix: nil
        ),
        MetaFixture(
            name: "A look saved in overcast weather appends the conditions",
            weatherSummary: "14°C overcast",
            weatherSuffix: "14°C overcast"
        ),
    ]

    @Test("The caption names the save date and appends the weather when there is one",
          arguments: Self.metaFixtures)
    func metaLabelWording(fixture: MetaFixture) throws {
        let context = try makeContext()
        let testSubject = Outfit(
            name: "Test Look",
            createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            weatherSummary: fixture.weatherSummary,
            items: []
        )
        context.insert(testSubject)

        let label = testSubject.metaLabel(Self.english)
        // The date half is locale-dependent, so the caption is asserted by
        // shape: it opens with "Saved" and a date, and the weather follows
        // only when the look recorded one.
        #expect(label.hasPrefix("Saved "), "\(fixture.name)")
        #expect(label.count > "Saved ".count, "\(fixture.name)")
        if let suffix = fixture.weatherSuffix {
            #expect(label.hasSuffix(" · \(suffix)"), "\(fixture.name)")
        } else {
            #expect(!label.contains("·"), "\(fixture.name)")
        }
    }
}
