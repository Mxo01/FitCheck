#if DEBUG
import Foundation
import Observation
import SwiftUI
import UIKit

/// A device-only accuracy check for `GarmentClassifier` over the 39 mock
/// garments.
///
/// Not a screen for the wearer: it is the baseline the classifier's own work is
/// measured against — how often the model agrees with `Mocks/closet.json` about
/// a garment's name, category, warmth, season, body area, role and colours. The
/// comparison and the CSV are `ClassifierBenchmark`'s, which is pure and tested;
/// this file is the half that cannot be — a live model, 39 bundled PNGs and a
/// folder in the sandbox — so it is compiled into Debug builds alone and
/// reachable only from a launched app on a device that carries Apple
/// Intelligence.
///
/// Headless run, once the app root calls `ClassifierBenchmarkRunner
/// .captureAtLaunch()` at launch:
///
///     xcrun devicectl device process launch --device <UDID> \
///         com.mxo01.FitCheck -classifierBenchmark
///     xcrun devicectl device copy from --device <UDID> \
///         --domain-type appDataContainer --domain-identifier com.mxo01.FitCheck \
///         --source Documents/classifier-benchmark-<stamp>.csv --destination .
///
/// Without the flag the same run is started by hand from Settings ›
/// Diagnostics, and handed out through the share sheet instead.
struct ClassifierBenchmarkView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l

    @State private var runner = ClassifierBenchmarkRunner()
    @State private var shared: BenchmarkFile?

    /// 15pt at the default setting, the size a value is read back at beside a
    /// title, matching Settings' own rows.
    @ScaledMetric(relativeTo: .subheadline) private var valueSize: CGFloat = 15
    /// 13pt, the explanatory copy at the foot of a section.
    @ScaledMetric(relativeTo: .footnote) private var footnoteSize: CGFloat = 13

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    summary
                    accuracy
                    share
                }
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .navigationTitle(l("Classifier Benchmark", table: "Diagnostics"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l("Done", table: "Diagnostics")) { dismiss() }
                }
            }
        }
        .sheet(item: $shared) { file in
            ShareSheet(items: [file.url])
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: Run

    private var summary: some View {
        VStack(spacing: 0) {
            SectionCaption(text: l("Run", table: "Diagnostics"), symbol: "speedometer")
            InsetCard {
                Button(action: run) {
                    InsetRow(title: l("Run Benchmark", table: "Diagnostics")) {
                        HStack(spacing: 6) {
                            Text(progressLabel)
                                .font(.system(size: valueSize))
                                .foregroundStyle(theme.foregroundSecondary)
                            Image(systemName: "play.circle")
                                .font(.system(size: valueSize))
                                .foregroundStyle(theme.foregroundTertiary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(runner.isRunning)

                InsetRow(
                    title: l("Garments", table: "Diagnostics"),
                    showsDivider: false
                ) {
                    Text(String(report?.rows.count ?? 0))
                        .font(.system(size: valueSize))
                        .foregroundStyle(theme.foregroundSecondary)
                }
            }
            .padding(.horizontal, 20)

            if let failure = runner.failure {
                SectionFootnote(text: failure)
            } else {
                SectionFootnote(
                    text: l(
                        "Reads every PNG in Mocks/ and asks Apple Intelligence to describe it. The answer key is English, so the run asks the model in English whichever language the app is set to.",
                        table: "Diagnostics"
                    )
                )
            }
        }
    }

    private var progressLabel: String {
        switch runner.phase {
        case .idle:
            l("Not run yet", table: "Diagnostics")
        case .running(let done, let total):
            total == 0
                ? l("Preparing…", table: "Diagnostics")
                : l("Classifying \(done) of \(total)…", table: "Diagnostics")
        case .finished(_, let inDocuments):
            inDocuments
                ? l("Saved to Documents", table: "Diagnostics")
                : l("Finished", table: "Diagnostics")
        case .failed:
            l("Failed", table: "Diagnostics")
        }
    }

    // MARK: Accuracy

    @ViewBuilder
    private var accuracy: some View {
        if let report {
            VStack(spacing: 0) {
                SectionCaption(text: l("Accuracy", table: "Diagnostics"), symbol: "chart.bar")
                InsetCard {
                    ForEach(Array(report.scores.enumerated()), id: \.offset) { index, score in
                        InsetRow(
                            title: label(score.measure),
                            showsDivider: index < report.scores.count - 1
                        ) {
                            HStack(spacing: 8) {
                                Text(percentage(score.accuracy))
                                    .font(.system(size: valueSize, weight: .semibold))
                                    .foregroundStyle(theme.foreground)
                                Text(l("\(score.correct) of \(score.total)", table: "Diagnostics"))
                                    .font(.system(size: valueSize))
                                    .foregroundStyle(theme.foregroundSecondary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)

                SectionFootnote(
                    text: l(
                        "Not classified: \(report.unavailable). A garment nobody answered for is left out of the percentages rather than counted as a miss, and the CSV says which and why.",
                        table: "Diagnostics"
                    )
                )
            }
        }
    }

    // MARK: Share

    @ViewBuilder
    private var share: some View {
        if runner.file != nil {
            VStack(spacing: 0) {
                SectionCaption(text: l("CSV", table: "Diagnostics"), symbol: "tablecells")
                InsetCard {
                    Button {
                        shared = runner.file.map(BenchmarkFile.init(url:))
                    } label: {
                        InsetRow(
                            title: l("Share CSV", table: "Diagnostics"),
                            showsDivider: false
                        ) {
                            HStack(spacing: 6) {
                                Text(runner.file?.lastPathComponent ?? "")
                                    .font(.system(size: footnoteSize))
                                    .foregroundStyle(theme.foregroundSecondary)
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: footnoteSize))
                                    .foregroundStyle(theme.foregroundTertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: Actions

    private func run() {
        Task { await runner.run() }
    }

    // MARK: Labels

    private var report: BenchmarkReport? { runner.report }

    private func label(_ measure: BenchmarkMeasure) -> String {
        switch measure {
        case .category: l("Category", table: "Diagnostics")
        case .warmth: l("Warmth", table: "Diagnostics")
        case .season: l("Season", table: "Diagnostics")
        case .bodyArea: l("Body Area", table: "Diagnostics")
        case .role: l("Role", table: "Diagnostics")
        case .coloursFamilyCoverage: l("Colours · families covered", table: "Diagnostics")
        case .coloursFamilyRecall: l("Colours · families matched", table: "Diagnostics")
        case .nameTokens: l("Name · words matched", table: "Diagnostics")
        case .nameRubric: l("Name · follows the rubric", table: "Diagnostics")
        }
    }

    private func percentage(_ accuracy: Double) -> String {
        accuracy.formatted(.percent.precision(.fractionLength(1)))
    }
}

/// A finished CSV, identifiable so it can drive `sheet(item:)`.
private struct BenchmarkFile: Identifiable {
    let url: URL
    var id: URL { url }
}

// MARK: - The runner

/// Runs the benchmark and keeps what it produced.
///
/// `@MainActor` because the screen reads it; the work itself — reading the
/// catalogue, decoding 39 PNGs and awaiting the classifier — runs in a
/// nonisolated static function, so only the progress tick hops back.
@MainActor
@Observable
final class ClassifierBenchmarkRunner {

    /// The launch argument that turns a device launch into a headless run.
    static let launchArgument = "-classifierBenchmark"

    enum Phase: Equatable {
        case idle
        case running(done: Int, total: Int)
        case finished(file: URL, inDocuments: Bool)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var report: BenchmarkReport?
    /// The CSV of the last run, ready to share.
    private(set) var file: URL?

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    /// The reason the last run produced nothing, in the model's or the
    /// harness's own words.
    var failure: String? {
        if case .failed(let reason) = phase { return reason }
        return nil
    }

    /// Classifies every catalogue garment and writes the CSV.
    ///
    /// `directory` decides where it lands: the temporary folder for a run
    /// started by hand and handed straight to the share sheet, or the app's
    /// Documents folder for a headless launch the Mac copies out afterwards.
    func run(into directory: URL? = nil) async {
        guard !isRunning else { return }
        phase = .running(done: 0, total: 0)

        do {
            let entries = try await Self.entries { [weak self] done, total in
                self?.phase = .running(done: done, total: total)
            }
            let report = ClassifierBenchmark.report(for: entries)
            let file = try Self.write(
                ClassifierBenchmark.csv(report, metadata: Self.metadata()),
                into: directory ?? FileManager.default.temporaryDirectory,
                at: .now
            )
            self.report = report
            self.file = file
            phase = .finished(file: file, inDocuments: directory != nil)
        } catch is CancellationError {
            phase = .idle
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// The headless entry point: `-classifierBenchmark` at launch runs the
    /// benchmark once and leaves the CSV in Documents. Returns `nil` — and does
    /// nothing — when the flag is not there.
    ///
    /// Called from the app root, the one place a launch argument is read in
    /// this app.
    static func captureAtLaunch() async -> URL? {
        guard ProcessInfo.processInfo.arguments.contains(launchArgument) else { return nil }

        let runner = ClassifierBenchmarkRunner()
        await runner.run(into: documentsFolder())
        return runner.file
    }

    // MARK: Work

    /// Classifies every catalogue garment, off the main actor.
    ///
    /// A garment that cannot be loaded or answered still produces an entry: its
    /// `note` carries the reason and its prediction is absent, so the report
    /// says how many went unanswered instead of quietly scoring them wrong.
    private nonisolated static func entries(
        progress: @MainActor @Sendable (Int, Int) -> Void
    ) async throws -> [BenchmarkEntry] {
        let catalogue = try BenchmarkCatalogue.load()

        var entries: [BenchmarkEntry] = []
        entries.reserveCapacity(catalogue.garments.count)

        for (index, garment) in catalogue.garments.enumerated() {
            await progress(index, catalogue.garments.count)
            entries.append(try await entry(for: garment))
        }
        await progress(catalogue.garments.count, catalogue.garments.count)

        return entries
    }

    private nonisolated static func entry(
        for garment: BenchmarkCatalogue.Garment
    ) async throws -> BenchmarkEntry {
        let truth = BenchmarkTruth(
            category: garment.category.rawValue,
            warmth: garment.warmth.rawValue,
            season: garment.season?.rawValue,
            bodyArea: garment.bodyArea?.rawValue,
            role: garment.role?.rawValue,
            colours: garment.colours
        )

        guard let data = imageData(named: garment.asset) else {
            return BenchmarkEntry(
                asset: garment.asset,
                name: garment.name,
                truth: truth,
                prediction: nil,
                note: "Mocks/Garments/\(garment.asset).png is missing from the bundle."
            )
        }
        guard let image = UIImage(data: data) else {
            return BenchmarkEntry(
                asset: garment.asset,
                name: garment.name,
                truth: truth,
                prediction: nil,
                note: "Mocks/Garments/\(garment.asset).png could not be decoded."
            )
        }

        // One PNG stands in for both photographs: the catalogue ships cut-outs,
        // which is exactly what a capture hands the classifier.
        do {
            let candidate = try await GarmentClassifier.classify(
                cutout: image,
                original: image,
                language: answerLanguage
            )
            return BenchmarkEntry(
                asset: garment.asset,
                name: garment.name,
                truth: truth,
                prediction: BenchmarkPrediction(
                    name: candidate.name,
                    category: candidate.category.rawValue,
                    warmth: candidate.warmth.rawValue,
                    season: candidate.season?.rawValue,
                    bodyArea: candidate.bodyArea?.rawValue,
                    role: candidate.role?.rawValue,
                    colours: candidate.colours
                )
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // An unavailable model, or an answer the classifier could not read.
            // Both are recorded as "no answer" with the reason the app itself
            // would have shown, rather than as a garment it got wrong.
            return BenchmarkEntry(
                asset: garment.asset,
                name: garment.name,
                truth: truth,
                prediction: nil,
                note: error.localizedDescription
            )
        }
    }

    private nonisolated static func imageData(named asset: String) -> Data? {
        guard let url = Bundle.main.url(
            forResource: asset,
            withExtension: "png",
            subdirectory: "Mocks/Garments"
        ) else { return nil }
        return try? Data(contentsOf: url)
    }

    // MARK: Attribution

    /// The two keys `project.yml`'s attribution phase stamps into the built
    /// app, so the file can say which build produced the run. Spelled here as
    /// the single place the runner reads them; `project.yml` is the one place
    /// they are written.
    private enum Attribution {
        static let commit = "FitCheckBuildCommit"
        static let timestamp = "FitCheckBuildTimestamp"
    }

    /// The provenance block for this run, read where only a launched app can:
    /// the built Info.plist, the running OS and the model's own answer.
    ///
    /// Every value goes through `BenchmarkMetadata.value`, so a build that was
    /// not stamped and a device that answered nothing read `unknown` — a run is
    /// still worth having, but it must not look like it was measured on a build
    /// whose name happened to be empty.
    ///
    /// Input mode is fixed at a single image because that is what this runner
    /// gives the classifier: one cut-out standing in for both photographs.
    private static func metadata() -> BenchmarkMetadata {
        BenchmarkMetadata(
            commit: BenchmarkMetadata.value(stamp(Attribution.commit)),
            buildTimestamp: BenchmarkMetadata.value(stamp(Attribution.timestamp)),
            iosVersion: BenchmarkMetadata.value(UIDevice.current.systemVersion),
            deviceModel: BenchmarkMetadata.value(deviceModel()),
            modelAvailability: availability(),
            answerLanguage: answerLanguage,
            inputMode: .singleImage
        )
    }

    private static func stamp(_ key: String) -> String? {
        Bundle.main.object(forInfoDictionaryKey: key) as? String
    }

    /// The hardware identifier the device reports — `iPhone17,1`, not the
    /// "iPhone" `UIDevice.current.model` says — because two runs on the same iOS
    /// are told apart by the hardware, not by the family name.
    private static func deviceModel() -> String? {
        var info = utsname()
        guard uname(&info) == 0 else { return UIDevice.current.model }

        // `machine` is a fixed-size C buffer: the identifier ends at the first
        // zero byte, and whatever follows it is padding.
        let identifier = withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return identifier.isEmpty ? UIDevice.current.model : identifier
    }

    /// The model's own answer in the file's spelling: `available` when it can be
    /// reached, otherwise the reason it cannot — the same four the app shows a
    /// person, so a baseline's "no answers" has a cause beside it.
    private static func availability() -> BenchmarkModelAvailability {
        guard let reason = ModelUnavailability.current else { return .available }

        switch reason {
        case .deviceNotEligible: return .deviceNotEligible
        case .notEnabled: return .notEnabled
        case .modelNotReady: return .modelNotReady
        case .failed: return .failed
        }
    }

    // MARK: The file

    /// Writes the CSV and answers where it landed.
    ///
    /// The name carries the moment of the run so two runs never overwrite one
    /// another in Documents, where nobody is watching to rename anything.
    private static func write(_ csv: String, into directory: URL, at date: Date) throws -> URL {
        let url = directory.appending(path: fileName(at: date))
        try csv.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func fileName(at date: Date) -> String {
        let formatter = DateFormatter()
        // The format string is the file's own, so the machine that reads it
        // back gets the same digits: no locale, no user setting.
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        // Sortable, and no colon: a name Files and a shell both accept.
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return "classifier-benchmark-\(formatter.string(from: date)).csv"
    }

    private static func documentsFolder() -> URL? {
        try? FileManager.default.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
    }
}

// MARK: - The catalogue

/// The answer key, read from the same file `DemoCloset` seeds from.
///
/// A narrow view of `Mocks/closet.json` rather than `DemoCloset`'s: seeding
/// SwiftData is not this tool's job, and the benchmark only needs the six
/// fields and the two strings that name a row. The enums decode the file's own
/// labels, so a catalogue that drifts from the app's vocabulary fails loudly
/// instead of scoring against a spelling nobody uses.
private struct BenchmarkCatalogue: Decodable {
    let garments: [Garment]

    struct Garment: Decodable {
        let asset: String
        let name: String
        let category: ClothingCategory
        let warmth: Warmth
        let season: Season?
        let bodyArea: BodyArea?
        let role: GarmentRole?
        let colours: String
    }

    static func load() throws -> BenchmarkCatalogue {
        guard let url = Bundle.main.url(
            forResource: "closet",
            withExtension: "json",
            subdirectory: "Mocks"
        ) else {
            throw BenchmarkRunError.catalogueMissing
        }

        do {
            return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        } catch {
            throw BenchmarkRunError.catalogueUnreadable(error.localizedDescription)
        }
    }
}

/// Why a run could not start at all. A single garment's failure is not one of
/// these: it goes in the CSV's `note` column instead.
enum BenchmarkRunError: LocalizedError {
    case catalogueMissing
    case catalogueUnreadable(String)

    var errorDescription: String? {
        switch self {
        case .catalogueMissing:
            "Mocks/closet.json is missing from the bundle."
        case .catalogueUnreadable(let reason):
            "Mocks/closet.json could not be read: \(reason)"
        }
    }
}

/// English, always: the catalogue's field labels are the app's English raw
/// values and its garment names are English, so an Italian run would score every
/// one of those as a miss. Colours are no longer a reason to pin the language —
/// they are scored by family, which carries both vocabularies.
private let answerLanguage = Localization.english.modelLanguage
#endif
