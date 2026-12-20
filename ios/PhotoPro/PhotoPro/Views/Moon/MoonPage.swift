import SwiftUI

struct MoonPage: View {
    @State private var selectedTab = 0

    var body: some View {
        SkyPage(title: "Moon", sections: ["Overview", "Opportunities", "Full moons", "Eclipses", "Special"], mapBody: .moon, selection: $selectedTab) {
            switch selectedTab {
            case 1: MoonOpportunitiesTab()
            case 2: MoonFullMoonsTab()
            case 3: EclipsesTab(category: .lunar)
            case 4: MoonSpecialTab()
            default: MoonCurrentTab()
            }
        }
    }
}
