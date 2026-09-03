import SwiftUI
import SwiftData

/// The generated look: collage, the model's one-line rationale, and the two
/// actions — skip to another look, or save this one.
struct OutfitResultView: View {
    let onRegenerate: () -> Void

    @Environment(AppState.self) private var app
    @Environment(WeatherService.self) private var weather
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context

    var body: some View {
        VStack(spacing: 12) {
            OutfitCollage(items: app.currentOutfit)

            reasonCard

            Spacer(minLength: 16)

            // Skip, not "Worn Today": moving on shouldn't cost a claim about
            // what you actually wore.
            HStack(spacing: 10) {
                AccentButton(title: "Skip", systemImage: "arrow.clockwise", action: onRegenerate)

                Button(action: toggleSaved) {
                    Image(systemName: app.savedOutfitID == nil ? "heart" : "heart.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(Theme.pink)
                        .frame(width: Theme.controlHeight, height: Theme.controlHeight)
                        .contentShape(.circle)
                }
                // Same reasoning as `GlassButton`: the effect goes on a plain
                // button so the circle is exactly as wide as the row is tall,
                // instead of whatever the glass style pads to.
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(app.savedOutfitID == nil ? "Save outfit" : "Remove from saved outfits")
            }
        }
    }

    /// The Apple Intelligence rationale, rimmed in the same gradient as the
    /// generate affordance so the provenance is unmistakable.
    private var reasonCard: some View {
        HStack(alignment: .top, spacing: 11) {
            SparkleMark(size: 18)

            VStack(alignment: .leading, spacing: 3) {
                Text("APPLE INTELLIGENCE")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(theme.foregroundTertiary)
                Text(app.aiReason)
                    .font(.system(size: 14.5))
                    .lineSpacing(2)
                    .foregroundStyle(theme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 20.5))
        .modifier(AIGlowModifier(cornerRadius: 22))
    }

    // MARK: Actions

    private func toggleSaved() {
        if let savedID = app.savedOutfitID {
            let descriptor = FetchDescriptor<Outfit>()
            if let existing = try? context.fetch(descriptor).first(where: { $0.persistentModelID == savedID }) {
                context.delete(existing)
                try? context.save()
            }
            app.savedOutfitID = nil
            app.showToast(.info, "Removed from saved outfits", "You can save it again any time")
            return
        }

        let outfit = Outfit(
            name: "Today's Look",
            weatherSummary: weather.snapshot?.summary ?? "",
            items: app.currentOutfit
        )
        context.insert(outfit)
        try? context.save()

        app.savedOutfitID = outfit.persistentModelID
        app.showToast(.success, "Outfit saved", "Find it in the Outfits tab")
    }
}

// MARK: - No match

/// The closet is missing whole essential categories, so no complete look can
/// be built. Offers to add the missing kind, or to show what does fit.
struct NoMatchView: View {
    let onRegenerate: () -> Void

    @Environment(AppState.self) private var app
    @Environment(UserSettings.self) private var settings
    @Environment(WeatherService.self) private var weather
    @Environment(\.theme) private var theme

    @Query private var items: [ClothingItem]

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 14) {
                HangerIcon()

                VStack(spacing: 6) {
                    Text("No full look for today")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                    Text(reason)
                        .font(.system(size: 14))
                        .lineSpacing(2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.foregroundSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 6) {
                    ForEach(app.missingCategories) { category in
                        Text("No \(category.label.lowercased())")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.foregroundSecondary)
                            .padding(.horizontal, 11)
                            .frame(height: 26)
                            .background(theme.fill, in: .rect(cornerRadius: 8))
                    }
                }
            }
            // No card around it. A glass panel frames *content* — a look, a
            // reading — and there is none here: boxing an empty state gives
            // the absence a shape and makes it read as a thing that failed to
            // load.
            .padding(.horizontal, 30)
            .padding(.vertical, 44)
            .frame(maxWidth: .infinity)

            Spacer(minLength: 16)

            VStack(spacing: 10) {
                AccentButton(title: addTitle, systemImage: "plus") {
                    app.addFlow = .camera
                }
                GlassButton(title: "Show a partial look", action: showPartial)
            }
        }
    }

    private var reason: String {
        let temperature = weather.snapshot.map { "\(Int($0.temperature.rounded()))°C" } ?? "today"
        switch app.missingCategories.count {
        case 0:
            // The model declined to complete the look without naming a gap.
            return "There is no complete outfit to build from this closet for \(temperature)."
        case 1:
            return "Your closet has nothing in \(app.missingCategories[0].label.lowercased()), so there is no complete outfit to build for \(temperature)."
        default:
            return "Your closet is missing whole categories, so there is no complete outfit to build for \(temperature)."
        }
    }

    private var addTitle: String {
        app.missingCategories.count == 1
            ? "Add \(app.missingCategories[0].label.lowercased())"
            : "Add a garment"
    }

    /// The model already handed back what it would wear despite the gap, so
    /// this costs no second request — and asking again would just spend a few
    /// seconds arriving at the same answer.
    private func showPartial() {
        let picks = app.partialOutfit

        guard !picks.isEmpty else {
            app.showToast(.info, "Nothing to show yet", "Add a garment to get started")
            return
        }

        let missing = app.missingCategories.map { $0.label.lowercased() }
            .joined(separator: " or ")
        withAnimation(.snappy) {
            app.currentOutfit = picks
            app.aiReason = missing.isEmpty
                ? "Partial look: this covers what your closet can."
                : "Partial look: your closet has no \(missing), so this covers what it can."
            app.homeState = .outfit
        }
    }
}

// MARK: - Apple Intelligence unavailable

/// Fit Check builds every look with the on-device model, so when that model
/// can't be reached there is nothing to fall back to. This says which of the
/// three reasons it is, and offers a retry only where one could succeed.
struct AIUnavailableView: View {
    let onRetry: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme

    private var reason: ModelUnavailability {
        app.modelUnavailability ?? .modelNotReady
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(theme.foregroundTertiary)
                    .frame(height: 56)

                VStack(spacing: 6) {
                    Text(reason.title)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                        .multilineTextAlignment(.center)
                    Text(reason.message)
                        .font(.system(size: 14))
                        .lineSpacing(2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.foregroundSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Same reasoning as NoMatchView: no card. A glass panel frames
            // content, and an unavailable model is an absence.
            .padding(.horizontal, 30)
            .padding(.vertical, 44)
            .frame(maxWidth: .infinity)
            // UI tests key off this rather than the copy: whether a simulator
            // can reach the model is not something a test can control, so the
            // generate tests skip on it instead of failing.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("ai-unavailable")

            Spacer(minLength: 16)

            // An ineligible device will never succeed, so it gets no button
            // that promises otherwise — only a way back to the closet.
            VStack(spacing: 10) {
                if reason.isRetryable {
                    AccentButton(title: "Try again", systemImage: "arrow.clockwise", action: onRetry)
                }
                GlassButton(title: "Open your closet") {
                    app.reset()
                    app.tab = .closet
                }
            }
        }
    }
}
