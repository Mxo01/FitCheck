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
                if !app.lookTitle.isEmpty {
                    Text(app.lookTitle)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                }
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
            askToUnsave(savedID)
            return
        }

        let items = app.currentOutfit
        // Saving twice is one save, so a look already in the store comes back
        // rather than gaining a second row.
        if let alreadySaved = OutfitLibrary.existing(matching: items, in: context) {
            app.savedOutfitID = alreadySaved.persistentModelID
            app.showToast(.info, "Already in your saved outfits", "This look is saved — find it in Outfits")
            return
        }

        // An outfit row holding no garments is not a look, so there is nothing
        // to file.
        guard let outfit = OutfitLibrary.save(
            items,
            name: app.lookTitle.isEmpty ? "Today's Look" : app.lookTitle,
            weatherSummary: weather.snapshot?.summary ?? "",
            in: context
        ) else {
            app.showToast(.info, "Nothing to save yet", "Style a look first")
            return
        }

        app.savedOutfitID = outfit.persistentModelID
        app.showToast(.success, "Outfit saved", "Find it in the Outfits tab")
    }

    /// Unsaving is the same promise as deleting a garment, so it asks the same
    /// way. The alert outlives this body, so only the id and the context are
    /// captured — never the model.
    private func askToUnsave(_ savedID: PersistentIdentifier) {
        // Read the context and the state *now*: a closure reaching back through
        // a captured `self` later gets a stale environment.
        let context = self.context
        let app = self.app
        let look = app.lookTitle.isEmpty ? "This look" : "“\(app.lookTitle)”"

        app.confirm(
            message: "\(look) will be removed from your saved outfits. The garments stay in your closet.",
            action: "Remove Outfit"
        ) {
            // A row already gone says nothing: it was deleted from the Outfits
            // tab while this look was on screen, and claiming a removal that
            // had already happened would be a lie.
            if OutfitLibrary.remove(savedID, in: context) {
                app.showToast(.success, "Removed from saved outfits", "The garments stay in your closet")
            }
            // Either way the heart is cleared: the look is not saved any more,
            // and saying otherwise would offer to unsave it again.
            app.savedOutfitID = nil
        }
    }
}

// MARK: - No match

/// The model judged that the closet can't fully dress the wearer for this.
/// Its own message says what is missing; the screen offers to add a garment,
/// or to show the incomplete look it chose anyway.
struct NoMatchView: View {
    let onRegenerate: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 14) {
                HangerIcon()

                VStack(spacing: 6) {
                    Text("No full look for today")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                    Text(app.aiReason)
                        .font(.system(size: 14))
                        .lineSpacing(2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.foregroundSecondary)
                        .fixedSize(horizontal: false, vertical: true)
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
                AccentButton(title: "Add a garment", systemImage: "plus") {
                    app.addFlow = .camera
                }
                GlassButton(title: "Show a partial look", action: showPartial)
            }
        }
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

        // The model's message already says what the look lacks, so it goes
        // along with the garments unchanged.
        withAnimation(.snappy) {
            app.currentOutfit = picks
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
