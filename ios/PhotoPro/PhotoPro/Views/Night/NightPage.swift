import SwiftUI

struct NightPage: View {
    @State private var selectedTab = 0

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.spacingLG) {
                DateNavigator()
                SectionPicker(titles: ["Meteors", "Comets"], selection: $selectedTab, accent: Theme.primary)
                switch selectedTab {
                case 1: NightCometsTab()
                default: NightMeteorsTab()
                }
            }
            .padding(.horizontal, Theme.spacingLG)
            .padding(.bottom, Theme.spacingXL)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Night sky")
        .toolbarTitleDisplayMode(.inline)
        .planningSubtitle()
    }
}
