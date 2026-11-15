import Testing
import Foundation
import SwiftData
import SwiftUI
@testable import FitCheck

// MARK: - Fake

/// The stylist, scripted.
///
/// `AppState` reaches the model through `OutfitGenerating`, so every transition
/// it owns — a complete look, an incomplete one, the model out of reach, the
/// task cancelled — can be driven from here without Apple Intelligence, which
/// neither CI nor the Simulator carries. It records each request so a test can
/// assert on what the state machine asked for, and it can hold its answer until
/// a test says otherwise, which is how a deletion or a reset lands mid-request.
///
/// `generate` is a nonisolated `async` requirement, so the call leaves the main
/// actor and the fake's body runs on the generic executor; a lock guards the
/// recorded state, and the two handshakes make the hold deterministic — the
/// test can wait until the fake is parked before releasing it, and until the
/// generation task has observed its cancellation before the answer comes back.
/// Without them the release can be handed to a continuation that is not
/// installed yet, which is a flake, not a failing promise.
private final class ScriptedGenerator: OutfitGenerating, @unchecked Sendable {
    private let outcome: GenerationOutcome
    private let holdsAnswer: Bool
    private let lock = NSLock()

    private var recorded: [OutfitGenerator.Request] = []

    private var answerContinuation: CheckedContinuation<Void, Never>?
    private var parkWaiters: [CheckedContinuation<Void, Never>] = []
    private var cancelWaiters: [CheckedContinuation<Void, Never>] = []
    private var isParked = false
    private var isCancelled = false

    init(answering outcome: GenerationOutcome, holdsAnswer: Bool = false) {
        self.outcome = outcome
        self.holdsAnswer = holdsAnswer
    }

    var requests: [OutfitGenerator.Request] { lock.withLock { recorded } }

    func generate(_ request: OutfitGenerator.Request) async -> GenerationOutcome {
        lock.withLock { recorded.append(request) }
        if holdsAnswer {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    let waiters: [CheckedContinuation<Void, Never>] = lock.withLock {
                        answerContinuation = continuation
                        isParked = true
                        defer { parkWaiters = [] }
                        return parkWaiters
                    }
                    waiters.forEach { $0.resume() }
                }
            } onCancel: {
                self.observeCancellation()
            }
        }
        return outcome
    }

    /// Waits until the answer is actually being held, so `release` cannot be
    /// handed to a continuation the fake has not installed yet.
    func waitUntilHolding() async {
        await withCheckedContinuation { waiter in
            let alreadyParked = lock.withLock {
                if isParked { return true }
                parkWaiters.append(waiter)
                return false
            }
            if alreadyParked { waiter.resume() }
        }
    }

    /// Waits until the generation task's cancellation has reached the fake,
    /// which is the point after which `Task.isCancelled` is settled for the
    /// answer that follows.
    func waitUntilCancelled() async {
        await withCheckedContinuation { waiter in
            let alreadyCancelled = lock.withLock {
                if isCancelled { return true }
                cancelWaiters.append(waiter)
                return false
            }
            if alreadyCancelled { waiter.resume() }
        }
    }

    /// Hands the held answer back. Only valid after `waitUntilHolding()`: there
    /// is nothing to release before the fake has parked on its continuation.
    func release() {
        let continuation = lock.withLock {
            defer { answerContinuation = nil }
            return answerContinuation
        }
        continuation?.resume()
    }

    private func observeCancellation() {
        let waiters: [CheckedContinuation<Void, Never>] = lock.withLock {
            isCancelled = true
            defer { cancelWaiters = [] }
            return cancelWaiters
        }
        waiters.forEach { $0.resume() }
    }
}

// MARK: - Fixtures

private enum SeamFixture {
    static let lookTitle = "Cold Morning Layers"
    static let lookMessage = "A crisp look for a cold morning."
    static let occasion = "something for the office"
    static let language = "en"

    static let toastTitle = "Outfit saved"
    static let toastSubtitle = "Find it under Outfits."
    static let toastLifetime = Duration.milliseconds(10)
    /// The dismissal is a real delay, so it is polled to a deadline rather than
    /// assumed to have happened after one fixed sleep.
    static let toastDeadline = Duration.milliseconds(500)
    static let toastPollInterval = Duration.milliseconds(5)

    static let weather = WeatherSnapshot(
        temperature: 6.4,
        feelsLike: 4.6,
        high: 9.7,
        low: 3.2,
        precipitationChance: 0.35,
        windSpeed: 17.6,
        condition: "Overcast",
        symbolName: "cloud",
        locationName: "Milan",
        retrievedAt: Date(timeIntervalSince1970: 0)
    )
}

