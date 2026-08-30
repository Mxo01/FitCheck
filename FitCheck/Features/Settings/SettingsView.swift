import SwiftUI

/// App preferences: appearance, morning reminder notifications, and AI
/// tuning (e.g. cold sensitivity).
///
/// Placeholder pending the Claude Design implementation.
struct SettingsView: View {
    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Text("Theme")
                }
                Section("Notifications") {
                    Text("Morning reminder")
                }
                Section("AI") {
                    Text("Cold sensitivity")
                }
            }
            .navigationTitle("Settings")
        }
    }
}

#Preview {
    SettingsView()
}
