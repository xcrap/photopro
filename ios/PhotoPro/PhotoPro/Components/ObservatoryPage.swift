import SwiftUI

extension EnvironmentValues {
    @Entry var compactPhone = false
}

extension View {
    func observatoryPage(_ title: String, mapBody: MapPlannerPage.Bodies = .sun) -> some View {
        modifier(ObservatoryPage(title: title, mapBody: mapBody))
    }
}

private struct ObservatoryPage: ViewModifier {
    let title: String
    let mapBody: MapPlannerPage.Bodies
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan
    private var stores = AppStores()

    init(title: String, mapBody: MapPlannerPage.Bodies) {
        self.title = title
        self.mapBody = mapBody
    }

    func body(content: Content) -> some View {
        let zone = location.timeZone
        let date = plan.date(in: zone)
        let abbreviation = Formatting.timeZoneAbbreviation(zone, at: date)
        let isHome = title == "Home"
        content
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.background)
            .navigationTitle(title)
            .navigationSubtitle("\(location.displayName)  ·  \(abbreviation)")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        SettingsPage().environment(stores)
                    } label: {
                        Label(isHome ? "Settings" : "Change location", systemImage: isHome ? "gearshape" : "location")
                    }
                    .accessibilityValue("\(location.displayName), \(location.statusDescription), \(abbreviation)")
                    .accessibilityIdentifier("locationSettings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: PlannerMap(body: mapBody)) {
                        Label("Plan on map", systemImage: "map")
                    }
                    .accessibilityIdentifier("planOnMap")
                }
            }
            .mapDestinations()
    }
}

/// Keeps date controls and secondary navigation aligned across the three sky tabs.
struct SkyPage<Content: View>: View {
    let title: String
    let sections: [String]
    var mapBody: MapPlannerPage.Bodies = .sun
    @Binding var selection: Int
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DateNavigator()
                    .padding(.bottom, 10)
                SectionPicker(titles: sections, selection: $selection)
                    .padding(.bottom, Theme.spacingXL)
                content()
            }
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, Theme.spacingXL)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .observatoryPage(title, mapBody: mapBody)
    }
}

struct ObservatoryHeading: View {
    let title: String
    let aside: String
    @Environment(\.compactPhone) private var compact
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, aside: String = "") {
        self.title = title
        self.aside = aside
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingXS))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.spacingSM))
        layout {
            Text(title)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            if !aside.isEmpty {
                Text(aside).font(.subheadline).foregroundStyle(Theme.mutedForeground)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, compact ? 13 : 22)
        .padding(.bottom, compact ? 7 : 12)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
