import SwiftUI

struct HomePage: View {
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan
    @Environment(WeatherStore.self) private var weather
    @Environment(OpportunityStore.self) private var opportunities
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize

    private var zone: TimeZone { location.timeZone }

    var body: some View {
        let date = plan.date(in: zone)
        let reference = plan.eventsStart(in: zone)
        let query = OpportunityQuery(location: location, plan: plan)
        let next = opportunities.upcoming(for: query, from: reference)?.first
        let full = FullMoonFinder.findFullMoons(startDate: reference, months: 2, timeZone: zone).first
        let wide = width == .regular && !typeSize.isAccessibilitySize
        let column = AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingMD))
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: Theme.spacingLG)) : column

        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacingLG) {
                PlaceHeader(date: date)
                layout {
                    VStack(alignment: .leading, spacing: Theme.spacingMD) {
                        NextEventCard(reference: reference)
                        ShootingForecast(date: date)
                        if let next, next.date < AstroDateHelper.addDays(90, to: query.start, in: zone) {
                            heading("Next alignment")
                            OpportunityCard(item: RankedOpportunity(event: next, weather: weather))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: Theme.spacingMD) {
                        if !wide { heading("Sun and Moon") }
                        DayOverview(date: date, full: full)
                        UpcomingEventsList(reference: reference, full: full)
                        if !weather.getTopDays(count: 1).isEmpty { BestDays() }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, Theme.spacingLG)
            .padding(.bottom, Theme.spacingXL)
            .frame(maxWidth: wide ? 1040 : 620)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("PhotoPro")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { MapPlannerPage() } label: { Label("Sun and moon map", systemImage: "map") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { SettingsPage() } label: { Label("Settings", systemImage: "gearshape") }
            }
        }
        .mapDestinations()
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title3.bold()).padding(.top, Theme.spacingSM).accessibilityAddTraits(.isHeader)
    }
}

private struct PlaceHeader: View {
    let date: Date
    @Environment(LocationStore.self) private var location
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let zone = Formatting.timeZoneAbbreviation(location.timeZone, at: date)
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink {
                SettingsPage()
            } label: {
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.spacingSM) {
                        Image(systemName: location.gpsStatus == .granted ? "location.fill" : "mappin.and.ellipse")
                            .foregroundStyle(Theme.primary)
                        Text(location.displayName)
                            .font(.title3.bold())
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if !typeSize.isAccessibilitySize {
                            Text(zone).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.primary)
                        }
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.primary)
                    }
                    if location.gpsStatus != .granted || typeSize.isAccessibilitySize || location.timeZoneIdentifier == nil {
                        let status = location.timeZoneIdentifier == nil ? "\(location.statusDescription), using device time" : location.statusDescription
                        Text(typeSize.isAccessibilitySize ? "\(status), \(zone)" : status)
                            .font(.caption)
                            .foregroundStyle(location.gpsStatus == .denied || location.gpsStatus == .error ? Theme.scoreFair : Theme.mutedForeground)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Change location")
            .accessibilityIdentifier("locationSettings")
            DateNavigator()
        }
    }
}

private struct NextEventCard: View {
    let reference: Date
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let zone = location.timeZone
        let candidate = Countdown.getNextEvent(now: reference, latitude: location.latitude, longitude: location.longitude, timeZone: zone)
        if let event = candidate, plan.isLive || AstroDateHelper.isSameDay(reference, event.time, in: zone) {
            let lunar = event.type == .moonrise || event.type == .moonset
            let meteor = event.type == .meteorShower
            let accent = lunar ? Theme.moonAccent : meteor ? Theme.cometAccent : Theme.sunAccent
            Group {
                if meteor {
                    content(event, zone: zone, accent: accent, showArrow: false)
                } else {
                    NavigationLink(value: ShotMap(time: event.time, body: lunar ? .moon : .sun)) {
                        content(event, zone: zone, accent: accent, showArrow: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Plan this event on the map")
                    .accessibilityIdentifier("nextEventMap")
                }
            }
            .surfaceCard(accent: accent)
            .background(accent.opacity(0.055), in: RoundedRectangle(cornerRadius: Theme.radiusXL))
        } else {
            Label("No rise, set or light changes on this day", systemImage: "horizon").surfaceCard()
        }
    }

    private func content(_ event: CountdownEvent, zone: TimeZone, accent: Color, showArrow: Bool) -> some View {
        let day = plan.isLive ? Formatting.formatRelativeDay(event.time, from: reference, timeZone: zone)
            : Formatting.formatDateShort(event.time, timeZone: zone)
        let time = Formatting.formatTime(event.time, format: settings.timeFormat, timeZone: zone)
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingXS))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return VStack(alignment: .leading, spacing: Theme.spacingSM) {
            layout {
                Label(plan.isLive ? "Next event" : "First event", systemImage: event.type.icon)
                    .font(.subheadline.weight(.semibold))
                if plan.isLive {
                    if typeSize < .xxLarge { Spacer(minLength: 0) }
                    Text("In \(Formatting.formatCountdown(seconds: event.secondsUntil))")
                        .font(.headline.monospacedDigit())
                }
            }
            .foregroundStyle(accent)
            Text(event.label).font(.title.bold()).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("\(day) at \(time)").font(.body.monospacedDigit())
                Spacer(minLength: 0)
                if showArrow { Image(systemName: "map").foregroundStyle(accent) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct PolarNotice: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "info.circle")
            .font(.subheadline).foregroundStyle(Theme.sunAccent)
    }
}

