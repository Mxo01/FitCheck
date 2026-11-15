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
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(theme.foregroundTertiary)
                    .frame(height: 56)

                VStack(spacing: 6) {
                    Text(l("Fit Check can't open your closet.", table: "Recovery"))
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                        .multilineTextAlignment(.center)
                    Text(l("The closet file on this iPhone can't be read: it was written by a different version of Fit Check, or it is damaged. Its garments and outfits are unavailable.", table: "Recovery"))
                        .font(.system(size: 14))
                        .lineSpacing(2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.foregroundSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Named before the button rather than inside the confirmation:
                // what the action costs is the reason to read it twice.
                Text(l("Starting over replaces that file. The garments and outfits saved in it can't be recovered.", table: "Recovery"))
                    .font(.system(size: 13))
                    .lineSpacing(2)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(theme.foregroundTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 44)
            .frame(maxWidth: .infinity)

            Spacer(minLength: 16)

            // A system prominent button tinted red: the design system's accent
            // button is the *safe* primary action everywhere else, and this is
            // the only place in the app where the primary action destroys data.
            Button {
                isConfirming = true
            } label: {
                Text(l("Start over", table: "Recovery"))
                    .font(.system(size: 17, weight: .semibold))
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
