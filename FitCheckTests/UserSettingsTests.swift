import Testing
import Foundation
@testable import FitCheck

// MARK: - Fixtures

/// A defaults domain of this test only.
///
/// The suite name carries a UUID so two tests running side by side cannot
/// collide, and it is never `.standard`: the simulator's own settings would
/// otherwise decide the outcome, and a test that wrote there would decide
/// someone else's.
private func makeScratchDefaults() -> UserDefaults {
    let suite = "FitCheckTests.UserSettings.\(UUID().uuidString)"
    return UserDefaults(suiteName: suite)!
}

/// A calendar day built from a wall-clock hour and minute.
///
/// The reminder is stored as minutes past midnight, and the picker hands it a
/// `Date`, so every reading is built the same way the picker builds one.
private func makeDate(hour: Int, minute: Int, second: Int = 0) throws -> Date {
    try #require(
        Calendar.current.date(bySettingHour: hour, minute: minute, second: second, of: .now)
    )
}

/// What the Settings tab shows on a first launch, stated once so the
/// assertions read as a promise instead of a scatter of literals.
private enum Defaults {
    static let appearance = UserSettings.Appearance.system
    static let style = UserSettings.Style.smartCasual
    static let lookScope = UserSettings.LookScope.simple
    static let coldSensitivity = 50
    static let reminderEnabled = true
    static let reminderHour = 7
    static let reminderMinute = 30
    static let reminderMinutes = reminderHour * 60 + reminderMinute
    static let reminderTime = "07:30"
}

/// Values that are none of the defaults, so a preference that never reached the
/// defaults reads back as something else and the test fails.
private enum Stored {
    static let coldSensitivity = 72
    static let reminderHour = 6
    static let reminderMinute = 15
    static let reminderMinutes = reminderHour * 60 + reminderMinute
    /// Pinned rather than rebuilt from the numbers above: formatting the value
    /// the same way production does would let a broken format pass.
    static let reminderTime = "06:15"
}

/// A string a stored preference could hold that names no case — the shape of a
/// value left behind by a renamed or removed choice.
private let unrecognisedValue = "Sepia"

/// The keys `UserSettings` reads, spelled here because its own `Key` enum is
/// private: planting a value the initialiser has to reject means writing under
/// the key it reads.
private enum StoredKey {
    static let appearance = "settings.appearance"
    static let style = "settings.style"
    static let lookScope = "settings.lookScope"
}

/// An hour and minute on a real day, with the string the tab shows for it.
///
/// Internal rather than private because a `@Test` takes one as its parameter,
/// and a test method may not expose a file-private type.
struct ClockReading: Sendable, CustomStringConvertible {
    let hour: Int
    let minute: Int
    let shown: String

    var description: String { "\(hour):\(minute) → \(shown)" }
}

/// Midnight and 23:59 are the ends of the day; 07:05 is there because a
/// single-digit minute is what the padding is for.
private let clockReadings = [
    ClockReading(hour: 0, minute: 0, shown: "00:00"),
    ClockReading(hour: 7, minute: 5, shown: "07:05"),
    ClockReading(hour: 9, minute: 30, shown: "09:30"),
    ClockReading(hour: 13, minute: 45, shown: "13:45"),
    ClockReading(hour: 23, minute: 59, shown: "23:59"),
]

/// A slider value and the label the tab puts beside it.
struct SensitivityReading: Sendable, CustomStringConvertible {
    let value: Int
    let label: String

    var description: String { "\(value) → \(label)" }
}

/// Both thresholds and the values either side of them, which is where an
/// off-by-one would show.
private let sensitivityReadings = [
    SensitivityReading(value: 0, label: "Runs cold"),
    SensitivityReading(value: 33, label: "Runs cold"),
    SensitivityReading(value: 34, label: "Normal"),
    SensitivityReading(value: 50, label: "Normal"),
    SensitivityReading(value: 66, label: "Normal"),
    SensitivityReading(value: 67, label: "Runs hot"),
    SensitivityReading(value: 100, label: "Runs hot"),
]

// MARK: - Preferences on disk

/// The preferences the Settings tab stores, read back the way the app reads
/// them: through a `UserSettings` built on the same defaults.
@MainActor
@Suite("User settings storage")
struct UserSettingsStorageTests {

    @Test("Appearance round-trips", arguments: UserSettings.Appearance.allCases)
    func appearanceRoundTrips(appearance: UserSettings.Appearance) {
        let defaults = makeScratchDefaults()
        let testSubject = UserSettings(defaults: defaults)

        testSubject.appearance = appearance

        let reopened = UserSettings(defaults: defaults)
        #expect(reopened.appearance == appearance)
    }

    @Test("Preferred style round-trips", arguments: UserSettings.Style.allCases)
    func styleRoundTrips(style: UserSettings.Style) {
        let defaults = makeScratchDefaults()
        let testSubject = UserSettings(defaults: defaults)

        testSubject.preferredStyle = style

        let reopened = UserSettings(defaults: defaults)
        #expect(reopened.preferredStyle == style)
    }

    @Test("Cold sensitivity round-trips")
    func coldSensitivityRoundTrips() {
        let defaults = makeScratchDefaults()
        let testSubject = UserSettings(defaults: defaults)

        testSubject.coldSensitivity = Stored.coldSensitivity

        let reopened = UserSettings(defaults: defaults)
        #expect(reopened.coldSensitivity == Stored.coldSensitivity)
    }

