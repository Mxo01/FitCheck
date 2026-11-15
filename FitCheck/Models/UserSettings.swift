import SwiftUI

/// Preferences from the Settings tab. Backed by `@AppStorage` rather than
/// SwiftData: these are device-local knobs, not closet content, and they need
/// to be readable before the model container opens.
@MainActor
@Observable
final class UserSettings {

    enum Appearance: String, CaseIterable, Identifiable {
        case light = "Light"
        case dark = "Dark"
        case system = "System"

        var id: String { rawValue }

        var colorScheme: ColorScheme? {
            switch self {
            case .light: .light
            case .dark: .dark
            case .system: nil
            }
        }
    }

    enum Style: String, CaseIterable, Identifiable {
        case casual = "Casual"
        case smartCasual = "Smart Casual"
        case formal = "Formal"

        var id: String { rawValue }
    }

    /// How much look to ask the stylist for.
    ///
    /// Two products rather than two effort levels: the simple scope dresses the
    /// essentials and stops, the complete one fills the look body area by body
    /// area. The Italian names are the raw values — the stored preference and
    /// the words the stylist prompt quotes — while the interface labels them
    /// from the catalog in the language on screen, and the cap each one allows
    /// is read from here by both the instructions and the schema, so the
    /// sentence the model reads and the answer it is allowed to emit can never
    /// disagree.
    enum LookScope: String, CaseIterable, Identifiable, Sendable {
        case simple = "Semplice"
        case complete = "Completo"

        var id: String { rawValue }

        /// The scope's words on screen.
        ///
        /// The raw value is the stored preference and the word the stylist
        /// prompt quotes, so it stays the product's own name and is never
        /// translated. Both screens read the label from here rather than each
        /// mapping the cases itself, so the two words on the chips and in
        /// Settings can never drift apart.
        func label(_ l: Localization) -> String {
            switch self {
            case .simple: l("Semplice", table: "Common")
            case .complete: l("Completo", table: "Common")
            }
        }

        /// The most garments a look may contain, enforced by the schema.
        var maximumElements: Int {
            switch self {
            case .simple: Self.simpleMaximumElements
            case .complete: Self.completeMaximumElements
            }
        }

        /// Essentials plus, at most, one layer — and an accessory only when the
        /// weather asks for one.
        static let simpleMaximumElements = 5

        /// Ten, because ten fits the context window with room to spare.
        ///
        /// Measured against a real 60-garment `OutfitGenerator.Catalogue` —
        /// the app's own `catalogueLimit` — with `StylistPrompt` and
        /// `Catalogue.schema` as they ship: the `.complete` instructions are
        /// 1,956 characters and the rendered prompt 6,140 (5,789 of them the
        /// closet listing), so 8,096 characters of text. The schema is 1,029
        /// characters at a cap of 10 and 1,028 at 9: the cap is one digit, so
        /// a lower one buys no room. Total 9,125 characters at 3.0 characters
        /// per token — conservative on purpose, English tokenises nearer 4, so
        /// it over-counts tokens and never under-counts the space used — is
        /// 3,041.7, rounded up to 3,042 tokens against the model's 4,096-token
        /// `contextSize`. That leaves 1,054 tokens, 25.7% of the window, above
        /// the 20% floor this number is chosen against. A cap of 9 lands on
        /// the same 3,042 after rounding.
        ///
        /// The character ratio is the method because `SystemLanguageModel
        /// .default.tokenCount(for:)` needs the model assets installed and
        /// throws without them.
        static let completeMaximumElements = 10
    }

    var appearance: Appearance {
        didSet { store(appearance.rawValue, for: .appearance) }
    }
    var preferredStyle: Style {
        didSet { store(preferredStyle.rawValue, for: .style) }
    }
    var lookScope: LookScope {
        didSet { store(lookScope.rawValue, for: .lookScope) }
    }
    /// The interface language. `.system` follows the device, which is also how
    /// the system's per-app language setting reaches the app.
    var language: AppLanguage {
        didSet { store(language.rawValue, for: .language) }
    }
    /// 0 = runs cold, 100 = runs hot.
    var coldSensitivity: Int {
        didSet { store(coldSensitivity, for: .sensitivity) }
    }
    var morningReminderEnabled: Bool {
        didSet { store(morningReminderEnabled, for: .reminderEnabled) }
    }

