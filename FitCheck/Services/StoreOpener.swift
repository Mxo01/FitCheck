import Foundation
import SwiftData

/// Decides whether the closet store can be opened, and owns the one way out
/// when it cannot.
///
/// A store written by another schema throws from `addPersistentStore`, and the
/// launch used to `try!` that call, so the app aborted before drawing anything
/// and left no route back except deleting it. Keeping the failure as state is
/// what lets the scene explain itself instead.
///
/// The two file operations arrive as closures because SwiftData will not fail
/// on demand: the unit target injects a loader that always throws and a deleter
/// that counts, and the decision is exercised without a broken store.
@MainActor
@Observable
final class StoreOpener {

    enum State {
        /// The store opened; this container is the app's only one.
        case ready(ModelContainer)
        /// The store could not be read, and nothing automatic should happen to
        /// the only copy of the user's closet.
        case needsRecovery
    }

    private(set) var state: State

    @ObservationIgnored private let open: () throws -> ModelContainer
    @ObservationIgnored private let delete: () throws -> Void

    /// Attempts the open once, immediately, and takes its result as the initial
    /// state: the scene has nothing to show until it knows.
    init(open: @escaping () throws -> ModelContainer, delete: @escaping () throws -> Void) {
        self.open = open
        self.delete = delete
        // Assigned before loading so the state is defined even if the open
        // throws; `load` overwrites it on success.
        state = .needsRecovery
        load()
    }

    /// The single way forward from an unreadable store: erase its files, then
    /// try once more.
    ///
    /// Deliberately neither automatic nor retried: the files this deletes are
    /// the only copy of the closet, so the decision belongs to a person, and a
    /// second failure means the store is still broken rather than that another
    /// attempt will help.
    func startOver() {
        do {
            try delete()
        } catch {
            // The old files are still on disk; reopening would fail the same way.
            state = .needsRecovery
            return
        }
        load()
    }

    private func load() {
        do {
            state = .ready(try open())
        } catch {
            state = .needsRecovery
        }
    }
}
