import SwiftUI
import SwiftData

/// The prototype's home tab is a state machine; this is that machine, plus
/// the transient UI (toast, confirm, sheets) it drives.
@MainActor
@Observable
final class AppState {

    enum HomeState: Equatable {
        case composer
        case loading
        case outfit
        /// The model judged that the closet can't fully dress the wearer for
        /// this. Its message says what is missing.
        case noMatch
        /// Apple Intelligence could not be reached. Fit Check builds every look
        /// with it and has no second path, so this is a terminal state rather
        /// than something the generator hides.
        case unavailable
    }

    enum AddFlow: Equatable {
        case camera
        case processing
        case review
        /// `reason` is set when Apple Intelligence was the part that failed,
        /// so the error screen can say which of its failures this was rather
        /// than sending everyone to Settings.
        case failed(code: String, reason: ModelUnavailability? = nil)
    }

    /// The four tabs in the order the bar draws them. That order is what "next"
    /// and "previous" mean, so it is the declaration order and nothing else.
    enum Tab: CaseIterable {
        case home, closet, outfits, settings

        /// The tab one step along the bar — `1` for the next, `-1` for the
        /// previous — or `nil` at either end. A swipe never wraps round, because
        /// the bar has no ring either: the last tab has nothing after it.
        func adjacent(by step: Int) -> Tab? {
            guard let index = Self.allCases.firstIndex(of: self) else { return nil }
            let target = index + step
            guard Self.allCases.indices.contains(target) else { return nil }
            return Self.allCases[target]
        }
    }

    // MARK: - Init

    /// How long a toast stays up in the app: long enough to read a short line,
    /// short enough not to sit over the tab bar.
    static let defaultToastDuration = Duration.seconds(3.2)

    /// The generator is the seam the state machine is reached through.
    ///
    /// It has no default on purpose: a default would be the live language-model
    /// request, so every new call site — a test, a preview — would build one
    /// without saying so. `toastDuration` keeps the production timing while
    /// letting the dismissal task be driven without waiting it out.
    init(
        generator: any OutfitGenerating,
        toastDuration: Duration = AppState.defaultToastDuration
    ) {
        self.generator = generator
        self.toastDuration = toastDuration
    }

    // MARK: Navigation
    var tab: Tab = .home
    var weatherSheetPresented = false

    // MARK: Home
    var homeState: HomeState = .composer
    var query = ""
    var currentOutfit: [ClothingItem] = []
    /// The model's own words about the look: why it suits, or what is missing.
    var aiReason = ""
    /// The model's name for the look, used when it is saved.
    var lookTitle = ""
    var savedOutfitID: PersistentIdentifier?
    /// What the model would wear anyway when it can't complete a look — backs
    /// "Show a partial look" without a second request.
    var partialOutfit: [ClothingItem] = []
    var modelUnavailability: ModelUnavailability?

    /// Everything the wearer has already been shown, as one set.
    ///
    /// Generating again is almost always a skip, and a skip that returns the
    /// same look reads as a broken button. Both looks go in: in `noMatch` the
    /// model's selection sits in `partialOutfit`, so excluding only the look on
    /// screen let a skip hand back the same pieces.
    var exclusionSet: Set<PersistentIdentifier> {
        Set((currentOutfit + partialOutfit).map(\.persistentModelID))
    }

    // MARK: Closet
    enum Layout { case grid, list }

    var layout: Layout = .grid
    var filter: ClothingCategory?
    var isSelecting = false
    var selectedIDs: Set<PersistentIdentifier> = []
    var detailItem: ClothingItem?

    // MARK: Add garment
    var addFlow: AddFlow?
    var candidate: GarmentCandidate?
    var processingStep = 0

    // MARK: Transient UI
    var toast: ToastMessage?
    var confirmation: Confirmation?

    private let generator: any OutfitGenerating
    private let toastDuration: Duration
    private var toastTask: Task<Void, Never>?
    private var generationTask: Task<Void, Never>?
    /// Identifies the run in flight, so a cancelled task that finishes late
    /// cannot report a newer generation as done.
    private var generationRun = 0

    // MARK: - Toast

