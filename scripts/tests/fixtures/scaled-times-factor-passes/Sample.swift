import SwiftUI

struct SampleView: View {
    @ScaledMetric(relativeTo: .body) private var labelSize: CGFloat = 17

    var body: some View {
        Text("Fit Check")
            .font(.system(labelSize * 0.9))
            .font(.system(size: self.labelSize * 1.2, weight: .semibold))
    }
}
