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

    var appearance: Appearance {
        didSet { store(appearance.rawValue, for: .appearance) }
    }
    var preferredStyle: Style {
        didSet { store(preferredStyle.rawValue, for: .style) }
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
    var sensitivityLabel: String {
        switch coldSensitivity {
        case ..<34: "Runs cold"
        case 67...: "Runs hot"
        default: "Normal"
        }
    }

    // MARK: Persistence

    private enum Key: String {
        case appearance = "settings.appearance"
        case style = "settings.style"
        case sensitivity = "settings.coldSensitivity"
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
        coldSensitivity = defaults.object(forKey: Key.sensitivity.rawValue) as? Int ?? 50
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