    /// Minutes past midnight. Stored as a scalar so the reminder survives
    /// timezone changes — a `Date` would carry a meaningless calendar day.
    var reminderMinutes: Int {
        didSet { store(reminderMinutes, for: .reminderTime) }
    }

    /// `DatePicker` needs a `Date`; this projects the stored minutes onto
    /// today's calendar and back.
    var reminderDate: Date {
        get {
            Calendar.current.date(
                bySettingHour: reminderMinutes / 60,
                minute: reminderMinutes % 60,
                second: 0,
                of: .now
            ) ?? .now
        }
        set {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            reminderMinutes = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
        }
    }

    var reminderTime: String {
        String(format: "%02d:%02d", reminderMinutes / 60, reminderMinutes % 60)
    }

    /// "Runs cold" / "Normal" / "Runs hot" — the label beside the slider.
    ///
    /// English, for the tests and for anything that stores it; the screen asks
    /// `sensitivityLabel(_:)` so the word follows the chosen language.
    var sensitivityLabel: String {
        switch coldSensitivity {
        case ..<34: "Runs cold"
        case 67...: "Runs hot"
        default: "Normal"
        }
    }

    /// The slider's label in the wearer's language, from the `Settings` catalog.
    func sensitivityLabel(_ l: Localization) -> String {
        switch coldSensitivity {
        case ..<34: l("Runs cold", table: Self.table)
        case 67...: l("Runs hot", table: Self.table)
        default: l("Normal", table: Self.table)
        }
    }

    /// The catalog these preferences live in.
    private static let table = "Settings"

    // MARK: Persistence

    private enum Key: String {
        case appearance = "settings.appearance"
        case style = "settings.style"
        case lookScope = "settings.lookScope"
        case sensitivity = "settings.coldSensitivity"
        case language = "settings.language"
        case reminderEnabled = "settings.reminderEnabled"
        /// Deliberately *not* the old `settings.reminderTimeIndex`: that key
        /// held an index into a four-slot list, and reading a stored `2` as
        /// minutes-past-midnight silently reset the reminder to 00:02.
        case reminderTime = "settings.reminderMinutes"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        appearance = Appearance(
            rawValue: defaults.string(forKey: Key.appearance.rawValue) ?? ""
        ) ?? .system
        preferredStyle = Style(
            rawValue: defaults.string(forKey: Key.style.rawValue) ?? ""
        ) ?? .smartCasual
        // "Semplice" is the default: the shortest look that still dresses
        // someone is the one that reads as a stylist rather than a wardrobe
        // dump, and it is the cheaper answer to wait for.
        lookScope = LookScope(
            rawValue: defaults.string(forKey: Key.lookScope.rawValue) ?? ""
        ) ?? .simple
        coldSensitivity = defaults.object(forKey: Key.sensitivity.rawValue) as? Int ?? 50
        // No migration: the key is new, and an absent one means the device
        // decides, which is what a reader who never opened this row expects.
        language = AppLanguage(
            rawValue: defaults.string(forKey: Key.language.rawValue) ?? ""
        ) ?? .system
        morningReminderEnabled = defaults.object(forKey: Key.reminderEnabled.rawValue) as? Bool ?? true
        // Default 07:30, matching the prototype's preselected slot.
        reminderMinutes = defaults.object(forKey: Key.reminderTime.rawValue) as? Int ?? (7 * 60 + 30)
    }

    private func store(_ value: Any, for key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }
}

extension UserDefaults {
    /// `.standard` normally; a throwaway domain under UI test, so a run can't
    /// inherit preferences left behind by an earlier one.
    static var forCurrentRun: UserDefaults {
        guard FitCheckApp.isUITesting else { return .standard }
        let suite = "FitCheckUITests-\(ProcessInfo.processInfo.processIdentifier)"
        return UserDefaults(suiteName: suite) ?? .standard
    }
}
