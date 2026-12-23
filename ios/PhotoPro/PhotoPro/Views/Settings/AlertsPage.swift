import SwiftUI

struct AlertsPage: View {
    @Environment(AlertStore.self) private var alerts
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    private func setting<Value>(_ keyPath: WritableKeyPath<AlertSettings, Value>) -> Binding<Value> {
        Binding {
            alerts.settings[keyPath: keyPath]
        } set: { value in
            alerts.update { $0[keyPath: keyPath] = value }
        }
    }

    private func isWatched(_ saved: SavedLocation) -> Binding<Bool> {
        Binding {
            alerts.settings.savedPlaceIDs.contains(saved.id)
        } set: { watched in
            alerts.update {
                if watched { $0.savedPlaceIDs.insert(saved.id) } else { $0.savedPlaceIDs.remove(saved.id) }
            }
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Alerts", isOn: Binding(
                    get: { alerts.isActive },
                    set: { on in Task { await alerts.setOn(on) } }
                ))
                .accessibilityIdentifier("alertsSwitch")
                if alerts.isAllowed == false {
                    Text("Notifications for PhotoPro are off in the iPhone's Settings.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.scoreFair)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                }
            } footer: {
                if !alerts.isActive {
                    Text("Be told about a good sunrise, sunset or night, eclipses, meteor peaks and supermoons, also while PhotoPro is closed.")
                }
            }

            if alerts.isActive {
                goodLight
                Section {
                    Toggle(isOn: setting(\.rareEvents)) {
                        title("Rare events", "Eclipses, meteor peaks and supermoons, the day before and an hour before")
                    }
                    Toggle(isOn: setting(\.goldenHour)) {
                        title("Golden hour", "30 minutes before the evening golden hour, every day")
                    }
                } footer: {
                    Text("For \(location.displayName), the place PhotoPro shows. GPS updates it only while the app is open.")
                }
            }
            countdown
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Alerts")
        .toolbarTitleDisplayMode(.inline)
        .task(id: scenePhase) { await alerts.checkPermission() }
    }

    private var countdown: some View {
        Section {
            Toggle(isOn: setting(\.countdown)) {
                title("Golden hour countdown", "On the Lock Screen and in the Dynamic Island, from 1 hour before until it ends")
            }
            .accessibilityIdentifier("countdownSwitch")
            if alerts.settings.countdown {
                if alerts.isCountdownAllowed {
                    Toggle("Mornings too", isOn: setting(\.morningCountdown))
                } else {
                    Text("Live Activities for PhotoPro are off in the iPhone's Settings.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.scoreFair)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
        } footer: {
            Text("PhotoPro plans it up to \(GoldenHourCountdown.days) days ahead each time you open the app, for \(location.displayName). iOS may leave a finished one on screen for a while. Swipe it away to remove it.")
        }
    }

    private var goodLight: some View {
        Section {
            Toggle(isOn: setting(\.goodLight)) {
                title("Good light", "About 3 hours before the best sunset or night, once a day at most")
            }
            if alerts.settings.goodLight {
                Toggle(isOn: setting(\.sunrises)) {
                    title("Sunrises too", "The evening before a good one, by \(settings.timeFormat == .twelveHour ? "8 PM" : "20:00")")
                }
                .accessibilityIdentifier("sunriseAlerts")
                Stepper(value: setting(\.minimumScore), in: AlertSettings.scoreRange, step: 5) {
                    LabeledContent("Lowest score", value: "\(alerts.settings.minimumScore)")
                }
                Toggle(isOn: setting(\.currentPlace)) {
                    title("Current place", location.displayName)
                }
                ForEach(location.savedLocations) { saved in
                    Toggle(saved.name, isOn: isWatched(saved))
                }
            }
        } footer: {
            Text("iOS decides when PhotoPro may load a new forecast in the background, so an alert can be missed. None is sent from a forecast more than a day old.")
        }
    }

    private func title(_ text: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground)
        }
    }
}
