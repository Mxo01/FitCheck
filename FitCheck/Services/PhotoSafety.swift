import CoreGraphics
import Foundation
import SensitiveContentAnalysis
import Vision

/// Why a photo was refused.
///
/// The two named kinds are the policy's own vocabulary; `.sensitiveContent` is
/// what an older system can report, because before iOS 27 an analysis says only
/// that a photo is sensitive, never which kind of content made it so.
enum PhotoRefusalReason: Sendable, Equatable {
    case sexuallyExplicit
    case goreOrViolence
    case sensitiveContent
}

/// What the check made of one photo.
///
/// `.unassessable` is not an approval: it is the check saying it could not
/// answer — no analysis policy on the device, a framework that threw, a
/// taxonomy with nothing relevant in it. The intake decides what that means;
/// see `PhotoIntake`.
enum PhotoVerdict: Sendable, Equatable {
    case allowed
    case refused(PhotoRefusalReason)
    case unassessable
}

/// The one thing the capture flow asks about a photo before spending any work
/// on it: is this photo one the app refuses to turn into a garment?
///
/// It takes a `CGImage` rather than a `UIImage` because the analyser takes
/// one, and because `CGImage` is `Sendable` while `UIImage` is not — the check
/// crosses an async boundary and the pixels have to survive it.
protocol PhotoSafetyChecking: Sendable {
    func verdict(for image: CGImage) async -> PhotoVerdict
}

/// The rule that turns a verdict into what the capture flow does next.
///
/// It is a value, and its only input is the verdict, so every branch can be
/// asserted without a device, a setting or an image: a fake checker supplies
/// the verdict and the decision falls out of it.
enum PhotoIntake: Sendable, Equatable {
    case admit
    case refuse(PhotoRefusalReason)

    /// The code the refusal lands on in `AppState.AddFlow.failed`, shared by
    /// the flow that raises it and the screen that words it so the two cannot
    /// drift apart.
    static let refusedCode = "photo_refused"

    /// The policy, in one place.
    ///
    /// A refusal is a refusal. A check that could not answer admits the photo:
    /// the alternative is refusing photos whenever the system's own setting is
    /// off — that is, for every wearer who never turned Sensitive Content
    /// Warning on — and a capture screen that refuses legitimate garments is
    /// what makes people stop trusting the feature. `docs/photo-policy.md`
    /// states this fail-open plainly and says what it costs.
    init(_ verdict: PhotoVerdict) {
        switch verdict {
        case .allowed, .unassessable:
            self = .admit
        case .refused(let reason):
            self = .refuse(reason)
        }
    }
}

/// The production check: Apple's Sensitive Content Analysis first, Vision's
/// own classifier when the system will not answer.
///
/// Everything happens on the device. The analyser is the system's own on-device
/// model, and neither it nor Vision sends the photo anywhere.
///
/// The system analyser can only answer when the wearer has Sensitive Content
/// Warning or Communication Safety on *and* the app carries the
/// `com.apple.developer.sensitivecontentanalysis.client` entitlement. Without
/// either, `analysisPolicy` is `.disabled` and the framework returns nothing at
/// all — which is why the Vision pass exists, and why the policy document is
/// explicit that the Vision pass is not a real safety net.
struct SystemPhotoSafety: PhotoSafetyChecking {

    func verdict(for image: CGImage) async -> PhotoVerdict {
        let analyzer = SCSensitivityAnalyzer()

        // `.disabled` covers all three reasons the system can give: no
        // entitlement in the signature, no sensitive-content setting on, or
        // the wearer turned the warning off for this app. None of them is an
        // answer about the photo, so ask the fallback instead.
        guard analyzer.analysisPolicy != .disabled else {
            return await VisionPhotoSafety().verdict(for: image)
        }

        do {
            let analysis = try await analyzer.analyzeImage(image)

            // iOS 27 names the kind of content; the policy refuses both kinds,
            // and the reason is kept so the copy can say which. Guarded on the
            // compiler as well as the OS: `detectedTypes` and its `ContentType`
            // exist only in the SDK that ships with Swift 6.4, and CI still
            // builds this target with an older Xcode. There the by-name answer
            // is not compiled at all, and the untyped one below is the only
            // answer the compiler has.
            #if compiler(>=6.4)
            if #available(iOS 27, *) {
                if analysis.detectedTypes.contains(.sexuallyExplicit) {
                    return .refused(.sexuallyExplicit)
                }
                if analysis.detectedTypes.contains(.goreOrViolence) {
                    return .refused(.goreOrViolence)
                }
                return .allowed
            }
            #endif

            return analysis.isSensitive ? .refused(.sensitiveContent) : .allowed
        } catch {
            // A framework that failed is not a framework that approved, but it
            // is also not evidence about the photo: the intake decides, and
            // today it admits so a broken system check does not block capture.
            return .unassessable
        }
    }
}

/// The fallback check: Vision's image classifier, read for explicit or gore
/// labels. On device, no model download, no network.
///
/// This is weaker than it looks. Vision's taxonomy does not ship identifiers
/// for nudity or gore on every OS build — in the Simulator it carries `knife`
/// and nothing else in this family — so on that device the check answers
/// `.allowed` for every photo. It is a second opinion where one exists, not the
/// gate; the system analyser is the gate. `docs/photo-policy.md` records the
/// finding rather than presenting this as protection it does not provide.
struct VisionPhotoSafety: PhotoSafetyChecking {

    /// Classification answers with hundreds of low-confidence labels for any
    /// photo; below this a label says nothing about what is in the frame.
    static let minimumConfidence: Float = 0.3

    /// Identifier stems, matched case-insensitively as substrings rather than
    /// whole identifiers: the taxonomy's spelling is not contractual and a
    /// label like `graphic_violence` or `explicit_content` still has to land.
    static let explicitStems = ["nud", "explicit", "porn", "sexual"]
    static let goreStems = ["gore", "blood", "corpse", "graphic_violence", "mutilat"]

    func verdict(for image: CGImage) async -> PhotoVerdict {
        let request = VNClassifyImageRequest()
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            return .unassessable
        }
        guard let observations = request.results else { return .unassessable }

        let confident = observations.lazy.filter { $0.confidence >= Self.minimumConfidence }
        if confident.contains(where: { Self.matches($0.identifier, Self.goreStems) }) {
            return .refused(.goreOrViolence)
        }
        if confident.contains(where: { Self.matches($0.identifier, Self.explicitStems) }) {
            return .refused(.sexuallyExplicit)
        }
        return .allowed
    }

    private static func matches(_ identifier: String, _ stems: [String]) -> Bool {
        let label = identifier.lowercased()
        return stems.contains { label.contains($0) }
    }
}
