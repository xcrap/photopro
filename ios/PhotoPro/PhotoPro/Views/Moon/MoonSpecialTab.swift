import SwiftUI

struct MoonSpecialTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var locationStore
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let timeZone = locationStore.timeZone
        let events = SpecialEvents.findSpecialEvents(startDate: plan.moonsStart(in: timeZone), months: 24, timeZone: timeZone)

        if events.isEmpty {
            VStack(spacing: Theme.spacingSM) {
                Image(systemName: "sparkles")
                    .font(.largeTitle)
                    .foregroundStyle(Theme.mutedForeground.opacity(0.5))
                Text("No special events found")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 60)
        } else {
            LazyVStack(spacing: Theme.spacingLG) {
                ForEach(events) { event in
                    let passed = plan.isLive ? MoonInstant.passed(event.date, now: plan.now, format: settings.timeFormat, timeZone: timeZone) : nil
                    VStack(alignment: .leading, spacing: Theme.spacingMD) {
                        Text(passed.map { "\(event.type == .blackMoon ? "New" : "Full") at \($0)" }
                             ?? Formatting.formatDate(event.date, timeZone: timeZone))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                        Label(event.name, systemImage: iconFor(event.type))
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Text(event.description)
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                        NavigationLink(value: ShotMap(time: event.date, body: .moon)) {
                            Label("Plan on map", systemImage: "map").frame(minHeight: 44)
                        }
                    }
                    .surfaceCard(accent: colorFor(event.type))
                }
            }
        }
    }

    private func iconFor(_ type: SpecialEventType) -> String {
        switch type {
        case .supermoon: return "moon.stars.fill"
        case .blueMoon: return "moon.fill"
        case .microMoon: return "moon"
        case .blackMoon: return "moon.circle"
        }
    }

    private func colorFor(_ type: SpecialEventType) -> Color {
        switch type {
        case .supermoon: return Theme.sunAccent
        case .blueMoon: return Theme.blueMoonAccent
        case .microMoon: return Theme.mutedForeground
        case .blackMoon: return Theme.blackMoonAccent
        }
    }
}
