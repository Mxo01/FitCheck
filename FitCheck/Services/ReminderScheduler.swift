import Foundation
import UserNotifications

/// Schedules the daily morning reminder from Settings.
///
/// A local notification, repeating on a calendar trigger — scheduled on the
/// device, delivered by the device, with nothing sent anywhere. The setting
/// used to be stored and never acted on, under copy that said "Scheduled
/// locally".
enum ReminderScheduler {

    private static let identifier = "fitcheck.morningReminder"

    /// The one catalog the reminder's sentence lives in.
    private static let table = "Services"

    /// Brings the pending notification in line with the setting.
    ///
    /// `asking` decides how permission is sought when it hasn't been yet.
    /// Called on launch it is `false`, and the request is *provisional*: the
    /// reminder lands quietly in Notification Center without a prompt nobody
    /// asked for. Called when the wearer turns the reminder on, it is `true`
    /// and the system asks properly.
    ///
    /// `localization` is the language the reminder is written in, taken here
    /// because the copy is baked into the request when it is scheduled: asking
    /// at delivery would read whatever the device says by then. Left `nil` it
    /// resolves the choice the Settings tab stored — the answer a call site
    /// with no `Localization` of its own can still give.
    static func sync(
        enabled: Bool,
        minutes: Int,
        asking: Bool,
        localization: Localization? = nil
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard enabled else { return }

        guard await isAuthorised(center, asking: asking) else { return }

        let speech: Localization
        if let localization {
            speech = localization
        } else {
            speech = await storedLocalization()
        }

        let content = UNMutableNotificationContent()
        // The app's name, which is a product name rather than copy: it reads the
        // same in both languages.
        content.title = "Fit Check"
        content.body = speech.string(
            "Today's look is a tap away. See what suits the weather.",
            table: table
        )
        content.sound = .default

        var time = DateComponents()
        time.hour = minutes / 60
        time.minute = minutes % 60

        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        )
        try? await center.add(request)
    }

    /// The language the wearer chose, resolved the way the app root resolves it.
    ///
    /// Read through `UserSettings` rather than from the defaults directly: that
    /// type owns the key, and a second copy of it here would be a second rule
    /// to keep in step.
    private static func storedLocalization() async -> Localization {
        let choice = await MainActor.run { UserSettings(defaults: .forCurrentRun).language }
        return Localization(resolving: choice)
    }

    private static func isAuthorised(_ center: UNUserNotificationCenter, asking: Bool) async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .authorized, .ephemeral:
            return true
        case .provisional:
            // Quiet delivery is already allowed; a deliberate switch-on is
            // the moment to offer the real thing.
            if asking {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
            return true
        case .notDetermined:
            let options: UNAuthorizationOptions = asking
                ? [.alert, .sound]
                : [.alert, .sound, .provisional]
            return (try? await center.requestAuthorization(options: options)) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }
}
