import Foundation
import SwiftData
import SwiftUI

@main
struct FitCheckApp: App {

    /// UI tests pass `-uiTesting` so the app starts from a clean, in-memory
    /// closet. Without it the suite asserts against whatever the device
    /// happens to hold, and a garment added by hand breaks unrelated tests.
    nonisolated static var isUITesting: Bool {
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
    nonisolated static var shouldSeedCloset: Bool {
        ProcessInfo.processInfo.arguments.contains("-seedCloset")
    }

    /// Fills the closet with `DemoCloset` for screenshots. Kept apart from
    /// `-seedCloset`, which the UI tests count garments in.
    nonisolated static var shouldSeedDemo: Bool {
        ProcessInfo.processInfo.arguments.contains("-seedDemo")
    }

    /// Makes the first store open of a `-uiTesting` launch throw, so one run
    /// lands on `StoreRecoveryView`.
    ///
    /// Nothing else can reach that screen: under `-uiTesting` the store is in
    /// memory, so no file on disk can be broken for real. Only the *first*
    /// open fails — the next one is the one `Start over` runs, and it has to
    /// succeed, or the test would only prove the screen can be shown, never
    /// that it can be left.
    nonisolated static var shouldFailFirstStoreOpen: Bool {
        isUITesting && ProcessInfo.processInfo.arguments.contains("-failFirstStoreOpen")
    }

    /// Built once. As a computed property it was a new container — and a
    /// fresh open of the store, plus a seeding pass — every time SwiftUI
    /// re-evaluated `body`.
    ///
    /// Opening goes through `StoreOpener` rather than `try!`: a store from
    /// another schema used to abort the launch inside `addPersistentStore`,
    /// before the app could say anything.
    private let opener = StoreOpener(open: Self.makeOpen(), delete: Self.deleteStore)

    var body: some Scene {
        WindowGroup {
            launchRoot
        }
    }

    /// The scene root, with the Debug-only benchmark hook attached.
    ///
    /// `-classifierBenchmark` turns a device launch into a headless accuracy
    /// run and leaves its CSV in Documents for the Mac to copy out. The
    /// argument is read by `captureAtLaunch`, which returns at once when it is
    /// absent, so the flag is named in one place rather than two. A release
    /// build compiles the modifier out with the tool it starts.
    @ViewBuilder
    private var launchRoot: some View {
        #if DEBUG
        StoreGate(opener: opener)
            // Hung off the gate rather than a tab: the benchmark reads the
            // bundled catalogue, not the closet, so it still runs when the
            // store comes up on the recovery screen. `.task` fires once, when
            // the root appears.
            .task { await ClassifierBenchmarkRunner.captureAtLaunch() }
        #else
        StoreGate(opener: opener)
        #endif
    }

    /// The one fork at launch: the app exists only once its store does.
    ///
    /// The other side is not an empty closet. An in-memory fallback would look
    /// like every garment had been deleted, which is a worse lie than the
    /// recovery screen.
    private struct StoreGate: View {
        let opener: StoreOpener

        var body: some View {
            switch opener.state {
            case .ready(let container):
                RootView()
                    .modelContainer(container)
            case .needsRecovery:
                StoreRecoveryView(opener: opener)
            }
        }
    }

    /// The open the scene's opener actually runs.
    ///
    /// `makeContainer` unless `-failFirstStoreOpen` asks for the one-shot
    /// failure, which keeps every ordinary launch — UI test or not — on the
    /// same open it always had. The pending bit is held by reference because
    /// the closure escapes, and it is captured only when the argument is
    /// present, so no production path can ever fail on purpose.
    private nonisolated static func makeOpen() -> () throws -> ModelContainer {
        guard shouldFailFirstStoreOpen else { return makeContainer }

        let failure = FirstOpenFailure()
        return {
            guard failure.isPending else { return try makeContainer() }
            failure.isPending = false
            throw StoreUnreadable.firstOpen
        }
    }

    /// The one-shot switch behind `-failFirstStoreOpen`.
    private final class FirstOpenFailure {
        var isPending = true
    }

    /// What the simulated failure throws. `StoreOpener` only asks whether the
    /// open threw, so the case carries no detail.
    private enum StoreUnreadable: Error {
        case firstOpen
    }

    private nonisolated static func makeContainer() throws -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: Self.isUITesting)
        // Thrown, not trapped: `StoreOpener` turns this into the recovery
        // screen. Forced here it aborted the launch before the app could say
        // anything at all.
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: configuration
        )

        // Seeding writes to the real store when the app is launched without
        // `-uiTesting`, so it only runs into an empty one. Re-launching for a
        // second round of screenshots used to stack another closet on top of
        // the first.
        if isEmpty(container), Self.shouldSeedDemo {
            // The outcome is not acted on here: the scene's content reads
            // `DemoCloset.isBundled` itself and warns on screen when the folder
            // is missing, which is the only thing a caller could do with it.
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

    private nonisolated static func isEmpty(_ container: ModelContainer) -> Bool {
        let context = ModelContext(container)
        let count = try? context.fetchCount(FetchDescriptor<ClothingItem>())
        return (count ?? 0) == 0
    }

    /// Removes the store SwiftData opens by default, so the next attempt starts
    /// from a new one.
    ///
    /// The store is `default.store` in Application Support, and SwiftData writes
    /// a write-ahead log, a shared-memory companion and a support directory for
    /// externally stored values beside it. All four have to go: the log and the
    /// support directory are read back on open, so leaving them behind would
    /// reproduce the failure the reset exists to clear.
    private nonisolated static func deleteStore() throws {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        )

        for name in StoreFiles.deletedOnStartOver {
            let url = support.appending(path: name)
            // A store that never got as far as writing its log has no log to
            // delete; only files that are present are removed.
            if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    /// The names the default `ModelConfiguration` writes. Kept together so a
    /// changed store layout is one edit rather than a hunt through the deleter.
    private enum StoreFiles {
        static let deletedOnStartOver = [
            "default.store",
            "default.store-wal",
            "default.store-shm",
            ".default_SUPPORT",
        ]
    }

    private nonisolated static let seedGarments: [(String, ClothingCategory, Warmth, String)] = [
        ("Denim Jacket", .outerwear, .midLayer, "Indigo, Stone"),
        ("Beige Sweater", .tops, .warm, "Sand"),
        ("White Tee", .tops, .light, "White"),
        ("Dark Trousers", .bottoms, .light, "Charcoal"),
        ("White Sneakers", .shoes, .light, "White"),
    ]
}
