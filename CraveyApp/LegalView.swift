import SwiftUI

struct LegalView: View {
    var body: some View {
        ScrollView {
            Image("LegalNotice")
                .resizable()
                .scaledToFit()
                .accessibilityLabel("Vote Bryan O'Quinn, Probate and Magistrate Judge")
                .padding(16)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Legal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FieldColor.navy, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
