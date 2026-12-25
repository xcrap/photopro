import SwiftUI

/// When the Milky Way core clears the real skyline in a dark sky, tonight and in the months ahead.
struct NightMilkyWayTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(HorizonStore.self) private var horizon
    @State private var result: (key: Key, forecast: MilkyWayForecast)?

    /// A clock update keeps the result. Another day, place or skyline replaces it.
    private struct Key: Equatable {
        let day: Date
        let timeZone: TimeZone
        let place: TerrainKey
        let profileID: UUID?
    }

    var body: some View {
        let zone = location.timeZone
        let profile = horizon.profile(for: location.terrainKey)
        let key = Key(day: AstroDateHelper.localMidnight(for: plan.date(in: zone), in: zone), timeZone: zone,
                      place: location.terrainKey, profileID: profile?.id)
        VStack(alignment: .leading, spacing: 0) {
            // While the skyline loads, the result for a level horizon stays on screen with a note.
            if let result, result.key.day == key.day, result.key.place == key.place, result.key.timeZone == zone {
                MilkyWayOverview(forecast: result.forecast)
            } else {
                ProgressView("Finding dark hours…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.spacingXXL)
            }
            SkylineNote(state: horizon.state(for: location.terrainKey))
                .padding(.top, Theme.spacingLG)
        }
        .task(id: location.terrainKey) {
            await horizon.load(latitude: location.latitude, longitude: location.longitude)
        }
        .task(id: key) {
            guard result?.key != key else { return }
            let forecast = await MilkyWayForecast.calculate(
                day: key.day, latitude: key.place.latitude, longitude: key.place.longitude, timeZone: zone, profile: profile
            )
            guard !Task.isCancelled else { return }
            result = (key, forecast)
        }
    }
}

struct MilkyWayForecast: Sendable {
    /// The night before the chosen day, which can still have its window ahead before dawn.
    let lastNight: MilkyWay.Night
    let tonight: MilkyWay.Night
    let periods: [MilkyWay.Period]

    @concurrent
    static func calculate(
        day: Date, latitude: Double, longitude: Double, timeZone: TimeZone, profile: HorizonProfile?
    ) async -> Self {
        func night(_ offset: Int) -> MilkyWay.Night {
            MilkyWay.night(of: AstroDateHelper.addDays(offset, to: day, in: timeZone), latitude: latitude, longitude: longitude,
                           timeZone: timeZone, profile: profile)
        }
        return Self(
            lastNight: night(-1), tonight: night(0),
            periods: MilkyWay.periods(from: day, count: 3, latitude: latitude, longitude: longitude, timeZone: timeZone, profile: profile)
        )
    }

    /// The night of the chosen day, or in live mode the last one until its window ends.
    func current(at now: Date, live: Bool) -> MilkyWay.Night {
        if live, let window = lastNight.window, window.end > now { return lastNight }
        return tonight
    }
}

extension MilkyWay.Condition {
    func reason(starting: Bool) -> String? {
        switch self {
        case .low: starting ? "The core gets \(Int(MilkyWay.minimumAltitude))° up" : "The core sinks below \(Int(MilkyWay.minimumAltitude))°"
        case .bright: starting ? "The sky is dark" : "The sky gets light"
        case .hidden: starting ? "The core clears the skyline" : "The core drops behind the skyline"
        case .moonlit: starting ? "Moonlight fades enough" : "Moonlight becomes too strong"
        case .clear: nil
        }
    }
}

private struct MilkyWayOverview: View {
    let forecast: MilkyWayForecast
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(HorizonStore.self) private var horizon
    @Environment(SettingsStore.self) private var settings
    @Environment(WeatherStore.self) private var weather

    private var zone: TimeZone { location.timeZone }

    private func time(_ date: Date) -> String {
        Formatting.formatTime(date, format: settings.timeFormat, timeZone: zone)
    }