/// One toast kind and the presentation `ToastMessage` promises for it, so the
/// table names the input that failed.
private struct ToastReading: Sendable, CustomStringConvertible {
    let kind: ToastMessage.Kind
    let tint: Color
    let symbol: String

    init(_ kind: ToastMessage.Kind, _ tint: Color, _ symbol: String) {
        self.kind = kind
        self.tint = tint
        self.symbol = symbol
    }

    var description: String { "\(kind)" }
}

private struct Closet {
    let tee: ClothingItem
    let jeans: ClothingItem
    let sneakers: ClothingItem

    var items: [ClothingItem] { [tee, jeans, sneakers] }

    /// The model answers in its own order, not the closet's, and that order is
    /// part of the promise.
    var lookOrder: [ClothingItem] { [jeans, tee, sneakers] }
}

/// A defaults domain of this test only, so the simulator's own settings never
/// decide an outcome.
private func makeScratchDefaults() -> UserDefaults {
    let suite = "FitCheckTests.GenerationSeam.\(UUID().uuidString)"
    return UserDefaults(suiteName: suite)!
}

// MARK: - Suite

/// `AppState.generate` owns four transitions, and the one thing that cannot be
/// verified by looking at the Simulator — where the model does not exist — is
/// whether they actually happen. Behind `OutfitGenerating` each one is scripted
/// here, and the exclusion set, the mid-request deletion and the toast's
/// dismissal are pinned with it.
@MainActor
@Suite("Generation seam")
struct GenerationSeamTests {
    /// The state machine's work is one task on this actor, so yielding runs it;
    /// a wall-clock sleep would only make the test slower, not more certain.
    private static let yieldLimit = 1_000

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private func makeCloset(_ context: ModelContext) -> Closet {
        func garment(_ name: String, _ category: ClothingCategory) -> ClothingItem {
            let item = ClothingItem(name: name, category: category, warmth: .allSeason)
            context.insert(item)
            return item
        }
        return Closet(
            tee: garment("White Tee", .tops),
            jeans: garment("Blue Jeans", .bottoms),
            sneakers: garment("Sneakers", .shoes)
        )
    }

    private func makeSettings() -> UserSettings {
        UserSettings(defaults: makeScratchDefaults())
    }

    private func generate(
        with app: AppState, items: [ClothingItem], settings: UserSettings
    ) {
        app.generate(
            items: items,
            weather: SeamFixture.weather,
            settings: settings,
            occasion: SeamFixture.occasion,
            language: SeamFixture.language,
            localization: .english
        )
    }

    /// Runs the main actor until the condition holds, without a fixed wait: the
    /// state machine's work is one task on this same actor.
    private func settle(
        _ description: String,
        until condition: @autoclosure () -> Bool
    ) async {
        for _ in 0..<Self.yieldLimit {
            if condition() { return }
            await Task.yield()
        }
        Issue.record("The state machine never reached \(description).")
    }

    /// Waits for a real-time effect to a deadline, without asserting on how fast
    /// the machine is. The toast's dismissal is a `Task.sleep`, which yielding
    /// cannot reach the way `settle` reaches the state machine's own work.
    private func poll(
        _ description: String,
        for deadline: Duration,
        until condition: @autoclosure () -> Bool
    ) async {
        let end = ContinuousClock.now + deadline
        while ContinuousClock.now < end {
            if condition() { return }
            try? await Task.sleep(for: SeamFixture.toastPollInterval)
        }
        Issue.record("Never reached \(description) before the deadline.")
    }

    // MARK: - The four transitions

    /// A complete answer is the look on screen: the model's pieces in the
    /// model's order, its words kept, and nothing saved or unavailable left
    /// over from an earlier attempt.
    @Test("A complete look becomes the outfit, in the model's order")
    func completeLookBecomesTheOutfit() async throws {
        let context = try makeContext()
        let closet = makeCloset(context)
        let generator = ScriptedGenerator(
            answering: .look(Look(
                ids: closet.lookOrder.map(\.persistentModelID),
                isComplete: true,
                title: SeamFixture.lookTitle,
                message: SeamFixture.lookMessage
            ))
        )
        let app = AppState(generator: generator)
        let testSubject = app

        generate(with: app, items: closet.items, settings: makeSettings())
        await settle("the outfit state", until: testSubject.homeState == .outfit)

        #expect(testSubject.currentOutfit.map(\.name) == closet.lookOrder.map(\.name))
        #expect(testSubject.aiReason == SeamFixture.lookMessage)
        #expect(testSubject.lookTitle == SeamFixture.lookTitle)
        #expect(testSubject.savedOutfitID == nil)
        #expect(testSubject.modelUnavailability == nil)
        #expect(generator.requests.count == 1)
    }