    /// Off as well as on: a switch stored as `false` is the case an
    /// initialiser that reads back "absent or true" would get wrong.
    @Test("The morning reminder switch round-trips", arguments: [true, false])
    func reminderSwitchRoundTrips(isEnabled: Bool) {
        let defaults = makeScratchDefaults()
        let testSubject = UserSettings(defaults: defaults)

        testSubject.morningReminderEnabled = isEnabled

        let reopened = UserSettings(defaults: defaults)
        #expect(reopened.morningReminderEnabled == isEnabled)
    }

    @Test("Reminder minutes round-trip")
    func reminderMinutesRoundTrip() {
        let defaults = makeScratchDefaults()
        let testSubject = UserSettings(defaults: defaults)

        testSubject.reminderMinutes = Stored.reminderMinutes

        let reopened = UserSettings(defaults: defaults)
        #expect(reopened.reminderMinutes == Stored.reminderMinutes)
        #expect(reopened.reminderTime == Stored.reminderTime)
    }

    /// The look scope's default is asserted in `LookScopeStorageTests`, beside
    /// the rest of its storage contract.
    @Test("An untouched domain reads as the documented defaults")
    func untouchedDomainYieldsDefaults() {
        let testSubject = UserSettings(defaults: makeScratchDefaults())

        #expect(testSubject.appearance == Defaults.appearance)
        #expect(testSubject.preferredStyle == Defaults.style)
        #expect(testSubject.coldSensitivity == Defaults.coldSensitivity)
        #expect(testSubject.morningReminderEnabled == Defaults.reminderEnabled)
        #expect(testSubject.reminderMinutes == Defaults.reminderMinutes)
        #expect(testSubject.reminderTime == Defaults.reminderTime)
    }

    /// Reading a stale value must fall back, not trap: the initialiser is the
    /// only place a stored string becomes a case, so a force-unwrap there
    /// would crash on launch rather than on a tap.
    @Test("A stored appearance or style that names no case falls back")
    func unrecognisedAppearanceAndStyleFallBack() {
        let defaults = makeScratchDefaults()
        defaults.set(unrecognisedValue, forKey: StoredKey.appearance)
        defaults.set(unrecognisedValue, forKey: StoredKey.style)

        let testSubject = UserSettings(defaults: defaults)

        #expect(testSubject.appearance == Defaults.appearance)
        #expect(testSubject.preferredStyle == Defaults.style)
    }

    // MARK: - The reminder clock

    @Test("A picked date stores its hour and minute", arguments: clockReadings)
    func pickedDateStoresTheTime(reading: ClockReading) throws {
        let defaults = makeScratchDefaults()
        let testSubject = UserSettings(defaults: defaults)

        testSubject.reminderDate = try makeDate(hour: reading.hour, minute: reading.minute)

        #expect(testSubject.reminderMinutes == reading.hour * 60 + reading.minute)
        #expect(testSubject.reminderTime == reading.shown)

        let reopened = UserSettings(defaults: defaults)
        #expect(reopened.reminderTime == reading.shown)
    }

    /// A picker hands over a moment, not a slot: the seconds are the picker's
    /// business and must not become part of what is stored.
    @Test("The seconds on the picked date are dropped")
    func pickedDateDropsSeconds() throws {
        let testSubject = UserSettings(defaults: makeScratchDefaults())
        let seconds = 47
        let expected = ClockReading(hour: 8, minute: 15, shown: "08:15")

        testSubject.reminderDate = try makeDate(
            hour: expected.hour, minute: expected.minute, second: seconds
        )

        #expect(testSubject.reminderTime == expected.shown)
    }

    @Test("Stored minutes come back as a date the picker can show", arguments: clockReadings)
    func storedMinutesProjectOntoToday(reading: ClockReading) {
        let testSubject = UserSettings(defaults: makeScratchDefaults())

        testSubject.reminderMinutes = reading.hour * 60 + reading.minute

        let parts = Calendar.current.dateComponents(
            [.hour, .minute], from: testSubject.reminderDate
        )
        #expect(parts.hour == reading.hour)
        #expect(parts.minute == reading.minute)
        #expect(testSubject.reminderTime == reading.shown)
    }

    // MARK: - The sensitivity label

    @Test("The label changes at 34 and at 67", arguments: sensitivityReadings)
    func sensitivityLabelFollowsTheBoundaries(reading: SensitivityReading) {
        let testSubject = UserSettings(defaults: makeScratchDefaults())

        testSubject.coldSensitivity = reading.value

        #expect(testSubject.sensitivityLabel == reading.label)
    }
}

// MARK: - The look scope

/// The scope is stored under its own key and defaults to Semplice, the shorter
/// of the two looks — the one that reads as a stylist rather than a wardrobe
/// dump, and the cheaper answer to wait for.
@MainActor
@Suite("Look scope storage")
struct LookScopeStorageTests {

    @Test("Both scopes round-trip", arguments: UserSettings.LookScope.allCases)
    func lookScopeRoundTrips(scope: UserSettings.LookScope) {
        let defaults = makeScratchDefaults()
        let testSubject = UserSettings(defaults: defaults)

        testSubject.lookScope = scope

        let reopened = UserSettings(defaults: defaults)
        #expect(reopened.lookScope == scope)
    }

    @Test("A first launch asks for the simple look")
    func untouchedDomainYieldsSimple() {
        let testSubject = UserSettings(defaults: makeScratchDefaults())

        #expect(testSubject.lookScope == Defaults.lookScope)
    }

    @Test("A stored scope that names no case falls back to simple")
    func unrecognisedScopeFallsBack() {
        let defaults = makeScratchDefaults()
        defaults.set(unrecognisedValue, forKey: StoredKey.lookScope)

        let testSubject = UserSettings(defaults: defaults)

        #expect(testSubject.lookScope == Defaults.lookScope)
    }
}
