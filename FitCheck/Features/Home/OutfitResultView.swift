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
        if app.missingCategories.count == 1 {
            return "Your closet has nothing in \(app.missingCategories[0].label.lowercased()), so there is no complete outfit to build for \(temperature)."
        }
        return "Your closet is missing whole categories, so there is no complete outfit to build for \(temperature)."
    }

    private var addTitle: String {
        app.missingCategories.count == 1
            ? "Add \(app.missingCategories[0].label.lowercased())"
            : "Add a garment"
    }

    private func showPartial() {
        guard let snapshot = weather.snapshot else { return }
        let ids = OutfitGenerator.partial(
            .init(
                garments: items.map(GarmentSnapshot.init),
                weather: snapshot,
                occasion: nil,
                coldSensitivity: settings.coldSensitivity,
                preferredStyle: settings.preferredStyle.rawValue
            )
        )
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.persistentModelID, $0) })
        let picks = ids.compactMap { byID[$0] }

        guard !picks.isEmpty else {
            app.showToast(.info, "Closet is empty", "Add a garment to get started")
            return
        }

        let missing = app.missingCategories.map { $0.label.lowercased() }
            .joined(separator: " or ")
        withAnimation(.snappy) {
            app.currentOutfit = picks
            app.aiReason = "Partial look: your closet has no \(missing), so this covers what it can."
            app.homeState = .outfit
        }
    }
}
