import SwiftUI

struct SampleView: View {
    let base: CGFloat

    var body: some View {
        Text("Fit Check")
            .font(.system(size: base * 0.62, weight: .light))
    }
}
