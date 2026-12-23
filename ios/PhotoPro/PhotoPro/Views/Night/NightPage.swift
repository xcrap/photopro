import SwiftUI

struct NightPage: View {
    enum Section: Int {
        case milkyWay, meteors, comets
    }

    @Binding var section: Section

    var body: some View {
        let selection = Binding { section.rawValue } set: { section = Section(rawValue: $0) ?? .milkyWay }
        SkyPage(title: "Night", sections: ["Milky Way", "Meteors", "Comets"], mapBody: .moon, selection: selection) {
            switch section {
            case .milkyWay: NightMilkyWayTab()
            case .meteors: NightMeteorsTab()
            case .comets: NightCometsTab()
            }
        }
    }
}
