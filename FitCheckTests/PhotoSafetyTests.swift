import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import FitCheck

// MARK: - Fixtures

/// A one-pixel image is all the seam ever needs: the verdict comes from the
/// fake, so the pixels are only there to prove the checker was handed the
/// capture the flow holds and nothing else.
private enum PhotoFixture {
    static let side = 1
    static let bitsPerComponent = 8
    static let componentsPerPixel = 4
    static let ink = CGColor(red: 0, green: 0, blue: 0, alpha: 1)

    /// The bytes a capture carries between the shutter and review. Their
    /// content is not asserted; what matters is that a refusal clears them
    /// instead of writing them anywhere.
    static let captureBytes = Data("capture".utf8)

    static func image() throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil,
                width: side,
                height: side,
                bitsPerComponent: bitsPerComponent,
                bytesPerRow: side * componentsPerPixel,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(ink)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        return try #require(context.makeImage())
    }
}

// MARK: - Fakes

/// A check with one answer. It knows nothing about images, devices or store,
/// which is the point of the seam: the whole rule is reachable without any of
/// them.
private struct ScriptedCheck: PhotoSafetyChecking {
    let answer: PhotoVerdict

    func verdict(for image: CGImage) async -> PhotoVerdict { answer }
}

/// Where a fake records the pixels it was asked about, so "the check saw this
/// photo" and "the check was asked once" are read from the same place. A lock
/// because the checker is `Sendable` and may be called from any isolation.
private final class CheckLog: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [CGImage] = []

    var count: Int { lock.withLock { seen.count } }
    var first: CGImage? { lock.withLock { seen.first } }

    func record(_ image: CGImage) { lock.withLock { seen.append(image) } }
}

private struct LoggingCheck: PhotoSafetyChecking {
    let answer: PhotoVerdict
    let log: CheckLog

    func verdict(for image: CGImage) async -> PhotoVerdict {
        log.record(image)
        return answer
    }
}

/// The photo policy, in two halves: the pure decision, then that decision
/// applied to a real store.
@Suite("Photo safety")
struct PhotoSafetyTests {

    // MARK: - The decision

    /// `PhotoIntake` is the entire rule, and its only input is a verdict: every
    /// branch below is asserted without a device, a setting or an image. The
    /// two adapters that produce verdicts are framework-bound and allowlisted;
    /// this is the part that must not drift.
    @Suite("Photo intake")
    struct Intake {

        /// The one spelling of the shared code, said once so the assertion
        /// reads as the promise rather than as a bare string.
        private enum Expected {
            static let refusedCode = "photo_refused"
        }

        private let testSubject = PhotoIntake.self

        @Test(
            "An allowed or unassessable check admits the photo",
            arguments: [PhotoVerdict.allowed, .unassessable]
        )
        func admittingVerdicts(verdict: PhotoVerdict) {
            #expect(PhotoIntake(verdict) == .admit)
        }

        /// The refusal reason travels through untouched: the screen words the
        /// refusal from it, and iOS 17–26 only ever supplies `.sensitiveContent`.
        @Test(
            "A refusal carries its reason through unchanged",
            arguments: [
                PhotoRefusalReason.sexuallyExplicit,
                .goreOrViolence,
                .sensitiveContent,
            ]
        )
        func refusingVerdicts(reason: PhotoRefusalReason) {
            #expect(PhotoIntake(.refused(reason)) == .refuse(reason))
        }

        /// One code, shared by the flow that raises the failure and the screen
        /// that words it, so the two cannot drift apart.
        @Test("The refusal code matches the one the flow raises")
        func refusedCode() {
            #expect(testSubject.refusedCode == Expected.refusedCode)
        }
    }

    // MARK: - The decision applied to a store

    /// The flow's own guard sits in a view body the unit target cannot run, so
    /// this suite mirrors the one step it takes — insert on `.admit`, nothing
    /// on `.refuse` — against a real in-memory container. "Nothing was saved"
    /// is then a row count and an unchanged context rather than a promise.
    @MainActor
    @Suite("Photo intake at the store")
    struct Store {

