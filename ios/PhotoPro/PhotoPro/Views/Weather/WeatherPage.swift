import SwiftUI

struct WeatherPage: View {
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather
    @Environment(SettingsStore.self) private var settings
    @Environment(PlanningStore.self) private var plan

    private var zone: TimeZone { location.timeZone }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.spacingLG) {
                    DateNavigator()
                    forecastHeader

                    if !plan.isLive {
                        plannedDateLink(reader)
                    }

                    if weather.forecast != nil, let error = weather.error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .foregroundStyle(Theme.scoreFair)
                    }

                    if weather.dailyScores.isEmpty {
                        emptyForecast
                    } else {
                        ForEach(weather.dailyScores) { day in
                            DayScoreCard(day: day)
                                .id(day.id)
                        }
                    }
                }
                .padding(.horizontal, Theme.spacingLG)
                .padding(.bottom, Theme.spacingXL)
            }
            .refreshable { await refresh() }
        }
        .background(Theme.background)
        .navigationTitle("Weather")
        .toolbarTitleDisplayMode(.inline)
        .mapDestinations()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await refresh() }
                } label: {
                    if weather.isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(weather.isLoading)
                .accessibilityLabel(weather.isLoading ? "Refreshing forecast" : "Refresh forecast")
            }
        }
    }

    private var forecastHeader: some View {
        VStack(alignment: .leading, spacing: Theme.spacingXS) {
            Text("Next 7 days")
                .font(Theme.titleFont)
                .accessibilityAddTraits(.isHeader)
            Text("\(location.displayName) · \(Formatting.timeZoneAbbreviation(zone, at: plan.now))")
                .font(.subheadline)
                .foregroundStyle(Theme.primary)
            if let date = weather.lastUpdated {
                let timestamp = Formatting.formatDateTime(date, format: settings.timeFormat, timeZone: zone)
                Text(weather.isStale ? "Cached forecast from \(timestamp)" : "Updated \(timestamp)")
                    .font(.caption)
                    .foregroundStyle(weather.isStale ? Theme.scoreFair : Theme.mutedForeground)
            }
        }
    }

    @ViewBuilder
    private func plannedDateLink(_ reader: ScrollViewProxy) -> some View {
        let date = plan.date(in: zone)
        let label = Formatting.formatDateShort(date, timeZone: zone)
        let match = weather.dailyScores.first { AstroDateHelper.isSameDay($0.displayDate, date, in: zone) }
            ?? weather.dailyScores.first { day in
                day.windows.contains { AstroDateHelper.isSameDay($0.bestTime, date, in: zone) }
            }
        if let match {
            Button {
                reader.scrollTo(match.id, anchor: .top)
            } label: {
                Label("Jump to \(label)", systemImage: "arrow.down.to.line")
                    .frame(minHeight: 44)
            }
        } else if !weather.dailyScores.isEmpty {
            Text("No remaining forecast windows for \(label).")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)
        }
    }

    @ViewBuilder
    private var emptyForecast: some View {
        if weather.isLoading || weather.forecast == nil && weather.error == nil {
            ProgressView("Loading forecast…")
                .frame(maxWidth: .infinity)
                .padding(.top, Theme.spacingXXL)
        } else if weather.forecast == nil {
            ContentUnavailableView {
                Label("Forecast unavailable", systemImage: "cloud.slash")
            } description: {
                Text(weather.error ?? "Check your connection and try again.")
            } actions: {
                Button("Try again") { Task { await refresh() } }
            }
        } else {
            ContentUnavailableView(
                "No remaining windows", systemImage: "calendar.badge.clock",
                description: Text("This forecast has no upcoming sunset or night hours for this location.")
            )
        }
    }

    private func refresh() async {
        await weather.fetchForecast(
            latitude: location.latitude, longitude: location.longitude, force: true,
            timeZone: location.timeZoneIdentifier.flatMap(TimeZone.init(identifier:))
        )
    }
}

private struct DayScoreCard: View {
    let day: DailyPhotoScore

    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedProfile: WeatherProfile?

    private var zone: TimeZone { location.timeZone }
    private var window: PhotoWindow {
        day.windows.first { $0.profile == selectedProfile } ?? day.best
    }

