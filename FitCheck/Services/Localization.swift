import Foundation
import FoundationModels
import SwiftUI

// MARK: - The choice

/// The language the wearer picked in Settings.
///
/// `.system` is the default, and the only case that defers: it follows the
/// device, including the per-app language the system's own Settings sheet
/// writes. A concrete case overrides that, so the app can be read in Italian
/// on a phone that is otherwise English.
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case english
    case italian

    var id: String { rawValue }

    /// The catalog code this choice stands for, or `nil` when the device
    /// decides. The codes are catalog locales, not names: `LanguageResolution`
    /// owns which of them actually ship.
    var code: String? {
        switch self {
        case .system: nil
        case .english: "en"
        case .italian: "it"
        }
    }

    /// The word the picker shows, written in the language currently on screen.
    ///
    /// Taking the `Localization` as an argument is what keeps this copy in the
    /// catalog with the rest: a language list whose entries are hardcoded
    /// strings would be the one screen that never translates.
    func label(_ localization: Localization) -> String {
        switch self {
        case .system: localization.string("System", table: "Common")
        case .english: localization.string("English", table: "Common")
        case .italian: localization.string("Italiano", table: "Common")
        }
    }
}

// MARK: - The rule

/// Decides which catalog code the interface speaks.
///
/// Pure on purpose — no SwiftUI, no bundle, no system call of its own — so the
/// rule can be exercised on any input without a device or a launched app. The
/// code it returns is always one of `shipped`: a language the bundler did not
/// carry cannot be drawn.
enum LanguageResolution {

    /// Every language that ships with a catalog.
    ///
    /// One array rather than a `switch`: a third language is one entry here
    /// plus its own `.lproj` in the catalogs, and nothing in this file learns
    /// about it.
    static let shipped = ["en", "it"]

    /// What is shown when nothing else can be honoured.
    static let fallback = "en"

    /// The resolved catalog code for a choice and a list of preferred
    /// languages, in the system's own order.
    ///
    /// A concrete override wins when the app carries its catalog. An override
    /// the app has no catalog for is treated as *no override* rather than as
    /// English: it falls through to the preferred list, and only then to
    /// English. Answering English outright would pin the interface to a
    /// language the wearer did not ask for on a phone that prefers one the app
    /// does speak — the exact failure this change exists to remove.
    static func code(override choice: AppLanguage, preferred: [String], shipped: [String]) -> String {
        if let chosen = choice.code, shipped.contains(chosen) {
            return chosen
        }
        return firstShipped(in: preferred, shipped: shipped)
    }

    /// The first preferred language the app carries a catalog for.
    ///
    /// Only the language code is compared: `it-IT` and `it_CH` are the same
    /// interface language, and the region is the catalog's business, not the
    /// fallback's.
    private static func firstShipped(in preferred: [String], shipped: [String]) -> String {
        for identifier in preferred {
            let language = identifier.prefix { $0 != "-" && $0 != "_" }.lowercased()
            if shipped.contains(language) {
                return language
            }
        }
        return fallback
    }
}

// MARK: - The value

/// One resolved language, carried through the environment.
///
/// A value rather than shared state: SwiftUI rebuilds it when the setting
/// changes and hands the same answer to every reader in the same frame, so a
/// translated label and a `Text(date, format:)` can never disagree about which
/// language is on screen.
///
/// It also answers the second question the setting raises: whether Apple
/// Intelligence can reply in that language. The interface is localised by the
/// app, the model by the system, and the two lists are not the same.
struct Localization: Equatable, Sendable {

    /// The catalog code the interface speaks, one of `LanguageResolution.shipped`.
    let code: String

    /// The language the stylist and the classifier are asked to answer in.
    let modelLanguage: String

    /// True when the model cannot answer in the interface's language, so the
    /// screen can say so instead of pretending the reply is in Italian.
    let modelSpeaksAnotherLanguage: Bool

    /// Drives `Text(date, format:)`, every `FormatStyle` default and the
    /// catalog lookup, so one number renders the same way everywhere.
    var locale: Locale { Locale(identifier: code) }

    /// The catalog bundle for `code`.
    ///
    /// Resolved on access rather than stored: `Bundle` reads as a reference
    /// type, and keeping the value free of one keeps `Equatable` about the
    /// language instead of about object identity. Foundation caches a bundle
    /// per path, so this is a lookup, not a directory scan.
    var bundle: Bundle {
        guard let path = Bundle.main.path(forResource: code, ofType: "lproj"),
              let localized = Bundle(path: path)
        else {
            // A code with no catalog still has to answer: `.main` gives the
            // source language back, which is the same text the key carries.
            return .main
        }
        return localized
    }

    /// English, for a value built outside the app's own root: previews, a
    /// view pulled out of context, the environment's default.
    static let english = Localization(code: LanguageResolution.fallback, modelLanguage: LanguageResolution.fallback)

    /// A known pair, with no model probing — the shape tests and previews want.
    init(code: String, modelLanguage: String) {
        self.code = code
        self.modelLanguage = modelLanguage
        self.modelSpeaksAnotherLanguage = modelLanguage != code
    }

    /// A code whose model language is asked of `modelSupports`.
    ///
    /// The closure is a parameter, invoked once here, so a test can drive the
    /// fallback without the model and the production default can be the real
    /// answer. It is deliberately not stored: the outcome is what the rest of
    /// the app reads.
    init(code: String, modelSupports: (String) -> Bool = Localization.modelSupportsLanguage) {
        self.init(
            code: code,
            modelLanguage: modelSupports(code) ? code : LanguageResolution.fallback
        )
    }

    /// Resolves a setting against the device and the shipped catalogs. The
    /// one entry point the app root uses, so the interface language and the
    /// model language are decided together.
    init(
        resolving choice: AppLanguage,
        preferred: [String] = Locale.preferredLanguages,
        shipped: [String] = LanguageResolution.shipped,
        modelSupports: (String) -> Bool = Localization.modelSupportsLanguage
    ) {
        self.init(
            code: LanguageResolution.code(override: choice, preferred: preferred, shipped: shipped),
            modelSupports: modelSupports
        )
    }

    /// A key from a catalog, in this language.
    ///
    /// `table` is the catalog's file name: `Common` for the copy the whole app
    /// shares, and one table per feature from there.
    func string(_ key: String.LocalizationValue, table: String = "Localizable") -> String {
        String(localized: key, table: table, bundle: bundle, locale: locale)
    }

    /// Same lookup, short enough to read inside a view body:
    /// `l("Style Me", table: "Home")`.
    func callAsFunction(_ key: String.LocalizationValue, table: String = "Localizable") -> String {
        string(key, table: table)
    }

    /// Whether Apple Intelligence can answer in `language`.
    ///
    /// The default for `modelSupports`. Its list is the system's and moves with
    /// the OS, so it is asked rather than hardcoded.
    static func modelSupportsLanguage(_ language: String) -> Bool {
        SystemLanguageModel.default.supportedLanguages.contains {
            $0.languageCode?.identifier.lowercased() == language
        }
    }
}

// MARK: - Environment

extension EnvironmentValues {
    /// The language every view below the root reads its copy from.
    var localization: Localization {
        get { self[LocalizationKey.self] }
        set { self[LocalizationKey.self] = newValue }
    }
}

private struct LocalizationKey: EnvironmentKey {
    /// English until the app root replaces it, so a preview or a view built out
    /// of context still resolves its keys instead of returning them raw.
    static let defaultValue = Localization.english
}
