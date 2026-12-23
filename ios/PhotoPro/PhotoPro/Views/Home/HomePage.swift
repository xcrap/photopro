import SwiftUI

struct HomePage: View {
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan
    @Environment(WeatherStore.self) private var weather
    @Environment(OpportunityStore.self) private var opportunities
    @Environment(\.compactPhone) private var compact

    private var zone: TimeZone { location.timeZone }

    /// The location status, with a warning when the times may not be in the place's own zone.
    private var zoneNotice: String {
        if location.timeZoneIdentifier == nil { return "\(location.statusDescription), using device time" }
        if location.isTimeZoneUnconfirmed { return "\(location.statusDescription), time zone not confirmed" }
        return location.statusDescription
    }

    var body: some View {
        let date = plan.date(in: zone)
        let reference = plan.eventsStart(in: zone)
        let query = OpportunityQuery(location: location, plan: plan)
        let next = opportunities.upcoming(for: query, from: reference, live: plan.isLive)?.first
        let full = FullMoonFinder.findFullMoons(startDate: plan.moonsStart(in: zone), months: 2, timeZone: zone).first

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                DateNavigator()
                if (location.timeZoneIdentifier == nil && !location.isResolvingTimeZone) || location.isTimeZoneUnconfirmed
                    || location.gpsStatus == .denied || location.gpsStatus == .error {
                    NavigationLink {
                        SettingsPage()
                    } label: {
                        Label(zoneNotice, systemImage: "location.slash")
                            .font(.subheadline)
                            .foregroundStyle(Theme.scoreFair)
                            .frame(minHeight: 44)
                    }
                }
                NextEventDial(reference: reference)
                    .padding(.top, compact ? 4 : 17)
                ShootingForecast(date: date)
                    .padding(.top, compact ? 10 : Theme.spacingXL)
                HomeTimeline(date: date)
                MoonSummary(date: date, full: full)

                if let next, next.date < AstroDateHelper.addDays(90, to: query.start, in: zone) {
                    ObservatoryHeading("Next alignment")
                    OpportunityCard(item: RankedOpportunity(event: next, weather: weather))
                }
                UpcomingEventsList(reference: reference, full: full)
                    .padding(.top, Theme.spacingXL)
                if !weather.getTopDays(count: 1).isEmpty {
                    BestDays().padding(.top, Theme.spacingLG)
                }
            }
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, Theme.spacingXL)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .navigationDestination(for: WeekDetail.self) { ForecastDetailPage(target: $0) }
        .observatoryPage("Home")
    }
}

private struct NextEventDial: View {
    let reference: Date
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let zone = location.timeZone
        let candidate = Countdown.getNextEvent(now: reference, latitude: location.latitude, longitude: location.longitude, timeZone: zone)
        if let event = candidate, plan.isLive || AstroDateHelper.isSameDay(reference, event.time, in: zone) {
            let lunar = event.type == .moonrise || event.type == .moonset
            let meteor = event.type == .meteorShower
            let isBlue = event.type == .blueHourAM || event.type == .blueHourPM
            let day = PlannerDay(containing: event.time, in: zone)
            let dial = ObservatoryDial(
                title: event.label, symbol: event.type.icon,
                value: Formatting.formatTime(event.time, format: settings.timeFormat, timeZone: zone),
                detail: detail(event, zone: zone),
                progress: event.time.timeIntervalSince(day.start) / day.end.timeIntervalSince(day.start),
                accent: lunar || isBlue || meteor ? Theme.moonAccent : Theme.sunAccent
            )
            if meteor {
                dial
            } else {
                NavigationLink(value: ShotMap(time: event.time, body: lunar ? .moon : .sun)) {
                    dial
                }
                .buttonStyle(.plain)
                .accessibilityHint("Plan this event on the map")
                .accessibilityIdentifier("nextEventMap")
            }
        } else {
            Label("No rise, set or light changes on this day", systemImage: "horizon").surfaceCard()
        }
    }

    private func detail(_ event: CountdownEvent, zone: TimeZone) -> String {
        guard plan.isLive else { return "First event of the day" }
        return Formatting.formatTimeUntil(event.time, from: reference, timeZone: zone)
    }
}

struct PolarNotice: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "info.circle")
            .font(.subheadline).foregroundStyle(Theme.sunAccent)
    }
}

private struct HomeTimeline: View {
    let date: Date
    @Environment(AlertStore.self) private var alerts
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan

    var body: some View {
        let zone = location.timeZone
        let sun = LocalSunDay(day: PlannerDay(containing: date, in: zone), lat: location.latitude, lon: location.longitude)
        let block = LightEvent.schedule(sun, at: date, live: plan.isLive)
        if let message = sun.polarState.message {
            PolarNotice(message: message).padding(.top, Theme.spacingLG)
        }
        LightTimeline(events: block)
        if plan.isLive, alerts.isCountdownAllowed, GoldenHour.next(sun, after: date) != nil {
            Toggle(isOn: Binding { alerts.settings.countdown } set: { on in alerts.update { $0.countdown = on } }) {
                Label("Golden hour on the Lock Screen", systemImage: "timer")
                    .font(.subheadline)
                    .foregroundStyle(Theme.primary)
            }
            .tint(Theme.sunAccent)
            .frame(minHeight: 44)
            .padding(.horizontal, Theme.spacingXS)
            .accessibilityHint("Counts down from 1 hour before")
            .accessibilityIdentifier("homeCountdown")
        }
    }
}

private struct MoonSummary: View {
    let date: Date
    let full: FullMoonEvent?
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(PlanningStore.self) private var plan
    @State private var expanded = false

    var body: some View {
        let zone = location.timeZone
        let moon = MoonCalculator.getMoonData(date: date, lat: location.latitude, lon: location.longitude, timeZone: zone)
        let phase = String(moon.phaseName.prefix(1)) + moon.phaseName.dropFirst().lowercased()
        // Two moonrises or moonsets can fall in one day at high latitudes.
        let format: ([Date]) -> String = { times in
            guard !times.isEmpty else { return Formatting.formatTime(nil, format: settings.timeFormat, timeZone: zone) }
            return times.map { Formatting.formatTime($0, format: settings.timeFormat, timeZone: zone) }.joined(separator: ", ")
        }
        Divider().padding(.top, Theme.spacingMD)
        DisclosureGroup(isExpanded: $expanded) {
            VStack(spacing: 0) {
                ObservatoryRow("Moonrise", value: format(moon.moonrises), symbol: "moonrise", accent: Theme.moonAccent)
                ObservatoryRow("Moonset", value: format(moon.moonsets), symbol: "moonset", accent: Theme.moonAccent)
                if let full {
                    let passed = plan.isLive ? MoonInstant.passed(full.date, now: date, format: settings.timeFormat, timeZone: zone) : nil
                    ObservatoryRow(passed == nil ? "Next full moon" : "Full moon",
                                   value: passed ?? Formatting.formatDateShort(full.date, timeZone: zone),
                                   symbol: "moon.circle", accent: Theme.moonAccent, note: full.folkName)
                }
            }
            .observatoryPanel()
        } label: {
            ObservatoryRow(phase, value: "\(Int(moon.illumination.rounded()))% lit", symbol: "moon.fill", accent: Theme.moonAccent)
        }
    }
}

private struct UpcomingEventsList: View {
    let reference: Date
    let full: FullMoonEvent?
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan

    private var events: [NextEvent] {
        var items: [NextEvent] = []
        if let full {
            items.append(NextEvent(date: full.date, title: full.folkName, type: full.isSupermoon ? "Supermoon" : "Full moon",
                                   icon: "moon.circle.fill", eventType: .fullMoon(full)))
        }
        if let meteor = MeteorCalculator.getNextMeteorShower(fromDate: reference, userLatitude: location.latitude, timeZone: location.timeZone, includingRecentPeaks: true) {
            items.append(NextEvent(date: meteor.peakDate, title: meteor.name, type: "Meteor shower, ZHR \(meteor.zhr)",
                                   icon: "sparkles", eventType: .meteorShower(meteor)))
        }
        if let comet = CometCalculator.getComets(userLatitude: location.latitude, now: reference).first {
            items.append(NextEvent(date: comet.peakDate, title: comet.name,
                                   type: "Comet peak, magnitude \(String(format: "%.1f", comet.peakMagnitude))", icon: "wind", eventType: .comet(comet)))
        }
        return items.sorted { $0.date < $1.date }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacingLG) {
            Text("Sky calendar").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(events) { event in
                HStack(alignment: .firstTextBaseline, spacing: Theme.spacingMD) {
                    Image(systemName: event.icon).foregroundStyle(Theme.primary).frame(width: 24)
                    VStack(alignment: .leading, spacing: Theme.spacingXS) {
                        Text(event.dayLabel(from: reference, live: plan.isLive, timeZone: location.timeZone))
                            .font(.caption.weight(.medium)).foregroundStyle(Theme.primary)
                        Text(event.title).font(.body.weight(.semibold))
                        Text(event.type).font(.subheadline).foregroundStyle(Theme.mutedForeground)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .surfaceCard(accent: Theme.moonAccent)
    }
}