    /// The model's word on completeness is the route: an incomplete look holds
    /// what it chose in `partialOutfit` for "Show a partial look", and the
    /// screen that shows a whole outfit stays empty.
    @Test("An incomplete look is the partial look, not the outfit")
    func incompleteLookBecomesThePartialLook() async throws {
        let context = try makeContext()
        let closet = makeCloset(context)
        let generator = ScriptedGenerator(
            answering: .look(Look(
                ids: closet.lookOrder.map(\.persistentModelID),
                isComplete: false,
                title: SeamFixture.lookTitle,
                message: SeamFixture.lookMessage
            ))
        )
        let app = AppState(generator: generator)
        let testSubject = app

        generate(with: app, items: closet.items, settings: makeSettings())
        await settle("the no-match state", until: testSubject.homeState == .noMatch)

        #expect(testSubject.partialOutfit.map(\.name) == closet.lookOrder.map(\.name))
        #expect(testSubject.currentOutfit.isEmpty)
        #expect(testSubject.aiReason == SeamFixture.lookMessage)
        #expect(generator.requests.count == 1)
    }

    /// Apple Intelligence out of reach is a terminal screen of its own, and the
    /// reason it carries is the one the generator reported, not a guess.
    @Test("An unavailable model says why it could not answer")
    func unavailableModelReachesTheUnavailableState() async throws {
        let context = try makeContext()
        let closet = makeCloset(context)
        let generator = ScriptedGenerator(answering: .unavailable(.notEnabled))
        let app = AppState(generator: generator)
        let testSubject = app

        generate(with: app, items: closet.items, settings: makeSettings())
        await settle("the unavailable state", until: testSubject.homeState == .unavailable)

        #expect(testSubject.modelUnavailability == .notEnabled)
        #expect(testSubject.currentOutfit.isEmpty)
        #expect(testSubject.partialOutfit.isEmpty)
    }

    /// "Start over" cancels the request in flight. The answer still comes back
    /// — a continuation cannot be cancelled — and it must not land on the
    /// composer the wearer has just returned to.
    @Test("A cancelled generation leaves no look behind")
    func cancelledGenerationLeavesNoLook() async throws {
        let context = try makeContext()
        let closet = makeCloset(context)
        let generator = ScriptedGenerator(
            answering: .look(Look(
                ids: closet.lookOrder.map(\.persistentModelID),
                isComplete: true,
                title: SeamFixture.lookTitle,
                message: SeamFixture.lookMessage
            )),
            holdsAnswer: true
        )
        let app = AppState(generator: generator)
        let testSubject = app

        generate(with: app, items: closet.items, settings: makeSettings())
        await generator.waitUntilHolding()
        #expect(testSubject.isGenerating)

        testSubject.reset()
        // Release only after the task has seen the cancellation, so the answer
        // is applied against a settled `Task.isCancelled`, not a race.
        await generator.waitUntilCancelled()
        generator.release()
        // The task clears `isGenerating` on its way out, after the guard has had
        // its say — the generator counting its answer comes too early to see it.
        // This is what makes the assertions below fail if the guard is dropped.
        await settle("the cancelled generation to finish", until: !testSubject.isGenerating)

        #expect(testSubject.homeState == .composer)
        #expect(testSubject.currentOutfit.isEmpty)
        #expect(testSubject.partialOutfit.isEmpty)
        #expect(testSubject.aiReason.isEmpty)
        #expect(testSubject.lookTitle.isEmpty)
        #expect(testSubject.modelUnavailability == nil)
    }

    // MARK: - What the request carries

    /// Generating again is a skip, and a skip must pass over everything already
    /// shown — the look on screen and the partial one. Both are one set on the
    /// request, with the shared piece counted once.
    @Test("The request excludes both looks already shown")
    func requestExcludesBothLooks() async throws {
        let context = try makeContext()
        let closet = makeCloset(context)
        let generator = ScriptedGenerator(
            answering: .unavailable(.modelNotReady)
        )
        let app = AppState(generator: generator)
        let testSubject = app
        app.currentOutfit = [closet.tee, closet.jeans]
        app.partialOutfit = [closet.jeans, closet.sneakers]

        generate(with: app, items: closet.items, settings: makeSettings())
        await settle("the request", until: !generator.requests.isEmpty)

        let shown = [closet.tee, closet.jeans, closet.sneakers]
        #expect(generator.requests.first?.excluding == Set(shown.map(\.persistentModelID)))
        #expect(generator.requests.first?.excluding == testSubject.exclusionSet)
    }

