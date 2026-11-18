import Foundation

// MARK: - What the run was

/// Why the model could not answer, in the file's own spelling.
///
/// The cases mirror `ModelUnavailability` on purpose: the runner maps one to the
/// other, and a reason added there has to be added here — the compiler asks,
/// because the mapping is a `switch`.
enum BenchmarkModelAvailability: String, CaseIterable, Sendable {
    case available
    case deviceNotEligible = "device_not_eligible"
    case notEnabled = "not_enabled"
    case modelNotReady = "model_not_ready"
    case failed
}

/// What the classifier was given to look at.
///
/// Today there is one way to fill a row — a single image, the cut-out — but the
/// field is written into every file so a run that starts handing the cut-out and
/// the original side by side is told apart from the one before it instead of
/// quietly scoring differently under the same heading.
enum BenchmarkInputMode: String, CaseIterable, Sendable {
    case singleImage = "single_image"
    case cutoutAndOriginal = "cutout_and_original"
}

/// The provenance block every benchmark CSV opens with.
///
/// A baseline is only worth comparing with the one before it if it says what
/// produced it: the commit, the device, the OS, whether the model could answer
/// at all, and which question was asked. None of that is derivable from the
/// rows below, and the run happens on whichever iPhone someone had in hand, so
/// the report carries it rather than leaving it to a commit message nobody kept.
///
/// Pure on purpose: it holds what was read, not how it was read. The reading —
/// `Bundle.main`, `UIDevice`, the model's own answer — is the Debug-only
/// runner's, and every value it hands over lands here as text, so the block can
/// be built and compared from the unit target.
struct BenchmarkMetadata: Equatable, Sendable {
    /// The build's own name for itself, from `git describe --always --dirty`.
    var commit: String
    /// When that build was made, in UTC ISO 8601 — not when the run happened.
    var buildTimestamp: String
    var iosVersion: String
    var deviceModel: String
    var modelAvailability: BenchmarkModelAvailability
    /// The language the model was asked to answer in, not the app's interface
    /// language: the two only differ when the model does not speak the latter.
    var answerLanguage: String
    var inputMode: BenchmarkInputMode

    // MARK: The block

    /// What a field reads when its source had nothing to say.
    ///
    /// `unknown` rather than empty: a blank cell reads as a quoting bug or a
    /// column that never applied, and the one thing a baseline must not do is
    /// leave a reader guessing whether it was measured.
    static let unknown = "unknown"

    /// A value as the file writes it: the source's own text, trimmed, or
    /// `unknown` when there was none to write.
    static func value(_ raw: String?) -> String {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? unknown : trimmed
    }

    /// The block's rows, in the order the file writes them: the build first —
    /// which binary produced this run — then the device, then the question that
    /// was put to the model.
    ///
    /// The keys are the file's own column names and stay snake_case in every
    /// language: two runs are compared by key, and a translated one would only
    /// make that harder.
    var rows: [(key: String, value: String)] {
        [
            ("commit", commit),
            ("build_timestamp", buildTimestamp),
            ("ios_version", iosVersion),
            ("device_model", deviceModel),
            ("model_availability", modelAvailability.rawValue),
            ("answer_language", answerLanguage),
            ("input_mode", inputMode.rawValue),
        ]
    }
}
