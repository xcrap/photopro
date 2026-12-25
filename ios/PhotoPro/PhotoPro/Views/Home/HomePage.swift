import SwiftUI

struct HomePage: View {
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan
    @Environment(WeatherStore.self) private var weather
    @Environment(OpportunityStore.self) private var opportunities
    @Environment(\.compactPhone) private var compact
    private var stores = AppStores()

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
        let fullMoons = FullMoonFinder.findFullMoons(startDate: plan.moonsStart(in: zone), months: 3, timeZone: zone)
        let full = fullMoons.first

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                DateNavigator()
                if (location.timeZoneIdentifier == nil && !location.isResolvingTimeZone) || location.isTimeZoneUnconfirmed
                    || location.gpsStatus == .denied || location.gpsStatus == .error {
                    NavigationLink {
                        SettingsPage().environment(stores)
                    } label: {
                        Label(zoneNotice, systemImage: "location.slash")
                            .font(.subheadline)
                            .foregroundStyle(Theme.scoreFair)
                            .frame(minHeight: 44)
                    }
                }
                HomeHero(reference: reference)
                    .padding(.top, compact ? 0 : Theme.spacingXS)
                ShootingForecast(date: date)
                    .padding(.top, compact ? 10 : Theme.spacingLG)
                MoonSummary(date: date, full: full)
                    .padding(.top, Theme.spacingSM)
                HomeTimeline(date: date)

                if let next, next.date < AstroDateHelper.addDays(90, to: query.start, in: zone) {
                    ObservatoryHeading("Next alignment")
                    OpportunityCard(item: RankedOpportunity(event: next, weather: weather))
                }
                UpcomingEventsList(reference: reference, fullMoons: fullMoons)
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
        .navigationDestination(for: WeekDetail.self) { ForecastDetailPage(target: $0).environment(stores) }
        .observatoryPage("Home")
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
        if plan.isLive, alerts.isCountdownAllowed, (sun.samples + sun.tomorrow.samples).contains(where: { !GoldenHour.both(on: $0).isEmpty }) {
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
            MoonRow(moon: moon, phase: phase, full: full, date: date)
        }
    }
}

/// The Moon of the moment and, on the night of a full moon, what makes it worth going out for.
private struct MoonRow: View {
    let moon: MoonData
    let phase: String
    let full: FullMoonEvent?
    let date: Date
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(PlanningStore.self) private var plan

    var body: some View {
        let sunset = SunCalculator.getSunTimes(date: date, lat: location.latitude, lon: location.longitude, timeZone: location.timeZone).sunset
        HStack(spacing: Theme.spacingMD) {
            MoonDisc(phase: moon.phase, size: 44, litTilt: moon.tiltAngle, axisTilt: moon.axisTilt)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.foreground)
                Text(FullMoonNight.riseAgainstSunset(moon, sunset: sunset, now: plan.isLive ? date : nil)
                     ?? "\(Int(moon.illumination.rounded()))% lit")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
            }
            .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        guard let full, FullMoonNight.contains(date, of: full.date, live: plan.isLive, moon: moon, latitude: location.latitude,
                                               longitude: location.longitude, in: location.timeZone) else { return phase }
        let name = full.isSupermoon ? "Supermoon" : "Full moon"
        if let rise = FullMoonNight.moonrise(of: full.date, moon: moon, in: location.timeZone),
           !plan.isLive || (rise > date && !moon.isUp) {
            return "\(name) rises \(Formatting.formatTime(rise, format: settings.timeFormat, timeZone: location.timeZone))"
        }
        return plan.isLive ? "\(name) tonight" : name
    }
}

private struct UpcomingEventsList: View {
    let reference: Date
    let fullMoons: [FullMoonEvent]
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan

    /// The evening of the night that counts as tonight.
    private var tonight: Date {
        NightSky.evening(at: reference, latitude: location.latitude, longitude: location.longitude, timeZone: location.timeZone)
    }

    /// The next of each, leaving out a full moon or shower whose night is over.
    private func events(from tonight: Date) -> [NextEvent] {
        let zone = location.timeZone
        func isAhead(_ evening: Date) -> Bool {
            !plan.isLive || AstroDateHelper.dayDifference(from: tonight, to: evening, in: zone) >= 0
        }
        var items: [NextEvent] = []
        if let full = fullMoons.first(where: { isAhead(FullMoonNight.evening(of: $0.date, in: zone)) }) {
            items.append(NextEvent(date: full.date, title: full.folkName, type: full.isSupermoon ? "Supermoon" : "Full moon",
                                   icon: "moon.circle.fill", eventType: .fullMoon(full), evening: FullMoonNight.evening(of: full.date, in: zone)))
        }
        let showers = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: reference, months: 12, userLatitude: location.latitude, longitude: location.longitude,
            timeZone: zone, includingRecentPeaks: true
        ).filter { $0.maxRadiantAltitude != nil }
        for meteor in showers {
            let evening = MeteorCalculator.nightNearPeak(of: meteor, longitude: location.longitude).evening
            guard isAhead(evening) else { continue }
            items.append(NextEvent(date: meteor.peakDate, title: meteor.name, type: "Meteor shower, ZHR \(meteor.zhr)",
                                   icon: "sparkles", eventType: .meteorShower(meteor), evening: evening))
            break
        }
        if let comet = CometCalculator.getComets(userLatitude: location.latitude, now: reference).first {
            items.append(NextEvent(date: comet.peakDate, title: comet.name,
                                   type: "Comet peak, magnitude \(String(format: "%.1f", comet.peakMagnitude))", icon: "wind", eventType: .comet(comet)))
        }
        return items.sorted { ($0.evening ?? $0.date) < ($1.evening ?? $1.date) }
    }

    var body: some View {
        let tonight = tonight
        VStack(alignment: .leading, spacing: Theme.spacingLG) {
            Text("Sky calendar").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(events(from: tonight)) { event in
                HStack(alignment: .firstTextBaseline, spacing: Theme.spacingMD) {
                    Image(systemName: event.icon).foregroundStyle(Theme.primary).frame(width: 24)
                    VStack(alignment: .leading, spacing: Theme.spacingXS) {
                        Text(event.dayLabel(from: reference, tonight: tonight, live: plan.isLive, timeZone: location.timeZone))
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