private struct DayOverview: View {
    let date: Date
    let full: FullMoonEvent?
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let zone = location.timeZone
        let sun = SunCalculator.getSunTimes(date: date, lat: location.latitude, lon: location.longitude, timeZone: zone)
        let moon = MoonCalculator.getMoonData(date: date, lat: location.latitude, lon: location.longitude, timeZone: zone)
        let fmt: (Date?) -> String = { Formatting.formatTime($0, format: settings.timeFormat, timeZone: zone) }
        VStack(alignment: .leading, spacing: 0) {
            Label("Sun", systemImage: "sun.max.fill").font(.headline).foregroundStyle(Theme.sunAccent)
                .padding(.bottom, Theme.spacingSM)
            if let message = sun.polarState.message { PolarNotice(message: message) }
            InfoRow(icon: "sunrise", label: "Sunrise", value: fmt(sun.sunrise))
            InfoRow(icon: "sunset", label: "Sunset", value: fmt(sun.sunset))
            InfoRow(icon: "camera", label: "Golden hour", value: Formatting.formatTimeRange(
                sun.goldenHourStart, sun.goldenHourEnd, format: settings.timeFormat, timeZone: zone))
        }
        .surfaceCard(accent: Theme.sunAccent)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.spacingMD) {
                MoonPhaseIcon(phase: moon.phase, size: 52, tiltAngle: moon.tiltAngle).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    Text(moon.phaseName).font(.headline)
                    Text("\(Int(moon.illumination.rounded()))% illuminated").font(.subheadline).foregroundStyle(Theme.primary)
                }
            }.padding(.bottom, Theme.spacingSM)
            InfoRow(icon: "moonrise", label: "Moonrise", value: fmt(moon.moonrise))
            InfoRow(icon: "moonset", label: "Moonset", value: fmt(moon.moonset))
            if let full {
                InfoRow(icon: "moon.circle", label: "Next full moon", value: Formatting.formatDateShort(full.date, timeZone: zone),
                        sublabel: full.isSupermoon ? "\(full.folkName), supermoon" : full.folkName)
            }
        }
        .surfaceCard(accent: Theme.moonAccent)
    }
}

private struct UpcomingEventsList: View {
    let reference: Date
    let full: FullMoonEvent?
    @Environment(LocationStore.self) private var location

    private var events: [NextEvent] {
        var items: [NextEvent] = []
        if let full {
            items.append(NextEvent(date: full.date, title: full.folkName, type: full.isSupermoon ? "Supermoon" : "Full moon",
                                   icon: "moon.circle.fill", eventType: .fullMoon(full)))
        }
        if let meteor = MeteorCalculator.getNextMeteorShower(fromDate: reference, userLatitude: location.latitude, timeZone: location.timeZone) {
            items.append(NextEvent(date: meteor.peakDate, title: meteor.name, type: "Meteor shower, ZHR \(meteor.zhr)",
                                   icon: "sparkles", eventType: .meteorShower(meteor)))
        }
        if let comet = CometCalculator.getComets(userLatitude: location.latitude, now: reference).first {
            items.append(NextEvent(date: comet.peakDate, title: comet.name,
                                   type: "Comet peak, magnitude \(comet.peakMagnitude.formatted())", icon: "wind", eventType: .comet(comet)))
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
                        Text(Formatting.formatWeekdayDate(event.date, timeZone: location.timeZone))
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
