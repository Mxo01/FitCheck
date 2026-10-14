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

    /// Brings the pending notification in line with the setting.
    ///
    /// `asking` decides how permission is sought when it hasn't been yet.
    /// Called on launch it is `false`, and the request is *provisional*: the
    /// reminder lands quietly in Notification Center without a prompt nobody
    /// asked for. Called when the wearer turns the reminder on, it is `true`
    /// and the system asks properly.
    static func sync(enabled: Bool, minutes: Int, asking: Bool) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard enabled else { return }

        guard await isAuthorised(center, asking: asking) else { return }

        let content = UNMutableNotificationContent()
        content.title = "Fit Check"
        content.body = "Today's look is a tap away. See what suits the weather."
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
