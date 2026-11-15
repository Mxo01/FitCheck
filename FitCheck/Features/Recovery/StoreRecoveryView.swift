import SwiftUI

/// The screen Fit Check shows when its closet file cannot be read.
///
/// There is no way into the app from here. An empty closet would look like the
/// wardrobe had been deleted, and the data is still on disk; a person needs to
/// know that before choosing. The one action replaces the file, so it asks
/// first and does nothing until the confirmation comes back.
struct StoreRecoveryView: View {
    let opener: StoreOpener

    /// The app's own appearance choice, read here too: this screen replaces the
    /// whole app, and ignoring a deliberate Light or Dark setting would make the
    /// failure look like a different app.
    @State private var settings = UserSettings(defaults: .forCurrentRun)
    @Environment(\.colorScheme) private var colorScheme
    @State private var isConfirming = false

    // The sizes this screen is drawn at today, declared as metrics with the
    // style each belongs to: the default render does not move, and the three
    // sentences grow with the wearer's setting from there.

    /// 34pt, the warning glyph: largeTitle, the scale the headline is set at.
    @ScaledMetric(relativeTo: .largeTitle) private var glyphSize: CGFloat = 34
    /// The 56pt slot the glyph was centred in. A floor now: the glyph itself is
    /// taller than it at AX5, and a fixed height cut the symbol in half.
    @ScaledMetric(relativeTo: .largeTitle) private var glyphSlot: CGFloat = 56
    /// 19pt, the headline: title3.
    @ScaledMetric(relativeTo: .title3) private var headlineSize: CGFloat = 19
    /// 14pt, the explanation: footnote.
    @ScaledMetric(relativeTo: .footnote) private var sentenceSize: CGFloat = 14
    /// 13pt, the cost of the action above the button: footnote.
    @ScaledMetric(relativeTo: .footnote) private var footnoteSize: CGFloat = 13
    /// 17pt, the button's title: body, which is what the system button pads
    /// around.
    @ScaledMetric(relativeTo: .body) private var buttonLabelSize: CGFloat = 17

    // The scene has no container yet, so nothing above this view installs the
    // theme. Deriving it from the resolved scheme keeps the screen the same
    // ground and palette as the app it stands in for.
    private var theme: Theme {
        Theme(colorScheme: settings.appearance.colorScheme ?? colorScheme)
    }

    /// The language the screen speaks.
    ///
    /// Derived here for the same reason as `theme`: this view replaces the
    /// whole app, and the root that installs `\.localization` never runs. The
    /// resolution is the root's, minus the model probe — nothing on this
    /// screen asks the model anything, and the probe would cost a framework
    /// query on the one launch that is already going wrong.
    private var l: Localization {
        Localization(
            code: LanguageResolution.code(
                override: settings.language,
                preferred: Locale.preferredLanguages,
                shipped: LanguageResolution.shipped
            ),
            modelLanguage: LanguageResolution.fallback
        )
    }

    var body: some View {
        VStack(spacing: 14) {
            // Three sentences at AX5 are taller than a phone, so the copy
            // scrolls rather than clipping, and the one action stays pinned
            // under it. `basedOnSize` is what leaves the default setting as it
            // was: copy that already fits neither bounces nor shows an
            // indicator.
            ScrollView(.vertical) {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: glyphSize, weight: .light))
                        .foregroundStyle(theme.foregroundTertiary)
                        .frame(minHeight: glyphSlot)

                    VStack(spacing: 6) {
                        Text(l("Fit Check can't open your closet.", table: "Recovery"))
                            .font(.system(size: headlineSize, weight: .semibold))
                            .foregroundStyle(theme.foreground)
                            .multilineTextAlignment(.center)
                            // Wraps to whatever the sentence needs: the widths
                            // around it are widths, never heights.
                            .fixedSize(horizontal: false, vertical: true)
                        Text(l("The closet file on this iPhone can't be read: it was written by a different version of Fit Check, or it is damaged. Its garments and outfits are unavailable.", table: "Recovery"))
                            .font(.system(size: sentenceSize))
                            .lineSpacing(2)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(theme.foregroundSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Named before the button rather than inside the
                    // confirmation: what the action costs is the reason to read
                    // it twice.
                    Text(l("Starting over replaces that file. The garments and outfits saved in it can't be recovered.", table: "Recovery"))
                        .font(.system(size: footnoteSize))
                        .lineSpacing(2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.foregroundTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 44)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Fills the space the spacer used to, which is what keeps the copy
            // at the top and the action at the bottom without a flexible sibling
            // to divide the room with.
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // A system prominent button tinted red: the design system's accent
            // button is the *safe* primary action everywhere else, and this is
            // the only place in the app where the primary action destroys data.
            Button {
                isConfirming = true
            } label: {
                Text(l("Start over", table: "Recovery"))
                    .font(.system(size: buttonLabelSize, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Theme.red)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.background.ignoresSafeArea())
        .environment(\.theme, theme)
        .environment(\.localization, l)
        .environment(\.locale, l.locale)
        .preferredColorScheme(settings.appearance.colorScheme)
        .alert(l("Start over?", table: "Recovery"), isPresented: $isConfirming) {
            Button(l("Start over", table: "Recovery"), role: .destructive) {
                opener.startOver()
            }
            Button(l("Cancel", table: "Recovery"), role: .cancel) {}
        } message: {
            Text(l("The closet and outfits in that file are deleted permanently. This can't be undone.", table: "Recovery"))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("store-recovery")
    }
}
