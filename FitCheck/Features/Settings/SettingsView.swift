import SwiftUI
import SwiftData

/// Appearance, notifications, AI tuning, and the data/privacy block.
struct SettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(UserSettings.self) private var settings
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context

    @Query private var items: [ClothingItem]

    /// The archive waiting to be handed on, presented in the share sheet.
    @State private var exported: ExportedArchive?

    var body: some View {
        @Bindable var settings = settings

        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // Appearance
                VStack(spacing: 0) {
                    SectionCaption(text: "Appearance", symbol: "circle.lefthalf.filled")
                    InsetCard {
                        SegmentedControl(
                            options: UserSettings.Appearance.allCases.map { ($0, $0.rawValue) },
                            selection: $settings.appearance
                        )
                        .padding(16)
                    }
                    .padding(.horizontal, 20)
                }

                // Notifications
                VStack(spacing: 0) {
                    SectionCaption(text: "Notifications", symbol: "bell")
                    InsetCard {
                        InsetRow(title: "Daily Morning Reminder") {
                            Toggle("", isOn: $settings.morningReminderEnabled)
                                .labelsHidden()
                                .tint(Theme.green)
                                .onChange(of: settings.morningReminderEnabled) { _, isOn in
                                    // Switched on by hand: the moment to ask
                                    // for permission properly.
                                    guard isOn, !FitCheckApp.isUITesting else { return }
                                    Task {
                                        await ReminderScheduler.sync(
                                            enabled: true,
                                            minutes: settings.reminderMinutes,
                                            asking: true
                                        )
                                    }
                                }
                        }
                        InsetRow(title: "Time", showsDivider: false) {
                            // A wheel, not a cycling button: four taps to move
                            // one slot backwards was the wrong affordance.
                            DatePicker(
                                "",
                                selection: $settings.reminderDate,
                                displayedComponents: .hourAndMinute
                            )
                            .labelsHidden()
                            .datePickerStyle(.compact)
                        }
                        .opacity(settings.morningReminderEnabled ? 1 : 0.4)
                        .disabled(!settings.morningReminderEnabled)
                    }
                    .padding(.horizontal, 20)
                    SectionFootnote(text: "Scheduled locally. Nothing leaves the device.")
                }

                // AI & preferences
                VStack(spacing: 0) {
                    SectionCaption(text: "AI & Preferences", symbol: "sparkles")
                    InsetCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Cold Sensitivity")
                                    .font(.system(size: 17))
                                    .foregroundStyle(theme.foreground)
                                Spacer()
                                Text(settings.sensitivityLabel)
                                    .font(.system(size: 15))
                                    .foregroundStyle(theme.foregroundSecondary)
                            }

                            SnappingSlider(value: $settings.coldSensitivity)

                            HStack {
                                Text("Runs cold")
                                Spacer()
                                Text("Normal")
                                Spacer()
                                Text("Runs hot")
                            }
                            .font(.system(size: 12))
                            .foregroundStyle(theme.foregroundTertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)

                        Rectangle()
                            .fill(theme.separator)
                            .frame(height: 0.5)

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Default Style")
                                .font(.system(size: 17))
                                .foregroundStyle(theme.foreground)
                            SegmentedControl(
                                options: UserSettings.Style.allCases.map { ($0, $0.rawValue) },
                                selection: $settings.preferredStyle
                            )
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)

                        Rectangle()
                            .fill(theme.separator)
                            .frame(height: 0.5)

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Look Scope")
                                .font(.system(size: 17))
                                .foregroundStyle(theme.foreground)
                            SegmentedControl(
                                options: UserSettings.LookScope.allCases.map { ($0, $0.rawValue) },
                                selection: $settings.lookScope
                            )
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                    .padding(.horizontal, 20)
                }

                // Data & privacy
                VStack(spacing: 0) {
                    SectionCaption(text: "Data & Privacy", symbol: "lock.shield")
                    InsetCard {
                        InsetRow(title: "iCloud Sync") {
                            Text("Off · On-Device")
                                .font(.system(size: 15))
                                .foregroundStyle(theme.foregroundSecondary)
                        }
                        Button(action: export) {
                            InsetRow(title: "Export Your Closet") {
                                HStack(spacing: 6) {
                                    Text("ZIP · \(items.count) item\(items.count == 1 ? "" : "s")")
                                        .font(.system(size: 15))
                                        .foregroundStyle(theme.foregroundSecondary)
                                    Image(systemName: "square.and.arrow.down")
                                        .font(.system(size: 14))
                                        .foregroundStyle(theme.foregroundTertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Button(action: resetHistory) {
                            InsetRow(title: "Reset Worn History", titleColor: Theme.red, showsDivider: false) {
                                EmptyView()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)

                    Text("Photos, garments and history stay on this iPhone. No account, no server. Export writes a ZIP with every garment photo plus a JSON index, and shares it wherever you choose. Only your rounded coordinates leave the device, to read the weather.")
                        .font(.system(size: 13))
                        .lineSpacing(2)
                        .foregroundStyle(theme.foregroundTertiary)
                        .padding(.horizontal, 36)
                        .padding(.top, 22)
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .sheet(item: $exported) { archive in
            ShareSheet(items: [archive.url])
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: Actions

    private func export() {
        app.showToast(.info, "Preparing export…", "Writing PNGs and index.json")
        Task {
            do {
                // The archive is only useful once it leaves the sandbox, so
                // the share sheet is the result — Save to Files, AirDrop, Mail.
                // A toast naming a file in a temporary folder the user can't
                // open was the whole of it before.
                exported = ExportedArchive(url: try await ClosetExporter.export(items: items))
            } catch {
                app.showToast(.error, "Export failed", error.localizedDescription)
            }
        }
    }

    private func resetHistory() {
        let affected = items
        let context = affected.first?.modelContext ?? self.context

        app.confirm(
            message: "Every “worn today” record will be deleted from this iPhone. Outfit suggestions will start from scratch. This can't be undone.",
            action: "Reset"
        ) {
            for item in affected {
                item.wornCount = 0
                item.lastWornDate = nil
            }
            try? context.save()
            app.showToast(.success, "Worn history reset", "Suggestions start from scratch")
        }
    }
}

/// A finished export, identifiable so it can drive `sheet(item:)`.
private struct ExportedArchive: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The system share sheet. `ShareLink` needs the file before the tap; this
/// presents one for a file that only exists once the export finishes.
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
