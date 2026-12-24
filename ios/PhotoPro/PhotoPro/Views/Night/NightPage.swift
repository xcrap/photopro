import SwiftUI

struct NightPage: View {
    enum Section: Int {
        case tonight, milkyWay, meteors, comets
    }

    @Binding var section: Section

    var body: some View {
        let selection = Binding { section.rawValue } set: { section = Section(rawValue: $0) ?? .tonight }
        SkyPage(title: "Night", sections: ["Tonight", "Milky Way", "Meteors", "Comets"], mapBody: .moon, selection: selection) {
            switch section {
            case .tonight: NightTonightTab { section = .meteors }
            case .milkyWay: NightMilkyWayTab()
            case .meteors: NightMeteorsTab()
            case .comets: NightCometsTab()
            }
        }
    }
}