    /// A garment deleted from the closet while the model was thinking must not
    /// come back as part of the answer — its row is gone, and a SwiftData model
    /// read after that traps. The live pieces keep their order.
    @Test("A garment deleted mid-request is dropped from the look")
    func deletedGarmentIsDroppedFromTheLook() async throws {
        let context = try makeContext()
        let closet = makeCloset(context)
        let generator = ScriptedGenerator(
            answering: .look(Look(
                ids: closet.lookOrder.map(\.persistentModelID),
                isComplete: true,
                title: SeamFixture.lookTitle,
                message: SeamFixture.lookMessage
            )),
            holdsAnswer: true
        )
        let app = AppState(generator: generator)
        let testSubject = app

        generate(with: app, items: closet.items, settings: makeSettings())
        await generator.waitUntilHolding()

        context.delete(closet.jeans)
        generator.release()
        await settle("the outfit state", until: testSubject.homeState == .outfit)

        #expect(testSubject.currentOutfit.map(\.name) == [closet.tee.name, closet.sneakers.name])
    }

    // MARK: - Toast

    /// The toast's dismissal is a task with a delay. It used to be the file's
    /// one untestable path because the delay was a literal; the injected
    /// `toastDuration` is what makes the nil reachable from here.
    @Test("A toast dismisses itself after the injected lifetime")
    func toastDismissesItself() async {
        let generator = ScriptedGenerator(answering: .unavailable(.notEnabled))
        let testSubject = AppState(
            generator: generator,
            toastDuration: SeamFixture.toastLifetime
        )

        testSubject.showToast(
            .success,
            SeamFixture.toastTitle,
            SeamFixture.toastSubtitle
        )
        #expect(testSubject.toast?.title == SeamFixture.toastTitle)

        await poll(
            "a dismissed toast",
            for: SeamFixture.toastDeadline,
            until: testSubject.toast == nil
        )

        #expect(testSubject.toast == nil)
    }

    /// The toast is transient UI, but its colour and symbol are app copy, not a
    /// view's business: the kind decides both, so a new kind cannot arrive with
    /// a symbol it forgot. No view is evaluated to read them.
    @Test(
        "Each toast kind carries its own colour and symbol",
        arguments: [
            ToastReading(.success, Theme.green, "checkmark"),
            ToastReading(.info, Theme.blue, "info"),
            ToastReading(.warning, Theme.orange, "exclamationmark"),
            ToastReading(.error, Theme.red, "xmark")
        ]
    )
    private func toastPresentationFollowsItsKind(_ reading: ToastReading) {
        let message = ToastMessage(
            kind: reading.kind,
            title: SeamFixture.toastTitle,
            subtitle: SeamFixture.toastSubtitle
        )

        #expect(message.tint == reading.tint)
        #expect(message.symbol == reading.symbol)
    }

    // MARK: - The live adapter

    /// `LiveOutfitGenerator` is the build's forwarding path, and an empty
    /// closet is the one answer it can give without a model: `OutfitGenerator`
    /// returns the closet notice before it ever asks Apple Intelligence. That
    /// keeps the new file's one non-forwarding decision exercised here.
    @Test("The live generator answers an empty closet without a model")
    func liveGeneratorAnswersAnEmptyCloset() async {
        let testSubject = LiveOutfitGenerator()
        let settings = makeSettings()

        let outcome = await testSubject.generate(OutfitGenerator.Request(
            garments: [],
            weather: SeamFixture.weather,
            occasion: nil,
            coldSensitivity: settings.coldSensitivity,
            preferredStyle: settings.preferredStyle.rawValue,
            lookScope: settings.lookScope,
            language: SeamFixture.language
        ))

        guard case .look(let look) = outcome else {
            Issue.record("An empty closet must answer as a look, not as an unavailability.")
            return
        }
        #expect(look.ids.isEmpty)
        #expect(!look.isComplete)
        #expect(look.title.isEmpty)
        #expect(look.message == OutfitGenerator.emptyClosetMessage(.english))
    }
}
