import SwiftUI

struct SunPage: View {
    @State private var selectedTab = 0

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.spacingLG) {
                DateNavigator()
                SectionPicker(titles: ["Overview", "Eclipses"], selection: $selectedTab, accent: Theme.sunAccent)
                switch selectedTab {
                case 1: EclipsesTab(category: .solar)
                default: SunCurrentTab()
                }
            }
            .padding(.horizontal, Theme.spacingLG)
            .padding(.bottom, Theme.spacingXL)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Sun")
        .toolbarTitleDisplayMode(.inline)
        .planningSubtitle()
        .mapDestinations()
        .toolbar {
            NavigationLink {
                MapPlannerPage(initialBody: .sun)
            } label: {
                Label("Plan on map", systemImage: "map")
            }
        }
    }
}
