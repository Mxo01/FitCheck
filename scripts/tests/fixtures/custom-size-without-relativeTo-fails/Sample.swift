import SwiftUI

enum SampleFonts {
    static let label = Font.custom("AvenirNext-DemiBold", size: 17)
}

struct SampleView: View {
    var body: some View {
        Text("Fit Check")
            .font(.custom("AvenirNext-Regular", size: 15))
    }
}
