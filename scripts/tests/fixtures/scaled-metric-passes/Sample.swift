import SwiftUI

struct SampleView: View {
    @ScaledMetric(relativeTo: .body) private var labelSize: CGFloat = 17

    var body: some View {
        Text("Fit Check")
            .font(.system(size: labelSize, weight: .semibold))
            .font(.system(size: self.labelSize * 0.9))
    }
}
