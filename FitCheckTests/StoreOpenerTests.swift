import Testing
import Foundation
import SwiftData
@testable import FitCheck

/// The store opener answers the one question launch depends on — can the closet
/// be read? — and owns the single way out when it cannot. Both file operations
/// arrive as closures because SwiftData will not fail on demand, so the failure
/// is injected and the calls are counted instead of a broken store provoked.
///
/// Everything here is about which of the two states the opener is left in and
/// how many times it touched the disk getting there: deleting is the
/// destructive act, and deleting twice because a retry failed is a different
/// promise from deleting once because a person asked.
@MainActor
@Suite("Store opener")
struct StoreOpenerTests {

    /// Counts so far, named once each: a bare `1` in an assertion does not say
    /// whether it means "one attempt" or "one success".
    private enum Expected {
        /// The open that runs from `init`, before anyone presses anything.
        static let launchAttempt = 1
        /// Launch, then the retry a single start over runs.
        static let opensAfterOneStartOver = 2
        /// Launch, then one retry per start over.
        static let opensAfterTwoStartOvers = 3
        static let noErase = 0
        static let oneErase = 1
        static let oneErasePerStartOver = 2
    }

    /// What a refusal from either file operation throws. The opener swallows it
    /// into state, so the payload carries nothing worth asserting on.
    private struct StoreError: Error {}

    /// Records what an injected operation actually ran, so "never", "exactly
    /// once" and "once per call" all read from the same number.
    private final class OperationCount {
        private(set) var value = 0

        func record() { value += 1 }
    }

    /// A real container, because the STATE carries one and identity is the
    /// promise: the container the app renders from must be the one that open
    /// handed back, not a second store that happens to answer the same.
    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    /// `State` carries a container and so cannot be compared with `==`; these
    /// read the two cases the launch forks on.
    private func isReady(_ opener: StoreOpener) -> Bool {
        if case .ready = opener.state { return true }
        return false
    }

    private func needsRecovery(_ opener: StoreOpener) -> Bool {
        if case .needsRecovery = opener.state { return true }
        return false
    }

    private func readyContainer(of opener: StoreOpener) -> ModelContainer? {
        if case .ready(let container) = opener.state { return container }
        return nil
    }

    // MARK: - The first open

    @Test("A store that opens leaves the opener ready and deletes nothing")
    func openingSucceeds() throws {
        let container = try makeContainer()
        let deletes = OperationCount()

        let testSubject = StoreOpener(
            open: { container },
            delete: { deletes.record() }
        )

        #expect(isReady(testSubject))
        let handed = try #require(readyContainer(of: testSubject))
        #expect(ObjectIdentifier(handed) == ObjectIdentifier(container))
        #expect(deletes.value == Expected.noErase)
    }

    @Test("A store that cannot be read asks for recovery and deletes nothing")
    func openingFails() {
        let deletes = OperationCount()

        let testSubject = StoreOpener(
            open: { throw StoreError() },
            delete: { deletes.record() }
        )

        #expect(needsRecovery(testSubject))
        #expect(readyContainer(of: testSubject) == nil)
        // The only copy of the closet is at stake: recovery waits for a person.
        #expect(deletes.value == Expected.noErase)
    }

    // MARK: - Starting over

    @Test("Starting over erases the files once and hands back the store that then opens")
    func startOverRecovers() throws {
        let replacement = try makeContainer()
        let opens = OperationCount()
        let deletes = OperationCount()

        let testSubject = StoreOpener(
            open: {
                opens.record()
                // The launch met a store from another schema; erasing it is
                // what lets the second open succeed.
                if opens.value == Expected.launchAttempt { throw StoreError() }
                return replacement
            },
            delete: { deletes.record() }
        )
        #expect(needsRecovery(testSubject))

        testSubject.startOver()

        #expect(isReady(testSubject))
        let handed = try #require(readyContainer(of: testSubject))
        #expect(ObjectIdentifier(handed) == ObjectIdentifier(replacement))
        #expect(opens.value == Expected.opensAfterOneStartOver)
        #expect(deletes.value == Expected.oneErase)
    }

    @Test("A deleter that throws leaves the opener in recovery and does not open again")
    func deletingFails() {
        let opens = OperationCount()
        let deletes = OperationCount()

        let testSubject = StoreOpener(
            open: {
                opens.record()
                throw StoreError()
            },
            delete: {
                deletes.record()
                throw StoreError()
            }
        )
        #expect(needsRecovery(testSubject))

        testSubject.startOver()

        // The old files are still on disk, so a reopen would fail the same way.
        #expect(needsRecovery(testSubject))
        #expect(opens.value == Expected.launchAttempt)
        #expect(deletes.value == Expected.oneErase)
    }

    @Test("A second open that also fails lands back in recovery having deleted once")
    func secondOpenFails() {
        let opens = OperationCount()
        let deletes = OperationCount()

        let testSubject = StoreOpener(
            open: {
                opens.record()
                throw StoreError()
            },
            delete: { deletes.record() }
        )
        #expect(needsRecovery(testSubject))

        testSubject.startOver()

        // The files were erased; what is still broken is the store itself, and
        // a second attempt is not offered.
        #expect(needsRecovery(testSubject))
        #expect(opens.value == Expected.opensAfterOneStartOver)
        #expect(deletes.value == Expected.oneErase)
    }

    @Test("Each start over erases the files once, even while the store keeps failing")
    func repeatedStartOverErasesOncePerCall() {
        let opens = OperationCount()
        let deletes = OperationCount()

        let testSubject = StoreOpener(
            open: {
                opens.record()
                throw StoreError()
            },
            delete: { deletes.record() }
        )
        #expect(needsRecovery(testSubject))

        testSubject.startOver()
        testSubject.startOver()

        #expect(needsRecovery(testSubject))
        #expect(opens.value == Expected.opensAfterTwoStartOvers)
        #expect(deletes.value == Expected.oneErasePerStartOver)
    }
}
