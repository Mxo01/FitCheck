import SwiftUI

/// The system slider, tinted to the app's accent, that settles onto three
/// labelled positions when the finger lifts.
///
/// Wraps `Slider` rather than drawing a track and thumb: the system control
/// already carries the iOS 26 capsule thumb and its Liquid Glass treatment.
///
/// `Slider(value:in:step:)` quantises *during* the drag, so the thumb jumps
/// between stops instead of following the finger. Tracking a continuous draft
/// and committing the snapped value on release keeps the drag analogue and the
/// result discrete.
struct SnappingSlider: View {
    @Binding var value: Int

    /// The positions the thumb settles on.
    var stops: [Int] = [0, 50, 100]

    /// What the slider adjusts, taken from the caller's own catalog.
    ///
    /// The control knows it is a slider, not what it sets, so the words come
    /// from whoever places it — the same way `AccentButton` takes its title.
    /// Without it VoiceOver announces an unnamed adjustable control between
    /// two labelled headings.
    var label: String?

    @Environment(\.theme) private var theme

    /// What the slider actually shows. Kept separate from `value` so the drag
    /// isn't fighting a binding that snaps underneath it — writing the snapped
    /// number straight back mid-gesture made the thumb stick and jitter.
    @State private var draft: Double?
    /// Tracked from the slider itself. Inferring it from `draft != value`
    /// read every external change as a drag in progress — the draft still
    /// held the old value — so a reset never moved the thumb.
    @State private var isDragging = false

    var body: some View {
        // The row survives at AX5 because a slider is the whole row: the thumb
        // travels along the full width and the track keeps the height the
        // system gives it, so nothing has to wrap or stack.
        if let label {
            slider.accessibilityLabel(Text(verbatim: label))
        } else {
            slider
        }
    }

    private var slider: some View {
        Slider(
            value: Binding(
                get: { draft ?? Double(value) },
                set: { draft = $0 }
            ),
            in: 0...100,
            onEditingChanged: { isEditing in
                isDragging = isEditing
                if isEditing {
                    draft = Double(value)
                } else {
                    let landed = nearestStop(to: Int((draft ?? Double(value)).rounded()))
                    value = landed
                    withAnimation(.snappy(duration: 0.22)) { draft = Double(landed) }
                }
            }
        )
        .tint(theme.accent)
        .onChange(of: value) { _, new in
            // An external change (a reset, a restored preference) has to move
            // the thumb too, but never mid-drag.
            if draft != nil, !isDragging { draft = Double(new) }
        }
    }

    private func nearestStop(to value: Int) -> Int {
        stops.min { abs($0 - value) < abs($1 - value) } ?? value
    }
}
