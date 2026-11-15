import SwiftUI
import SwiftData

/// Appearance, language, notifications, AI tuning, and the data/privacy block.
struct SettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(UserSettings.self) private var settings
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.localization) private var l

    @Query private var items: [ClothingItem]

    /// The archive waiting to be handed on, presented in the share sheet.
    @State private var exported: ExportedArchive?

    var body: some View {
        @Bindable var settings = settings

        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // Appearance, and the language right beside it: the two decide
                // how the whole app reads, so neither is buried under the rest.
                VStack(spacing: 0) {
                    SectionCaption(text: l("Appearance", table: "Settings"), symbol: "circle.lefthalf.filled")
                    InsetCard {
                        SegmentedControl(
                            options: UserSettings.Appearance.allCases.map { ($0, appearanceLabel($0)) },
                            selection: $settings.appearance
                        )
                        .padding(16)

                        Rectangle()
                            .fill(theme.separator)
                            .frame(height: 0.5)

                        // `$settings.language` is what `RootView` resolves the
                        // interface from, so the choice takes effect on the
                        // next frame without a relaunch.
                        InsetRow(title: l("Language", table: "Settings"), showsDivider: false) {
                            Picker(
                                l("Language", table: "Settings"),
                                selection: $settings.language
                            ) {
                                ForEach(AppLanguage.allCases) { language in
                                    Text(language.label(l)).tag(language)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                    }
                    .padding(.horizontal, 20)
                }

                // Notifications
                VStack(spacing: 0) {
                    SectionCaption(text: l("Notifications", table: "Settings"), symbol: "bell")
                    InsetCard {
                        InsetRow(title: l("Daily Morning Reminder", table: "Settings")) {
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
                                            asking: true,
                                            localization: l
                                        )
                                    }
                                }
                        }
                        InsetRow(title: l("Time", table: "Settings"), showsDivider: false) {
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
                    SectionFootnote(text: l("Scheduled locally. Nothing leaves the device.", table: "Settings"))
                }

                // AI & preferences
                VStack(spacing: 0) {
                    SectionCaption(text: l("AI & Preferences", table: "Settings"), symbol: "sparkles")
                    InsetCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(l("Cold Sensitivity", table: "Settings"))
                                    .font(.system(size: 17))
                                    .foregroundStyle(theme.foreground)
                                Spacer()
                                Text(settings.sensitivityLabel(l))
                                    .font(.system(size: 15))
                                    .foregroundStyle(theme.foregroundSecondary)
                            }

                            SnappingSlider(value: $settings.coldSensitivity)

                            HStack {
                                Text(l("Runs cold", table: "Settings"))
                                Spacer()
                                Text(l("Normal", table: "Settings"))
                                Spacer()
                                Text(l("Runs hot", table: "Settings"))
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
                            Text(l("Default Style", table: "Settings"))
                                .font(.system(size: 17))
                                .foregroundStyle(theme.foreground)
                            SegmentedControl(
                                options: UserSettings.Style.allCases.map { ($0, styleLabel($0)) },
                                selection: $settings.preferredStyle
                            )
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)

                        Rectangle()
                            .fill(theme.separator)
                            .frame(height: 0.5)

                        VStack(alignment: .leading, spacing: 10) {
                            Text(l("Look Scope", table: "Settings"))
                                .font(.system(size: 17))
                                .foregroundStyle(theme.foreground)
                            SegmentedControl(
                                options: UserSettings.LookScope.allCases.map { ($0, $0.label(l)) },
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
                    SectionCaption(text: l("Data & Privacy", table: "Settings"), symbol: "lock.shield")
                    InsetCard {
                        InsetRow(title: l("iCloud Sync", table: "Settings")) {
                            Text(l("Off · On-Device", table: "Settings"))
                                .font(.system(size: 15))
                                .foregroundStyle(theme.foregroundSecondary)
                        }
                        Button(action: export) {
                            InsetRow(title: l("Export Your Closet", table: "Settings")) {
                                HStack(spacing: 6) {
                                    Text(l("ZIP · \(items.count) item", table: "Settings"))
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
                            InsetRow(
                                title: l("Reset Worn History", table: "Settings"),
                                titleColor: Theme.red,
                                showsDivider: false
                            ) {
                                EmptyView()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)

                    Text(
                        l(
                            "Photos, garments and history stay on this iPhone. No account, no server. Export writes a ZIP with every garment photo plus a JSON index, and shares it wherever you choose. Only your rounded coordinates leave the device, to read the weather.",
                            table: "Settings"
                        )
                    )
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

    // MARK: Labels

    /// The word on screen for a stored preference.
    ///
    /// The enums' raw values stay what they are — they are the keys these
    /// settings are stored under, so translating them in the model would
    /// forget every choice already made. Only the label reads the catalog.
    private func appearanceLabel(_ appearance: UserSettings.Appearance) -> String {
        switch appearance {
        case .light: l("Light", table: "Settings")
        case .dark: l("Dark", table: "Settings")
        // The same word the language list uses for "follow the device", so it
        // reads from `Common` rather than being written twice.
        case .system: l("System", table: "Common")
        }
    }

    private func styleLabel(_ style: UserSettings.Style) -> String {
        switch style {
        case .casual: l("Casual", table: "Settings")
        case .smartCasual: l("Smart Casual", table: "Settings")
        case .formal: l("Formal", table: "Settings")
        }
    }

    // MARK: Actions

    private func export() {
        app.showToast(
            .info,
            l("Preparing export…", table: "Settings"),
            l("Writing PNGs and index.json", table: "Settings")
        )
        Task {
            do {
                // The archive is only useful once it leaves the sandbox, so
                // the share sheet is the result — Save to Files, AirDrop, Mail.
                // A toast naming a file in a temporary folder the user can't
                // open was the whole of it before.
                exported = ExportedArchive(url: try await ClosetExporter.export(items: items))
            } catch {
                // The failure's own description comes from Foundation, which
                // localises it to the device's language, not the interface's.
                app.showToast(
                    .error,
                    l("Export failed", table: "Settings"),
                    error.localizedDescription
                )
            }
        }
    }

    private func resetHistory() {
        let affected = items
        let context = affected.first?.modelContext ?? self.context

        app.confirm(
            message: l(
                "Every “worn today” record will be deleted from this iPhone. Outfit suggestions will start from scratch. This can't be undone.",
                table: "Settings"
            ),
            action: l("Reset", table: "Settings")
        ) {
            for item in affected {
                item.wornCount = 0
                item.lastWornDate = nil
            }
            try? context.save()
            app.showToast(
                .success,
                l("Worn history reset", table: "Settings"),
                l("Suggestions start from scratch", table: "Settings")
            )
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
