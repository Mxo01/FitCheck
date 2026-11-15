import SwiftUI
import SwiftData

@main
struct FitCheckApp: App {

    /// UI tests pass `-uiTesting` so the app starts from a clean, in-memory
    /// closet. Without it the suite asserts against whatever the device
    /// happens to hold, and a garment added by hand breaks unrelated tests.
    static var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTesting")
    }

    /// True when this app process is only hosting `FitCheckTests`.
    ///
    /// The unit bundle is app-hosted, so `xcodebuild test -only-testing:
    /// FitCheckTests` launches the real app and everything it does at launch
    /// runs inside the suite. This exists to keep that suite offline: a unit
    /// test must never reach the network, prompt for a location, or leave its
    /// coverage dependent on whether a forecast happened to come back.
    ///
    /// `XCTestConfigurationFilePath` is what the runner puts in the host's
    /// environment. UI tests are excluded deliberately — they launch the app
    /// for real, and the screenshot tour needs the forecast on screen.
    static var isUnitTestHost: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            && !isUITesting
    }

    /// Seeds a small closet and one saved look, so UI tests can exercise the
    /// grid, the detail sheet and both deletion paths — none of which an empty
    /// store can reach.
    static var shouldSeedCloset: Bool {
        ProcessInfo.processInfo.arguments.contains("-seedCloset")
    }

    /// Fills the closet with `DemoCloset` for screenshots. Kept apart from
    /// `-seedCloset`, which the UI tests count garments in.
    static var shouldSeedDemo: Bool {
        ProcessInfo.processInfo.arguments.contains("-seedDemo")
    }

    /// Built once. As a computed property it was a new container — and a
    /// fresh open of the store, plus a seeding pass — every time SwiftUI
    /// re-evaluated `body`.
    private let container = Self.makeContainer()

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }

    private static func makeContainer() -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: Self.isUITesting)
        // A failure here means the schema and the store disagree; there is no
        // sensible partial mode to fall back to.
        let container = try! ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: configuration
        )

        // Seeding writes to the real store when the app is launched without
        // `-uiTesting`, so it only runs into an empty one. Re-launching for a
        // second round of screenshots used to stack another closet on top of
        // the first.
        if isEmpty(container), Self.shouldSeedDemo {
            DemoCloset.seed(into: ModelContext(container))
        } else if isEmpty(container), Self.shouldSeedCloset {
            let context = ModelContext(container)
            let garments = Self.seedGarments.map {
                ClothingItem(name: $0.0, category: $0.1, warmth: $0.2, colours: $0.3)
            }
            for garment in garments { context.insert(garment) }

            // One saved look too: the Outfits tab has no way to reach a row
            // otherwise, and the swipe-to-delete needs something to swipe.
            let outfit = Outfit(
                name: "Everyday Layers",
                weatherSummary: "16°C overcast",
                items: Array(garments.prefix(3))
            )
            context.insert(outfit)
            try? context.save()
        }

        return container
    }

    private static func isEmpty(_ container: ModelContainer) -> Bool {
        let context = ModelContext(container)
        let count = try? context.fetchCount(FetchDescriptor<ClothingItem>())
        return (count ?? 0) == 0
    }

    private static let seedGarments: [(String, ClothingCategory, Warmth, String)] = [
        ("Denim Jacket", .outerwear, .midLayer, "Indigo, Stone"),
        ("Beige Sweater", .tops, .warm, "Sand"),
        ("White Tee", .tops, .light, "White"),
        ("Dark Trousers", .bottoms, .allSeason, "Charcoal"),
        ("White Sneakers", .shoes, .allSeason, "White"),
    ]
}