    var body: some View {
        let night = forecast.current(at: plan.now, live: plan.isLive)
        // A night without a window shows the next one that has one.
        let shown = night.window == nil ? forecast.periods.first?.best : night
        if night.window == nil {
            Label(message(for: night.obstacle), systemImage: "moon.zzz")
                .font(.subheadline)
                .foregroundStyle(Theme.primary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Theme.spacingLG)
        }
        if let shown, let window = shown.window {
            hero(shown, window, isNext: night.window == nil)
            details(shown, window)
        } else if night.obstacle != .latitude {
            Text("No window without moonlight in the next 12 months.")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)
            if !night.path.isEmpty { SkylineChart(night: night, profile: profile).padding(.top, Theme.spacingLG) }
        }
        if !forecast.periods.isEmpty { upcoming }
    }

    private var profile: HorizonProfile? {
        horizon.profile(for: location.terrainKey)
    }

    private func message(for obstacle: MilkyWay.Obstacle?) -> String {
        let night = plan.isLive ? "tonight" : "this night"
        return switch obstacle {
        case .latitude: "The Milky Way core never gets high enough to photograph this far north."
        case .noDarkness: "The sky does not get dark enough \(night)."
        case .skyline: "The skyline hides the Milky Way core \(night)."
        case .season, nil: "The Milky Way core is not up long enough in the dark \(night)."
        }
    }

    // MARK: - The window

    private func hero(_ night: MilkyWay.Night, _ window: MilkyWay.Window, isNext: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacingXS) {
            Text(isNext ? "Next window, \(nightLabel(night))" : "Milky Way core, \(nightLabel(night))")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.moonAccent)
            Text("\(time(window.start)) to \(time(window.end))")
                .font(.system(.title, design: .rounded, weight: .medium))
                .foregroundStyle(Theme.foreground)
                .minimumScaleFactor(0.7)
            Text(status(night, window))
                .font(.subheadline)
                .foregroundStyle(Theme.primary)
            SkylineChart(night: night, profile: profile)
                .padding(.top, Theme.spacingSM)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Theme.spacingMD)
        .observatoryPanel()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("milkyWayWindow")
    }

    /// "Dec 23–24": the evening and the morning.
    private func nightLabel(_ night: MilkyWay.Night) -> String {
        Formatting.formatNight(from: night.evening, timeZone: zone)
    }

    private func status(_ night: MilkyWay.Night, _ window: MilkyWay.Window) -> String {
        let length = Formatting.formatDuration(minutes: window.duration / 60)
        let sky = window.isMoonless ? (night.isTwilight ? "in twilight" : "in full darkness") : "with moonlight"
        guard plan.isLive else { return "\(length) \(sky)" }
        if window.end <= plan.now { return "Over for tonight. It lasted \(length) \(sky)." }
        if window.start <= plan.now { return "Now, for another \(Formatting.formatDuration(minutes: window.end.timeIntervalSince(plan.now) / 60)) \(sky)" }
        return "\(length) \(sky)"
    }

    private func details(_ night: MilkyWay.Night, _ window: MilkyWay.Window) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ObservatoryHeading("Planning")
            ObservatoryRow("Highest", value: time(window.best), symbol: "arrow.up.to.line", accent: Theme.moonAccent,
                           note: "\(Formatting.formatDegrees(window.position.altitude)) up at \(Formatting.formatAzimuth(window.position.azimuth))")
            ObservatoryDivider()
            ObservatoryRow("Starts", value: time(window.start), symbol: "play", accent: Theme.moonAccent, note: window.before.reason(starting: true))
            ObservatoryDivider()
            ObservatoryRow("Ends", value: time(window.end), symbol: "stop", accent: Theme.moonAccent, note: window.after.reason(starting: false))
            ObservatoryDivider()
            let moon = Int(MoonCalculator.illuminationPercent(at: window.best).rounded())
            ObservatoryRow("Moon", value: "\(moon)% lit", symbol: "moon", accent: Theme.moonAccent, note: moonNote(window))
            if let conditions = weather.getScoreForTime(window.best, profile: .night) {
                ObservatoryDivider()
                HStack {
                    Label("Night forecast", systemImage: "cloud.moon").font(.subheadline).foregroundStyle(Theme.primary)
                    Spacer(minLength: Theme.spacingSM)
                    WeatherBadge(conditions: conditions, showRating: true)
                }
                ForecastWarning()
            }
        }
    }

    private func moonNote(_ window: MilkyWay.Window) -> String {
        guard window.isMoonless else { return "It brightens the sky and hides the fainter parts" }
        let place = HourlyWeather.Place(latitude: location.latitude, longitude: location.longitude)
        return WeatherScoring.moonlightShare(at: window.best, place: place) == 0
            ? "Below the horizon" : "Too thin or too low to brighten the sky"
    }

    // MARK: - The nights ahead

    private var upcoming: some View {
        VStack(alignment: .leading, spacing: 0) {
            ObservatoryHeading("Nights without moonlight")
            VStack(spacing: 0) {
                ForEach(forecast.periods, id: \.first) { period in
                    Button {
                        plan.choose(period.best.evening, in: zone)
                    } label: {
                        ObservatoryRow(dates(period), value: longest(period), symbol: "sparkles", accent: Theme.moonAccent,
                                       note: note(period), compact: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Show the best night")
                    .accessibilityIdentifier("milkyWayPeriod")
                }
            }
            .observatoryPanel()
        }
    }

    private func dates(_ period: MilkyWay.Period) -> String {
        guard period.first != period.last else { return Formatting.formatDateShort(period.first, timeZone: zone) }
        return "\(Formatting.formatDateShort(period.first, timeZone: zone)) to \(Formatting.formatDateShort(period.last, timeZone: zone))"
    }

    private func longest(_ period: MilkyWay.Period) -> String {
        "up to \(Formatting.formatDuration(minutes: (period.best.window?.duration ?? 0) / 60))"
    }

    private func note(_ period: MilkyWay.Period) -> String? {
        period.best.window.map { "Best on \(nightLabel(period.best)), \(time($0.start)) to \(time($0.end))" }
    }
}

/// What the window assumes about the terrain.
private struct SkylineNote: View {
    let state: HorizonStore.State
    @Environment(LocationStore.self) private var location

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacingXS) {
            switch state {
            case .idle, .loading:
                HStack(spacing: Theme.spacingSM) {
                    ProgressView()
                    Text("Reading terrain. Times are for a level horizon until then.")
                }
            case .failed:
                Text("Times are for a level horizon.")
                TerrainUnavailableView()
            case .loaded(let profile):
                StandingPicker(profile: profile)
                Text("The skyline comes from elevation data, without trees and buildings.")
                if location.isApproximate {
                    Text("Your location is approximate, so the skyline is an estimate.")
                }
                if profile.isPartial {
                    Text("Some terrain data is missing, so the skyline is an estimate.")
                    if profile.hasMissingTiles { TerrainRetryButton() }
                }
            }
        }
        .font(Theme.captionFont)
        .foregroundStyle(Theme.mutedForeground)
        .fixedSize(horizontal: false, vertical: true)
    }
}