    func showToast(_ kind: ToastMessage.Kind, _ title: String, _ subtitle: String) {
        toastTask?.cancel()
        withAnimation(.snappy(duration: 0.24)) {
            toast = ToastMessage(kind: kind, title: title, subtitle: subtitle)
        }
        toastTask = Task {
            try? await Task.sleep(for: toastDuration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { toast = nil }
        }
    }

    // MARK: - Confirmation

    /// The system presents the dialog above whatever is on screen, so callers
    /// no longer have to say which layer should host it.
    func confirm(message: String, action: String, perform: @escaping () -> Void) {
        confirmation = Confirmation(
            message: message,
            actionTitle: action,
            perform: perform
        )
    }

    func acceptConfirmation() {
        let pending = confirmation
        confirmation = nil
        pending?.perform()
    }

    // MARK: - Generation

    /// True from the moment a generation task is installed until it has taken
    /// its last exit — the answer applied, the answer dropped because the task
    /// was cancelled, or the cancellation itself.
    ///
    /// It is the state the home tab already draws as `.loading`, exposed for the
    /// seam: everything the task decides *after* the generator returns, the
    /// cancellation guard included, happens once the generator has answered, so
    /// the generator cannot say when the state machine is done with the answer.
    private(set) var isGenerating = false

    /// Asks the stylist for a look. `language` is the one the wearer reads —
    /// `Localization.modelLanguage`, so the answer is in Italian when the model
    /// can write it and in English, said aloud on screen, when it cannot. It is
    /// the caller's value and not a setting read here: the interface language is
    /// resolved once at the root, and two readings of it could disagree.
    ///
    /// `localization` carries the same resolved language *and* the interface's
    /// code, which the generator needs for its own copy (the empty-closet
    /// sentence). Required like `language`: a default here would let a call
    /// site forget it and silently fall back to English.
    func generate(
        items: [ClothingItem],
        weather: WeatherSnapshot,
        settings: UserSettings,
        occasion: String?,
        language: String,
        localization: Localization
    ) {
        generationTask?.cancel()
        generationRun &+= 1
        let run = generationRun
        isGenerating = true
        withAnimation(.snappy) {
            homeState = .loading
            savedOutfitID = nil
        }

        // Snapshot on the main actor: SwiftData models can't cross into the
        // generator's concurrent context.
        let request = OutfitGenerator.Request(
            garments: items.map(GarmentSnapshot.init),
            weather: weather,
            occasion: occasion?.isEmpty == false ? occasion : nil,
            coldSensitivity: settings.coldSensitivity,
            preferredStyle: settings.preferredStyle.rawValue,
            lookScope: settings.lookScope,
            language: language,
            excluding: exclusionSet,
            localization: localization
        )
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.persistentModelID, $0) })
        // A garment deleted while the model was thinking must not come back
        // as part of the answer.
        let live: (PersistentIdentifier) -> ClothingItem? = { id in
            guard let item = byID[id], !item.isDeleted, item.modelContext != nil else { return nil }
            return item
        }

        generationTask = Task {
            // Only the run still current may report the machine idle: a
            // cancelled task can take its exit after the next one has started.
            defer { if run == generationRun { isGenerating = false } }

            let outcome = await generator.generate(request)
            guard !Task.isCancelled else { return }

            withAnimation(.snappy) {
                switch outcome {
                case .look(let look):
                    aiReason = look.message
                    lookTitle = look.title
                    modelUnavailability = nil
                    // Complete or not is the model's call; this only routes it.
                    if look.isComplete {
                        currentOutfit = look.ids.compactMap(live)
                        homeState = .outfit
                    } else {
                        partialOutfit = look.ids.compactMap(live)
                        homeState = .noMatch
                    }
                case .unavailable(let reason):
                    modelUnavailability = reason
                    homeState = .unavailable
                }
            }
        }
    }

    /// Drops garments about to be deleted from everything the home tab holds.
    ///
    /// The look on screen and the partial look keep the models themselves,
    /// and a SwiftData model read after its row is gone traps. Deleting a
    /// garment from the closet while it was part of the current look left the
    /// home tab one redraw away from a crash.
    func forget(_ ids: Set<PersistentIdentifier>) {
        guard !ids.isEmpty else { return }
        let lookLosesAPiece = currentOutfit.contains { ids.contains($0.persistentModelID) }

        currentOutfit.removeAll { ids.contains($0.persistentModelID) }
        partialOutfit.removeAll { ids.contains($0.persistentModelID) }
        if let detailItem, ids.contains(detailItem.persistentModelID) {
            self.detailItem = nil
        }

        // A look that lost a piece is no longer the look that was generated;
        // start again rather than show what is left of it as if it were whole.
        if lookLosesAPiece, homeState == .outfit {
            homeState = .composer
            currentOutfit = []
            aiReason = ""
            lookTitle = ""
            savedOutfitID = nil
        }
    }

    func reset() {
        generationTask?.cancel()
        homeState = .composer
        currentOutfit = []
        partialOutfit = []
        modelUnavailability = nil
        aiReason = ""
        lookTitle = ""
        query = ""
        savedOutfitID = nil
    }
}

// MARK: - Supporting types

struct ToastMessage: Identifiable, Equatable {
    enum Kind { case success, info, warning, error }

    let id = UUID()
    var kind: Kind
    var title: String
    var subtitle: String

    var tint: Color {
        switch kind {
        case .success: Theme.green
        case .info: Theme.blue
        case .warning: Theme.orange
        case .error: Theme.red
        }
    }

    var symbol: String {
        switch kind {
        case .success: "checkmark"
        case .info: "info"
        case .warning: "exclamationmark"
        case .error: "xmark"
        }
    }
}

struct Confirmation: Identifiable {
    let id = UUID()
    var message: String
    var actionTitle: String
    var perform: () -> Void
}
