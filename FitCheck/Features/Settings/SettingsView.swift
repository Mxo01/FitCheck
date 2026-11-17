import SwiftUI
import SwiftData
import UniformTypeIdentifiers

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

    /// Whether the file picker for a closet ZIP is up.
    @State private var isChoosingArchive = false

    #if DEBUG
    /// Whether the Debug-only classifier benchmark sheet is up. Not a wearer's
    /// screen: it asks the live model to classify the shipped catalogue, so a
    /// release build carries neither the sheet nor this line.
    @State private var isShowingBenchmark = false
    #endif

    /// 17pt at the default setting: the title of a preference block, set at
    /// body's size inside its card.
    @ScaledMetric(relativeTo: .body) private var rowTitleSize: CGFloat = 17
    /// 15pt — a value read back beside a title, at subheadline's size.
    @ScaledMetric(relativeTo: .subheadline) private var valueSize: CGFloat = 15
    /// 12pt, the three words under the cold-sensitivity slider.
    @ScaledMetric(relativeTo: .caption) private var scaleSize: CGFloat = 12
    /// 14pt, the arrows on the export and import rows. Each is drawn in the
    /// line of a 15pt label rather than into a frame of its own, so it grows
    /// with it.
    @ScaledMetric(relativeTo: .footnote) private var exportGlyphSize: CGFloat = 14
    /// 13pt, the privacy paragraph at the foot of the screen.
    @ScaledMetric(relativeTo: .footnote) private var footnoteSize: CGFloat = 13

    var body: some View {
        // The benchmark sheet is a Debug-only attachment rather than a block in
        // the screen: a release build has no `ClassifierBenchmarkView` to
        // present, so the modifier itself has to be compiled out.
        #if DEBUG
        settingsContent
            .sheet(isPresented: $isShowingBenchmark) { ClassifierBenchmarkView() }
        #else
        settingsContent
        #endif
    }

    @ViewBuilder
    private var settingsContent: some View {
        @Bindable var settings = settings

        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // Appearance, and the language right beside it: the two decide
                // how the whole app reads, so neither is buried under the rest.
                VStack(spacing: 0) {
                    SectionCaption(text: l("Appearance", table: "Settings"), symbol: "circle.lefthalf.filled")
                    InsetCard {
                        SettingsChoice(
                            title: l("Appearance", table: "Settings"),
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
                            // The switch has no visible words of its own, so the
                            // label it is set with is what VoiceOver reads: an
                            // unnamed switch beside the row's separate title
                            // announced "switch, on" with nothing to attach it to.
                            Toggle(l("Daily Morning Reminder", table: "Settings"), isOn: $settings.morningReminderEnabled)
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
                            //
                            // Compact rather than wheel: it reads as one value
                            // and opens at the size it is asked for. The row
                            // hands it the full width once the title no longer
                            // fits beside it, so the time is never squeezed.
                            DatePicker(
                                l("Time", table: "Settings"),
                                selection: $settings.reminderDate,
                                displayedComponents: .hourAndMinute
                            )
                            .labelsHidden()
                            .datePickerStyle(.compact)
                            .accessibilityLabel(Text(verbatim: l("Time", table: "Settings")))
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
                            // The title and the value read back share a line
                            // while the value fits beside it; past `xxLarge` the
                            // title keeps the full width and the value moves
                            // under it, the way `InsetRow` arranges its own
                            // rows. Squeezing both into one line cut the Italian
                            // value to three characters.
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .firstTextBaseline) {
                                    sensitivityTitle
                                    Spacer(minLength: 8)
                                    sensitivityValue
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    sensitivityTitle
                                    sensitivityValue
                                }
                            }

                            // Named, and it answers with the scale's own word
                            // rather than a bare percentage: VoiceOver reads
                            // "Cold Sensitivity, Runs cold, adjustable".
                            SnappingSlider(
                                value: $settings.coldSensitivity,
                                label: l("Cold Sensitivity", table: "Settings")
                            )
                            .accessibilityValue(Text(verbatim: settings.sensitivityLabel(l)))

                            // Three words across the width stop meaning
                            // anything once each of them needs most of it; past
                            // that they stack in reading order, cold to hot,
                            // which is still the scale the slider moves along.
                            ViewThatFits(in: .horizontal) {
                                HStack {
                                    scaleWord(l("Runs cold", table: "Settings"))
                                    Spacer(minLength: 8)
                                    scaleWord(l("Normal", table: "Settings"))
                                    Spacer(minLength: 8)
                                    scaleWord(l("Runs hot", table: "Settings"))
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    scaleWord(l("Runs cold", table: "Settings"))
                                    scaleWord(l("Normal", table: "Settings"))
                                    scaleWord(l("Runs hot", table: "Settings"))
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)

                        Rectangle()
                            .fill(theme.separator)
                            .frame(height: 0.5)

                        VStack(alignment: .leading, spacing: 10) {
                            Text(l("Default Style", table: "Settings"))
                                .font(.system(size: rowTitleSize))
                                .foregroundStyle(theme.foreground)
                            SettingsChoice(
                                title: l("Default Style", table: "Settings"),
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
                                .font(.system(size: rowTitleSize))
                                .foregroundStyle(theme.foreground)
                            SettingsChoice(
                                title: l("Look Scope", table: "Settings"),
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
                        Button(action: export) {
                            InsetRow(title: l("Export Your Closet", table: "Settings")) {
                                HStack(spacing: 6) {
                                    Text(l("ZIP · \(items.count) item", table: "Settings"))
                                        .font(.system(size: valueSize))
                                        .foregroundStyle(theme.foregroundSecondary)
                                    Image(systemName: "square.and.arrow.down")
                                        .font(.system(size: exportGlyphSize))
                                        .foregroundStyle(theme.foregroundTertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Button { isChoosingArchive = true } label: {
                            InsetRow(title: l("Import Your Closet", table: "Settings")) {
                                HStack(spacing: 6) {
                                    Text(l("ZIP", table: "Settings"))
                                        .font(.system(size: valueSize))
                                        .foregroundStyle(theme.foregroundSecondary)
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: exportGlyphSize))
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
                            "Photos, garments and history stay on this iPhone. No account, no server. Export writes a ZIP with every garment photo plus a JSON index, and shares it wherever you choose; importing one adds those garments without replacing or deleting anything. Only your rounded coordinates leave the device, to read the weather.",
                            table: "Settings"
                        )
                    )
                    .font(.system(size: footnoteSize))
                    .lineSpacing(2)
                    .foregroundStyle(theme.foregroundTertiary)
                    .padding(.horizontal, 36)
                    .padding(.top, 22)
                }

                #if DEBUG
                // A developer tool, in a Debug build alone. It is here rather
                // than in its own screen because it is a reading of the app's
                // own classifier, and Settings is where the app already
                // reports on itself.
                VStack(spacing: 0) {
                    SectionCaption(text: l("Diagnostics", table: "Diagnostics"), symbol: "speedometer")
                    InsetCard {
                        Button { isShowingBenchmark = true } label: {
                            InsetRow(title: l("Classifier Benchmark", table: "Diagnostics"), showsDivider: false) {
                                HStack(spacing: 6) {
                                    Text(l("Debug", table: "Diagnostics"))
                                        .font(.system(size: valueSize))
                                        .foregroundStyle(theme.foregroundSecondary)
                                    Image(systemName: "chart.bar.doc.horizontal")
                                        .font(.system(size: exportGlyphSize))
                                        .foregroundStyle(theme.foregroundTertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)
                    SectionFootnote(
                        text: l(
                            "Scores the classifier on the 39 demo garments, against the catalogue's own labels.",
                            table: "Diagnostics"
                        )
                    )
                }
                #endif
            }
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .sheet(item: $exported) { archive in
            ShareSheet(items: [archive.url])
                .presentationDetents([.medium, .large])
        }
        .fileImporter(
            isPresented: $isChoosingArchive,
            allowedContentTypes: [.zip],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                importCloset(from: url)
            case .failure:
                // The picker's own failure is a report from Files, not
                // something to pass on to the wearer in another language.
                app.showToast(
                    .error,
                    l("Import failed", table: "Settings"),
                    l("Fit Check couldn't import that archive. Try again.", table: "Settings")
                )
            }
        }
    }

    // MARK: Pieces

    private var sensitivityTitle: some View {
        Text(l("Cold Sensitivity", table: "Settings"))
            .font(.system(size: rowTitleSize))
            .foregroundStyle(theme.foreground)
    }

    private var sensitivityValue: some View {
        Text(settings.sensitivityLabel(l))
            .font(.system(size: valueSize))
            .foregroundStyle(theme.foregroundSecondary)
    }

    /// One word of the cold-to-hot scale under the slider.
    private func scaleWord(_ text: String) -> some View {
        Text(text)
            .font(.system(size: scaleSize))
            .foregroundStyle(theme.foregroundTertiary)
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

    /// Reads a chosen archive in, on the wearer's own closet.
    ///
    /// The snapshot of what already exists is taken here, on the main actor,
    /// because it is the only place the models live; everything after it — the
    /// file read, the unzip, the mapping — runs off the main actor, and only
    /// the insert comes back.
    private func importCloset(from url: URL) {
        app.showToast(
            .info,
            l("Reading your closet…", table: "Settings"),
            l("Checking the archive", table: "Settings")
        )
        let existing = items.map { ClosetGarmentKey(name: $0.name, category: $0.category) }

        Task {
            do {
                let plan = try await Task.detached(priority: .userInitiated) {
                    try Self.plan(for: url, existing: existing)
                }.value
                let summary = try ClosetImporter.apply(plan, to: context)
                app.showToast(
                    .success,
                    l("Closet imported", table: "Settings"),
                    summaryLabel(summary)
                )
            } catch let error as ClosetImportError {
                app.showToast(
                    .error,
                    l("Import failed", table: "Settings"),
                    error.message(l)
                )
            } catch {
                // Only the store's own save can land here: the archive's
                // failures are all `ClosetImportError`.
                app.showToast(
                    .error,
                    l("Import failed", table: "Settings"),
                    l("Fit Check couldn't import that archive. Try again.", table: "Settings")
                )
            }
        }
    }

    /// The file picker hands out a URL that only answers while the access it
    /// grants is held, so the read happens inside it.
    private nonisolated static func plan(for url: URL, existing: [ClosetGarmentKey]) throws -> ClosetImportPlan {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ClosetImportError.unreadableArchive
        }
        return try ClosetImporter.plan(archive: data, existing: existing)
    }

    /// "3 added · 1 duplicates · 0 invalid" — the numbers, in the catalog's
    /// words. Nouns stay uninflected because three counts share the line and
    /// only one of them can drive a plural rule.
    private func summaryLabel(_ summary: ClosetImportSummary) -> String {
        l(
            "\(summary.imported) added · \(summary.skippedDuplicates) duplicates · \(summary.skippedInvalid) invalid",
            table: "Settings"
        )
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

/// How an "Appearance"-sized choice is offered to the reader.
///
/// A segmented control draws every option on one line and truncates whatever
/// does not fit — at AX5 "Informale", "Casual curato" and "Formale" become
/// "In…", "Ca…" and "Fo…". Past the accessibility sizes the same choice is
/// offered as the menu the Language row already uses: the selected word in
/// full, the rest in a list set at the reader's size. Below that the system
/// control is untouched, so the default render does not move.
private struct SettingsChoice<Value: Hashable>: View {
    let title: String
    let options: [(value: Value, label: String)]
    @Binding var selection: Value

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { option in
                    Text(option.label).tag(option.value)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityLabel(Text(verbatim: title))
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            SegmentedControl(options: options, selection: $selection)
                // The control hides its own label and draws only the options:
                // without this, VoiceOver reads three buttons and never says
                // what they choose.
                .accessibilityLabel(Text(verbatim: title))
        }
    }
}

/// A finished export, identifiable so it can drive `sheet(item:)`.
private struct ExportedArchive: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The system share sheet. `ShareLink` needs the file before the tap; this
/// presents one for a file that only exists once the work finishes.
///
/// Shared with the Debug-only classifier benchmark, which writes its CSV the
/// same way the closet export writes its zip.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
