import SwiftUI

struct WeekDetail: Hashable {
    let coordinateKey: String
    let dayID: String
    let profile: WeatherProfile
}

struct WeatherPage: View {
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather
    @Environment(SettingsStore.self) private var settings
    @Environment(PlanningStore.self) private var plan
    @Environment(\.compactPhone) private var compact
    @State private var profile = WeatherProfile.sunset

    private var zone: TimeZone { location.timeZone }
    private var accent: Color { Theme.accent(for: profile) }
    private static let profiles = [WeatherProfile.sunrise, .sunset, .night]
    private var section: Binding<Int> {
        Binding { Self.profiles.firstIndex(of: profile) ?? 0 } set: { profile = Self.profiles[$0] }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DateNavigator()
                    .padding(.bottom, compact ? 5 : 10)
                ForecastWarning()
                if weather.dailyScores.isEmpty {
                    emptyForecast
                } else {
                    comparison
                }
                if weather.forecast != nil {
                    ForecastFooter()
                }
            }
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, Theme.spacingXL)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.always)
        .refreshable { await weather.refresh(at: location) }
        .navigationDestination(for: WeekDetail.self) { target in
            ForecastDetailPage(target: target)
        }
        .observatoryPage("Week", mapBody: profile.isSunEvent ? .sun : .moon)
    }

    @ViewBuilder
    private var comparison: some View {
        let selectedDate = plan.isLive ? nil : plan.date(in: zone)
        let week = WeekComparison(days: weather.dailyScores, profile: profile, selectedDate: selectedDate, zone: zone)
        if let selectedDate, week.selectedID == nil {
            Text("No remaining forecast windows for \(Formatting.formatDateShort(selectedDate, timeZone: zone)).")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)
                .padding(.bottom, Theme.spacingSM)
        }

        if let best = week.best, let window = best.window {
            let day = Formatting.string(from: window.bestTime, pattern: "EEE, MMM d", timeZone: zone)
            let time = Formatting.formatForecastTime(window.bestTime, format: settings.timeFormat, timeZone: zone)
            let detail = Formatting.repeatedTimeOffset(at: window.bestTime, in: zone) == nil
                ? "\(day) at \(time)"
                : Formatting.formatDateTime(window.bestTime, format: settings.timeFormat, timeZone: zone)
            let title = "Best \(profile.rawValue)"
            NavigationLink(value: destination(for: best)) {
                ObservatoryDial(
                    title: title, symbol: profile.symbol,
                    value: "\(window.score)", suffix: "/100", detail: detail,
                    progress: Double(window.score) / 100, accent: accent, isScore: true
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title), \(day) at \(time)")
            .accessibilityValue("\(window.score) out of 100, \(window.conditions.rating)")
            .accessibilityHint("Shows conditions and map planning")
        } else {
            Label(profile.isSunEvent ? "No upcoming \(profile.rawValue)s" : "No upcoming night hours", systemImage: "calendar.badge.clock")
                .font(.headline)
                .foregroundStyle(Theme.mutedForeground)
                .padding(.vertical, Theme.spacingXL)
        }

        SectionPicker(titles: Self.profiles.map(\.label), selection: section)
            .padding(.top, compact ? 12 : 21)
            .padding(.bottom, compact ? 4 : 11)

        ForEach(week.rows) { row in
            let selected = row.id == week.selectedID
            NavigationLink(value: destination(for: row)) {
                WeekRow(row: row, profile: profile, accent: accent, isBest: row.id == week.best?.id)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: Theme.radiusSM)
                                .fill(accent.opacity(0.13))
                                .padding(.horizontal, -Theme.spacingSM)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("weekRow")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint("Shows conditions and map planning")

            if row.id != week.rows.last?.id {
                Rectangle().fill(Theme.hairline).frame(height: 0.6)
            }
        }
    }

    private func destination(for row: WeekComparison.Row) -> WeekDetail {
        WeekDetail(coordinateKey: location.coordinateKey, dayID: row.id, profile: row.window?.profile ?? row.day.bestProfile)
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
                Button("Try again") { Task { await weather.refresh(at: location) } }
            }
        } else {
            ContentUnavailableView(
                "No remaining windows", systemImage: "calendar.badge.clock",
                description: Text("This forecast has no upcoming sunrise, sunset or night hours for this location.")
            )
        }
    }
}

struct ForecastDetailPage: View {
    let target: WeekDetail
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather

    var body: some View {
        ScrollView {
            if target.coordinateKey == location.coordinateKey,
               let day = weather.dailyScores.first(where: { $0.id == target.dayID }) {
                VStack(spacing: Theme.spacingSM) {
                    ForecastWarning()
                    DayScoreCard(day: day, initialProfile: target.profile)
                    ForecastFooter()
                }
                .padding(Theme.pageInset)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(
                    "Forecast has changed", systemImage: "calendar.badge.clock",
                    description: Text("Check Week for the available hours at this location.")
                )
            }
        }
        .refreshable { await weather.refresh(at: location) }
        .background(Theme.background)
        .navigationTitle("Conditions")
        .navigationSubtitle(location.displayName)
        .toolbarTitleDisplayMode(.inline)
    }
}

struct ForecastWarning: View {
    @Environment(WeatherStore.self) private var weather
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationStore.self) private var location

    var body: some View {
        if let message = weather.forecastWarning(format: settings.timeFormat, timeZone: location.timeZone) {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(Theme.scoreFair)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Theme.spacingSM)
        }
    }
}

struct ForecastFooter: View {
    @Environment(WeatherStore.self) private var weather
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationStore.self) private var location
    private var zone: TimeZone { location.timeZone }

    var body: some View {
        HStack(spacing: Theme.spacingSM) {
            VStack(alignment: .leading, spacing: 0) {
                if let date = weather.lastUpdated, weather.error == nil, !weather.isStale {
                    let timestamp = Formatting.formatDateTime(date, format: settings.timeFormat, timeZone: zone)
                    Text("Updated \(timestamp)")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                }
                ForecastCredit()
            }
            Spacer(minLength: 0)
            Button {
                Task { await weather.refresh(at: location) }
            } label: {
                Group {
                    if weather.isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .disabled(weather.isLoading)
            .accessibilityLabel(weather.isLoading ? "Refreshing forecast" : "Refresh forecast")
        }
        .padding(.top, Theme.spacingLG)
    }
}

/// Open-Meteo's licence asks for a link wherever its data is shown and a note of what was changed.
struct ForecastCredit: View {
    var body: some View {
        Link(destination: URL(string: "https://open-meteo.com/")!) {
            Text("Weather data by \(Text("Open-Meteo.com").underline()). Scores calculated by PhotoPro.")
                .font(.caption2)
                .foregroundStyle(Theme.mutedForeground)
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }
}

extension WeatherStore {
    func refresh(at location: LocationStore) async {
        await fetchForecast(
            latitude: location.latitude, longitude: location.longitude, force: true,
            timeZone: location.timeZoneIdentifier.flatMap(TimeZone.init(identifier:))
        )
    }
}