        private enum Expected {
            static let empty = 0
            static let oneItem = 1
            static let oneCheck = 1
        }

        /// What the capture flow holds from the shutter to review: the pixels
        /// the check reads, the retained photo and the cut-out. A reference
        /// type because the check crosses an `await` before either is cleared.
        private final class Capture {
            let pixels: CGImage
            var retainedPhoto: CGImage?
            var cutout: Data?

            init(pixels: CGImage, retainedPhoto: CGImage?, cutout: Data?) {
                self.pixels = pixels
                self.retainedPhoto = retainedPhoto
                self.cutout = cutout
            }
        }

        private func makeContext() throws -> ModelContext {
            let container = try ModelContainer(
                for: ClothingItem.self, Outfit.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
            return ModelContext(container)
        }

        private func itemCount(in context: ModelContext) throws -> Int {
            try context.fetchCount(FetchDescriptor<ClothingItem>())
        }

        private func makeCapture() throws -> Capture {
            Capture(
                pixels: try PhotoFixture.image(),
                retainedPhoto: try PhotoFixture.image(),
                cutout: PhotoFixture.captureBytes
            )
        }

        /// The flow's save gate, in one place: a refused verdict clears the
        /// capture and touches nothing, an admitted one inserts the row the
        /// review screen would have saved.
        @discardableResult
        private func apply(
            _ checker: some PhotoSafetyChecking,
            to capture: Capture,
            in context: ModelContext
        ) async -> PhotoIntake {
            let intake = PhotoIntake(await checker.verdict(for: capture.pixels))
            switch intake {
            case .admit:
                context.insert(
                    ClothingItem(name: "Captured garment", category: .tops, warmth: .light)
                )
                try? context.save()
            case .refuse:
                capture.retainedPhoto = nil
                capture.cutout = nil
            }
            return intake
        }

        /// The promise docs/photo-policy.md §3 makes, for every reason the
        /// policy has words for: no garment, no retained photo, no cut-out,
        /// and no bytes handed to the store.
        @Test(
            "A refused photo leaves no ClothingItem and no retained bytes",
            arguments: [
                PhotoRefusalReason.sexuallyExplicit,
                .goreOrViolence,
                .sensitiveContent,
            ]
        )
        func refusalSavesNothing(reason: PhotoRefusalReason) async throws {
            let context = try makeContext()
            let capture = try makeCapture()
            let log = CheckLog()

            let decision = await apply(
                LoggingCheck(answer: .refused(reason), log: log),
                to: capture,
                in: context
            )

            #expect(decision == .refuse(reason))
            // An empty store stays empty: no row was inserted and none is pending.
            #expect(try itemCount(in: context) == Expected.empty)
            #expect(context.hasChanges == false)
            // The check was handed this capture's own pixels, exactly once, and
            // wrote them nowhere.
            #expect(log.count == Expected.oneCheck)
            #expect(log.first === capture.pixels)
            // The flow clears what it was holding, so review cannot be reached
            // with a photo the policy just refused.
            #expect(capture.retainedPhoto == nil)
            #expect(capture.cutout == nil)
        }

        /// The same gate with an approval, so the refusal above is not passing
        /// because nothing is ever saved.
        @Test("An admitted photo becomes exactly one ClothingItem")
        func admissionSavesOneItem() async throws {
            let context = try makeContext()
            let capture = try makeCapture()

            let decision = await apply(ScriptedCheck(answer: .allowed), to: capture, in: context)

            #expect(decision == .admit)
            #expect(try itemCount(in: context) == Expected.oneItem)
        }

        /// The documented fail-open: a check that could not answer is not a
        /// refusal, and the flow carries on as if it had approved. This is what
        /// lets a wearer who never enabled Sensitive Content Warning still add
        /// a garment.
        @Test("A check that cannot answer admits the photo")
        func unassessableAdmits() async throws {
            let context = try makeContext()
            let capture = try makeCapture()

            let decision = await apply(ScriptedCheck(answer: .unassessable), to: capture, in: context)

            #expect(decision == .admit)
            #expect(try itemCount(in: context) == Expected.oneItem)
        }
    }
}
