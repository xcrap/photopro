import SwiftUI

struct NightPage: View {
    @State private var selectedTab = 0

    var body: some View {
        SkyPage(title: "Night", sections: ["Meteors", "Comets"], mapBody: .moon, selection: $selectedTab) {
            switch selectedTab {
            case 1: NightCometsTab()
            default: NightMeteorsTab()
            }
        }
    }
}
