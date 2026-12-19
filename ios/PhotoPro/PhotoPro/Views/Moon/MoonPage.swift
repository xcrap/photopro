import SwiftUI

struct MoonPage: View {
    @State private var selectedTab = 0

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.spacingLG) {
                DateNavigator()
                SectionPicker(titles: ["Overview", "Opportunities", "Full moons", "Eclipses", "Special"], selection: $selectedTab, accent: Theme.moonAccent)
                switch selectedTab {
                case 1: MoonOpportunitiesTab()
                case 2: MoonFullMoonsTab()
                case 3: EclipsesTab(category: .lunar)
                case 4: MoonSpecialTab()
                default: MoonCurrentTab()
                }
            }
            .padding(.horizontal, Theme.spacingLG)
            .padding(.bottom, Theme.spacingXL)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Moon")
        .toolbarTitleDisplayMode(.inline)
        .planningSubtitle()
        .mapDestinations()
        .toolbar {
            NavigationLink {
                MapPlannerPage(initialBody: .moon)
            } label: {
                Label("Plan on map", systemImage: "map")
            }
        }
    }
}
