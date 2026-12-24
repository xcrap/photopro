import SwiftUI

/// Keep the spot exact when saving. Rounded coordinates are only for display.
struct MapSpotControls: View {
    @Environment(LocationStore.self) private var location
    @Environment(\.openURL) private var openURL
    @State private var draft: (latitude: Double, longitude: Double, timeZoneIdentifier: String?)?
    @State private var spotName = ""
    @State private var namingSpot = false

    let recenter: () -> Void

    private var savedSpot: SavedLocation? {
        location.savedLocations.first {
            $0.latitude == location.latitude && $0.longitude == location.longitude
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacingSM) {
            Text(savedSpot?.name ?? location.displayName)
                .font(.headline)
                .foregroundStyle(Theme.foreground)
            Text(String(format: "%.5f, %.5f", location.latitude, location.longitude) + " · " + location.timeZone.identifier)
                .font(Theme.captionFont.monospacedDigit())
                .foregroundStyle(Theme.mutedForeground)
            ViewThatFits(in: .horizontal) {
                HStack { actions }.fixedSize(horizontal: true, vertical: false)
                HStack { actions }.labelStyle(.titleOnly).fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { actions }
            }
            .font(.subheadline)
            .buttonStyle(.bordered)
            .controlSize(.regular)
            if location.gpsEnabled {
                switch location.gpsStatus {
                case .denied:
                    Label("Location access is off. Times still use the pin.", systemImage: "location.slash")
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.scoreFair)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .frame(minHeight: 44)
                case .error:
                    Label("GPS unavailable. The pin has not moved. Tap Use GPS to retry.", systemImage: "location.slash")
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.scoreFair)
                default:
                    EmptyView()
                }
            }
            Text("Double tap, touch and hold, or drag the pin to change the location for all screens.")
                .font(Theme.captionFont)
                .foregroundStyle(Theme.mutedForeground)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alert("Save spot", isPresented: $namingSpot) {
            TextField("Spot name", text: $spotName)
            Button("Cancel", role: .cancel) { draft = nil }
            Button("Save") {
                guard let draft else { return }
                let isHere = draft.latitude == location.latitude && draft.longitude == location.longitude
                location.addSavedLocation(
                    name: spotName.trimmingCharacters(in: .whitespacesAndNewlines),
                    latitude: draft.latitude,
                    longitude: draft.longitude,
                    // The zone may have been found while the name was typed.
                    timeZoneIdentifier: draft.timeZoneIdentifier ?? (isHere ? location.coordinateTimeZoneIdentifier : nil)
                )
                self.draft = nil
            }
            .disabled(spotName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    @ViewBuilder private var actions: some View {
        Button {
            spotName = location.displayName
            draft = (location.latitude, location.longitude, location.coordinateTimeZoneIdentifier)
            namingSpot = true
        } label: {
            Label(savedSpot == nil ? "Save spot" : "Saved", systemImage: savedSpot == nil ? "bookmark" : "bookmark.fill")
                .frame(minHeight: 32)
        }
        .disabled(savedSpot != nil || location.gpsStatus == .requesting)

        Menu {
            ForEach(location.savedLocations) { spot in
                Button {
                    location.useSavedLocation(spot)
                    recenter()
                } label: {
                    if spot.id == savedSpot?.id {
                        Label(spot.name, systemImage: "checkmark")
                    } else {
                        Text(spot.name)
                    }
                }
            }
        } label: {
            Label("Spots", systemImage: "list.bullet")
                .frame(minHeight: 32)
        }
        .accessibilityLabel("Saved spots")
        .disabled(location.savedLocations.isEmpty)

        Button {
            location.setGpsEnabled(true)
        } label: {
            Label(location.gpsStatus == .requesting ? "Locating…" : "Use GPS",
                  systemImage: location.gpsStatus == .granted ? "location.fill" : "location")
                .frame(minHeight: 32)
        }
        .disabled(location.gpsStatus == .requesting)
    }
}
