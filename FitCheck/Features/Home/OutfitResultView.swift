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
    @Environment(\.localization) private var l

    /// The pair takes the scaled control height, so the heart's circle stays
    /// exactly as tall as the accent button beside it at every text size.
    @ScaledControlHeight private var controlHeight
    /// 19pt at the default setting — the glyph, not the words, so it scales
    /// with the circle it sits in.
    @ScaledMetric(relativeTo: .body) private var heartSize: CGFloat = 19
    /// 11pt at the default setting, caption's own size.
    @ScaledMetric(relativeTo: .caption) private var provenanceSize: CGFloat = 11
    /// 15.5pt at the default setting, between subheadline's 15 and body's 17;
    /// the nearer carries the scaling.
    @ScaledMetric(relativeTo: .subheadline) private var titleSize: CGFloat = 15.5
    /// 14.5pt at the default setting, the same nearer-to-subheadline size.
    @ScaledMetric(relativeTo: .subheadline) private var reasonSize: CGFloat = 14.5

    var body: some View {
        VStack(spacing: 12) {
            OutfitCollage(items: app.currentOutfit)

            reasonCard

            Spacer(minLength: 16)

            // Skip, not "Worn Today": moving on shouldn't cost a claim about
            // what you actually wore.
            HStack(spacing: 10) {
                AccentButton(title: l("Skip", table: "Home"), systemImage: "arrow.clockwise", action: onRegenerate)
                    // The title is the word "Skip", which leaves the question
                    // of what is being skipped. The hint answers it without
                    // lengthening the button at the accessibility sizes.
                    .accessibilityHint(l("Shows a different look", table: "Home"))

                Button(action: toggleSaved) {
                    Image(systemName: app.savedOutfitID == nil ? "heart" : "heart.fill")
                        .font(.system(size: heartSize))
                        .foregroundStyle(Theme.pink)
                        .frame(width: controlHeight, height: controlHeight)
                        .contentShape(.circle)
                }
                // Same reasoning as `GlassButton`: the effect goes on a plain
                // button so the circle is exactly as wide as the row is tall,
                // instead of whatever the glass style pads to.
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(
                    app.savedOutfitID == nil
                        ? l("Save outfit", table: "Home")
                        : l("Remove from saved outfits", table: "Home")
                )
            }

            // Under its own row rather than inside it: a third control between
            // Skip and the heart would squeeze both, and this one starts over
            // instead of continuing the look the row is about.
            NewFitCheckButton()
        }
    }

    /// The Apple Intelligence rationale, rimmed in the same gradient as the
    /// generate affordance so the provenance is unmistakable.
    private var reasonCard: some View {
        HStack(alignment: .top, spacing: 11) {
            SparkleMark(size: 18)

            VStack(alignment: .leading, spacing: 3) {
                Text(l("APPLE INTELLIGENCE", table: "Home"))
                    .font(.system(size: provenanceSize, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(theme.foregroundTertiary)
                if !app.lookTitle.isEmpty {
                    Text(app.lookTitle)
                        .font(.system(size: titleSize, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(app.aiReason)
                    .font(.system(size: reasonSize))
                    .lineSpacing(2)
                    .foregroundStyle(theme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                ModelLanguageNotice()
                    .padding(.top, 3)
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
            app.showToast(
                .info,
                l("Already in your saved outfits", table: "Home"),
                l("This look is saved — find it in Outfits", table: "Home")
            )
            return
        }

        // An outfit row holding no garments is not a look, so there is nothing
        // to file.
        guard let outfit = OutfitLibrary.save(
            items,
            // A saved look's name outlives this screen, so it is written in the
            // language that was on screen when it was saved.
            name: app.lookTitle.isEmpty ? l("Today's Look", table: "Home") : app.lookTitle,
            weatherSummary: weather.snapshot?.summary ?? "",
            in: context
        ) else {
            app.showToast(
                .info,
                l("Nothing to save yet", table: "Home"),
                l("Style a look first", table: "Home")
            )
            return
        }

        app.savedOutfitID = outfit.persistentModelID
        app.showToast(
            .success,
            l("Outfit saved", table: "Home"),
            l("Find it in the Outfits tab", table: "Home")
        )
    }

    /// Unsaving is the same promise as deleting a garment, so it asks the same
    /// way. The alert outlives this body, so only the id and the context are
    /// captured — never the model.
    private func askToUnsave(_ savedID: PersistentIdentifier) {
        // Read the context and the state *now*: a closure reaching back through
        // a captured `self` later gets a stale environment.
        let context = self.context
        let app = self.app
        // The name is quoted the way each language quotes it, so the sentence
        // is one key with the title as its subject rather than two fragments
        // glued together.
        let message = app.lookTitle.isEmpty
            ? l("This look will be removed from your saved outfits. The garments stay in your closet.", table: "Home")
            : l("“\(app.lookTitle)” will be removed from your saved outfits. The garments stay in your closet.", table: "Home")

        app.confirm(
            message: message,
            action: l("Remove Outfit", table: "Home")
        ) {
            // A row already gone says nothing: it was deleted from the Outfits
            // tab while this look was on screen, and claiming a removal that
            // had already happened would be a lie.
            if OutfitLibrary.remove(savedID, in: context) {
                app.showToast(
                    .success,
                    l("Removed from saved outfits", table: "Home"),
                    l("The garments stay in your closet", table: "Home")
                )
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
    @Environment(\.localization) private var l

    /// 19pt at the default setting, title3's own size.
    @ScaledMetric(relativeTo: .title3) private var headingSize: CGFloat = 19
    /// 14pt at the default setting, footnote's own size.
    @ScaledMetric(relativeTo: .footnote) private var bodySize: CGFloat = 14

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 14) {
                HangerIcon()

                VStack(spacing: 6) {
                    Text(l("No full look for today", table: "Home"))
                        .font(.system(size: headingSize, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                        .multilineTextAlignment(.center)
                    Text(app.aiReason)
                        .font(.system(size: bodySize))
                        .lineSpacing(2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.foregroundSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ModelLanguageNotice()
                        .padding(.top, 2)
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
                AccentButton(title: l("Add a garment", table: "Home"), systemImage: "plus") {
                    app.addFlow = .camera
                }
                GlassButton(title: l("Show a partial look", table: "Home"), action: showPartial)
                NewFitCheckButton()
            }
        }
    }

    /// The model already handed back what it would wear despite the gap, so
    /// this costs no second request — and asking again would just spend a few
    /// seconds arriving at the same answer.
    private func showPartial() {
        let picks = app.partialOutfit

        guard !picks.isEmpty else {
            app.showToast(
                .info,
                l("Nothing to show yet", table: "Home"),
                l("Add a garment to get started", table: "Home")
            )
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
    @Environment(\.localization) private var l

    /// The sparkles mark is the state's whole illustration, so it grows with
    /// the heading under it rather than staying a 34pt stamp on a screen of
    /// 60pt words.
    @ScaledMetric(relativeTo: .largeTitle) private var illustrationSize: CGFloat = 34
    /// The band the illustration sits in, scaled from the same style so the
    /// mark never crowds the title below it.
    @ScaledMetric(relativeTo: .largeTitle) private var illustrationHeight: CGFloat = 56
    /// 19pt at the default setting, title3's own size.
    @ScaledMetric(relativeTo: .title3) private var headingSize: CGFloat = 19
    /// 14pt at the default setting, footnote's own size.
    @ScaledMetric(relativeTo: .footnote) private var bodySize: CGFloat = 14

    private var reason: ModelUnavailability {
        app.modelUnavailability ?? .modelNotReady
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.system(size: illustrationSize, weight: .light))
                    .foregroundStyle(theme.foregroundTertiary)
                    .frame(height: illustrationHeight)
                    .accessibilityHidden(true)

                VStack(spacing: 6) {
                    Text(reason.title(l))
                        .font(.system(size: headingSize, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                        .multilineTextAlignment(.center)
                    Text(reason.message(l))
                        .font(.system(size: bodySize))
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
            // that promises otherwise — only a way back to the closet. The new
            // check sits above it: leaving the tab is the more drastic of the
            // two ways out, so it goes last.
            VStack(spacing: 10) {
                if reason.isRetryable {
                    AccentButton(title: l("Try again", table: "Home"), systemImage: "arrow.clockwise", action: onRetry)
                }
                NewFitCheckButton()
                GlassButton(title: l("Open your closet", table: "Home")) {
                    app.reset()
                    app.tab = .closet
                }
            }
        }
    }
}

// MARK: - Answer language

/// One calm line for the case the interface is localised but the model is not:
/// Apple Intelligence's languages are the system's list, not the app's, and a
/// reply in English presented as if it were Italian would be a quiet lie.
private struct ModelLanguageNotice: View {
    @Environment(\.localization) private var l
    @Environment(\.theme) private var theme

    /// 12pt at the default setting, caption's own size.
    @ScaledMetric(relativeTo: .caption) private var noticeSize: CGFloat = 12

    var body: some View {
        if l.modelSpeaksAnotherLanguage {
            Text(l("The model can't write in this language yet, so the look is described in English.", table: "Home"))
                .font(.system(size: noticeSize))
                .lineSpacing(1)
                .foregroundStyle(theme.foregroundTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - New Fit Check

/// The way back to an empty composer, drawn in every state that has replaced
/// it: the loading card, the look, and the two dead ends.
///
/// One component rather than four buttons, because the four screens are making
/// the same promise — the same words, the same hint, the same clearing of the
/// request — and four copies would drift apart one state at a time.
struct NewFitCheckButton: View {
    @Environment(AppState.self) private var app
    @Environment(\.localization) private var l

    var body: some View {
        GlassButton(title: l("New Fit Check", table: "Home")) {
            // Clears the ask, the look, what the model said about itself and
            // any save mark, which is exactly what the empty composer needs.
            app.reset()
        }
        // Spelled out rather than left to the drawn words: the label is what
        // VoiceOver announces, and it must not change when the button is
        // reused under a different layout.
        .accessibilityLabel(l("New Fit Check", table: "Home"))
        // "New Fit Check" alone leaves open what happens to the look on screen.
        // The hint answers it without lengthening the button at the
        // accessibility sizes.
        .accessibilityHint(l("Clears this look and starts a new one", table: "Home"))
        // The label swings between English and Italian with the interface, so
        // tests find this by a name of its own — same reason as `weatherPill`.
        .accessibilityIdentifier("newFitCheck")
    }
}