    var body: some View {
        let selected = window
        let conditions = selected.conditions
        VStack(alignment: .leading, spacing: Theme.spacingMD) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    dateHeading.fixedSize()
                    Spacer(minLength: Theme.spacingSM)
                    WeatherBadge(conditions: conditions, showRating: true).fixedSize()
                }
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    dateHeading
                    WeatherBadge(conditions: conditions, showRating: true)
                }
            }

            if day.alternate == nil {
                timeLabel(selected)
            } else {
                let layout = typeSize >= .xxLarge
                    ? AnyLayout(VStackLayout(spacing: Theme.spacingSM))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.spacingSM))
                layout {
                    ForEach(day.windows) { option in
                        windowButton(option, selected: option.profile == selected.profile)
                    }
                }
            }

            VStack(alignment: .leading, spacing: Theme.spacingXS) {
                Text(conditions.summary)
                    .font(.subheadline)
                    .foregroundStyle(Theme.foreground)
                trendLabel(selected)
            }
            .fixedSize(horizontal: false, vertical: true)

            metrics(conditions)

            NavigationLink(value: ShotMap(time: selected.bestTime, body: selected.profile == .sunset ? .sun : .moon)) {
                Label("Plan on map", systemImage: "map")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.radiusMD))
            }
            .accessibilityLabel("Plan \(selected.profile.rawValue) on map, \(timeText(selected))")
        }
        .surfaceCard(accent: Theme.scoreColor(for: selected.score))
    }

    private var dateHeading: some View {
        let offset = AstroDateHelper.dayDifference(from: plan.now, to: day.displayDate, in: zone)
        let shortDate = Formatting.formatDateShort(day.displayDate, timeZone: zone)
        let label = switch offset {
        case -1: "Early this morning"
        case 0: "Today, \(shortDate)"
        case 1: "Tomorrow, \(shortDate)"
        default: Formatting.formatWeekdayDate(day.displayDate, timeZone: zone)
        }
        return Text(label)
            .font(Theme.headlineFont)
            .foregroundStyle(Theme.foreground)
            .accessibilityAddTraits(.isHeader)
    }

    /// Keep the evening grouping, but show the actual date of a shoot after midnight.
    private func timeText(_ option: PhotoWindow) -> String {
        if AstroDateHelper.isSameDay(day.displayDate, option.bestTime, in: zone) {
            return Formatting.formatTime(option.bestTime, format: settings.timeFormat, timeZone: zone)
        }
        return Formatting.formatDateTime(option.bestTime, format: settings.timeFormat, timeZone: zone)
    }

    private func timeLabel(_ option: PhotoWindow) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingXS))
            : AnyLayout(HStackLayout(spacing: Theme.spacingXS))
        return VStack(alignment: .leading, spacing: Theme.spacingXS) {
            layout {
                Label(option.profile.rawValue.capitalized, systemImage: option.profile == .sunset ? "sunset.fill" : "moon.stars.fill")
                    .foregroundStyle(option.profile == .sunset ? Theme.sunAccent : Theme.moonAccent)
                if day.alternate != nil {
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    HStack(spacing: Theme.spacingXS) {
                        if day.bestProfile == option.profile {
                            Image(systemName: "star.fill").foregroundStyle(Theme.sunAccent)
                                .accessibilityLabel("Best of the day")
                        }
                        Text("\(option.score)").monospacedDigit()
                    }
                }
            }
            .font(.caption.weight(.semibold))
            Text(timeText(option))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .multilineTextAlignment(.leading)
        }
        .foregroundStyle(Theme.foreground)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func windowButton(_ option: PhotoWindow, selected: Bool) -> some View {
        let accent = option.profile == .sunset ? Theme.sunAccent : Theme.moonAccent
        let shape = RoundedRectangle(cornerRadius: Theme.radiusMD)
        return Button {
            selectedProfile = option.profile
        } label: {
            timeLabel(option)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(Theme.spacingSM)
                .background(selected ? accent.opacity(0.12) : Theme.foreground.opacity(0.035), in: shape)
                .overlay(shape.strokeBorder(selected ? accent : Theme.border, lineWidth: selected ? 2 : 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(option.profile.rawValue.capitalized), \(timeText(option))")
        .accessibilityValue("\(option.score) out of 100, \(option.conditions.rating)\(option.profile == day.bestProfile ? ", best of the day" : "")")
        .accessibilityHint("Shows these conditions and updates the map link")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func trendLabel(_ option: PhotoWindow) -> some View {
        if let trend = option.trend, let delta = option.trendDelta {
            let change = delta > 0 ? "+\(delta)" : "\(delta)"
            Text("\(trend.label) in 24 hours (\(change))")
                .font(.caption)
                .foregroundStyle(trend == .improving ? Theme.scoreExcellent : trend == .declining ? Theme.scoreFair : Theme.mutedForeground)
        }
    }

    private func metrics(_ conditions: ScoredConditions) -> some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingSM))
            : AnyLayout(HStackLayout(spacing: Theme.spacingSM))
        return layout {
            metric("Wind", icon: "wind", value: "\(Int(conditions.windSpeed.rounded())) km/h")
            metric("Clouds", icon: "cloud", value: "\(conditions.cloudCover)%")
            metric("Humidity", icon: "humidity", value: "\(conditions.humidity)%")
        }
    }

    private func metric(_ label: String, icon: String, value: String) -> some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(HStackLayout(spacing: Theme.spacingSM))
            : AnyLayout(VStackLayout(spacing: Theme.spacingXS))
        return layout {
            Label(label, systemImage: icon)
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground)
            Text(value)
                .font(.subheadline.weight(.medium).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: typeSize >= .xxLarge ? .leading : .center)
        .accessibilityElement(children: .combine)
    }
}
