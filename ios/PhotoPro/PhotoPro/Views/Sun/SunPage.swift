import SwiftUI

struct SunPage: View {
    @State private var selectedTab = 0

    var body: some View {
        SkyPage(title: "Sun", sections: ["Overview", "Eclipses"], selection: $selectedTab) {
            switch selectedTab {
            case 1: EclipsesTab(category: .solar)
            default: SunCurrentTab()
            }
        }
    }
}
