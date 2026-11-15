import SwiftUI

struct SampleView: View {
    var body: some View {
        Text("12:04")
            .font(.system(size: 12, design: .monospaced)) // dynamic-type-ok: monospaced digits inside a fixed-width countdown badge
    }
}
