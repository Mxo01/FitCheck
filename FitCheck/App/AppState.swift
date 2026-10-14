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

    enum Tab { case home, closet, outfits, settings }

    // MARK: Navigation
    var tab: Tab = .home
    var weatherSheetPresented = false

    // MARK: Home
    var homeState: HomeState = .composer
    var query = ""
    var currentOutfit: [ClothingItem] = []
    var aiReason = ""
    var savedOutfitID: PersistentIdentifier?
    var missingCategories: [ClothingCategory] = []
    /// What the model would wear anyway when it can't complete a look — backs
    /// "Show a partial look" without a second request.
    var partialOutfit: [ClothingItem] = []
    var modelUnavailability: ModelUnavailability?
    /// Index of the layering step currently being decided, for the checklist.
    var generationStep = 0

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

    private var toastTask: Task<Void, Never>?
    private var generationTask: Task<Void, Never>?

    // MARK: - Toast

    func showToast(_ kind: ToastMessage.Kind, _ title: String, _ subtitle: String) {
        toastTask?.cancel()
        withAnimation(.snappy(duration: 0.24)) {
            toast = ToastMessage(kind: kind, title: title, subtitle: subtitle)
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3.2))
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

    func generate(
        items: [ClothingItem],
        weather: WeatherSnapshot,
        settings: UserSettings,
        occasion: String?
    ) {
        generationTask?.cancel()
        withAnimation(.snappy) {
            homeState = .loading
            generationStep = 0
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
            // Whatever is on screen right now. Generating again is almost
            // always a skip, and a skip that returns the same look reads as a
            // broken button.
            excluding: Set(currentOutfit.map(\.persistentModelID))
        )
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.persistentModelID, $0) })
        // A garment deleted while the model was thinking must not come back
        // as part of the answer.
        let live: (PersistentIdentifier) -> ClothingItem? = { id in
            guard let item = byID[id], !item.isDeleted, item.modelContext != nil else { return nil }
            return item
        }

        generationTask = Task {
            // Advance the checklist while the model works, so the steps read
            // as progress rather than decoration.
            let ticker = Task {
                for step in 1...3 {
                    try? await Task.sleep(for: .milliseconds(550))
                    guard !Task.isCancelled else { return }
                    withAnimation(.snappy) { self.generationStep = step }
                }
            }

            let outcome = await OutfitGenerator.generate(request)

            ticker.cancel()
            guard !Task.isCancelled else { return }

            withAnimation(.snappy) {
                switch outcome {
                case .outfit(let ids, let reason):
                    currentOutfit = ids.compactMap(live)
                    aiReason = reason
                    modelUnavailability = nil
                    homeState = .outfit
                case .noMatch(let missing, let partial):
                    missingCategories = missing
                    partialOutfit = partial.compactMap(live)
                    modelUnavailability = nil
                    homeState = .noMatch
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
