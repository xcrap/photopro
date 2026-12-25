import SwiftUI

struct SettingsPage: View {
    @Environment(LocationStore.self) private var locationStore
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AlertStore.self) private var alertStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    private var stores = AppStores()
    @State private var locationForm: LocationForm?
    @State private var manualLat = ""
    @State private var manualLon = ""
    @State private var search = PlaceSearchModel()
    @State private var placeToSave: PlaceResult?
    @FocusState private var searchFocused: Bool

    var body: some View {
        Form {
            // MARK: - Search
            Section {
                TextField("Search places", text: $search.query)
                    .focused($searchFocused)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .submitsPlaceSearch(search, of: .text, apply: pick)
                ForEach(search.suggestions) { suggestion in
                    Button {
                        search.resolve(suggestion, in: locationStore, apply: pick)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.title)
                                .foregroundStyle(Theme.foreground)
                            if !suggestion.subtitle.isEmpty {
                                Text(suggestion.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(Theme.mutedForeground)
                            }
                        }
                    }
                    .disabled(search.isSearching)
                }
                if let message = search.feedback {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(search.errorMessage == nil ? Theme.mutedForeground : Theme.destructive)
                }
            } header: {
                Text("Find a Place")
            }

            // MARK: - Location
            Section("Location") {
                Toggle("Use GPS", isOn: Binding(
                    get: { locationStore.gpsEnabled },
                    set: { locationStore.setGpsEnabled($0) }
                ))

                GpsStatusBadge()
                if locationStore.gpsStatus == .denied {
                    Button("Open location settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                } else if locationStore.gpsStatus == .error {
                    Button("Try GPS again") { locationStore.requestLocation() }
                }

                LabeledContent("Latitude", value: String(format: "%.4f°", locationStore.latitude))
                LabeledContent("Longitude", value: String(format: "%.4f°", locationStore.longitude))
                LabeledContent(locationStore.timeZoneIdentifier == nil ? "Device time zone" : "Time zone",
                               value: locationStore.timeZone.identifier)

                if !locationStore.gpsEnabled {
                    VStack(alignment: .leading, spacing: 6) {
                        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                        layout {
                            TextField("Latitude", text: $manualLat)
                                .coordinateField()
                            TextField("Longitude", text: $manualLon)
                                .coordinateField()
                            Button("Set") {
                                if let coordinate = CoordinateInput.validated(latitude: manualLat, longitude: manualLon) {
                                    locationStore.useManualCoordinates(latitude: coordinate.latitude, longitude: coordinate.longitude)
                                }
                            }
                            .disabled(CoordinateInput.validated(latitude: manualLat, longitude: manualLon) == nil)
                        }
                        CoordinateErrors(latitude: manualLat, longitude: manualLon)
                    }
                }
            }

            // MARK: - Saved Locations
            Section("Saved Locations") {
                ForEach(locationStore.savedLocations) { saved in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(saved.name)
                                .font(.subheadline)
                            Text("\(String(format: "%.4f", saved.latitude)), \(String(format: "%.4f", saved.longitude))")
                                .font(.caption)
                                .foregroundStyle(Theme.mutedForeground)
                        }
                        Spacer()
                        Button("Use") {
                            locationStore.useSavedLocation(saved)
                        }
                        .font(.caption.weight(.medium))
                        .accessibilityLabel("Use \(saved.name)")
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        // The app's own tint would replace the red of a destructive button.
                        deleteButton(saved).tint(Theme.destructive)
                        editButton(saved).tint(Theme.secondary)
                    }
                    .contextMenu {
                        editButton(saved)
                        deleteButton(saved)
                    }
                }

                Button {
                    locationForm = .add
                } label: {
                    Label("Add Location", systemImage: "plus")
                }

                if !locationStore.gpsEnabled || locationStore.gpsStatus == .granted {
                    let saved = locationStore.isSaved(latitude: locationStore.latitude, longitude: locationStore.longitude)
                    Button(saved ? "Saved" : "Save Current Location") {
                        locationStore.addSavedLocation(
                            name: locationStore.displayName,
                            latitude: locationStore.latitude,
                            longitude: locationStore.longitude,
                            timeZoneIdentifier: locationStore.coordinateTimeZoneIdentifier
                        )
                    }
                    .disabled(saved)
                }
            }

            // MARK: - Forecast
            Section("Forecast") {
                NavigationLink {
                    ScoringPresetsPage().environment(stores)
                } label: {
                    LabeledContent("Scoring Presets", value: settingsStore.activePreset.name)
                }
                .accessibilityIdentifier("scoringPresets")
                NavigationLink {
                    AlertsPage().environment(stores)
                } label: {
                    LabeledContent("Alerts", value: alertStore.isActive ? "On" : "Off")
                }
                .accessibilityIdentifier("alertSettings")
            }

            // MARK: - Display
            Section("Display") {
                Picker("Time Format", selection: Binding(
                    get: { settingsStore.timeFormat },
                    set: { settingsStore.timeFormat = $0 }
                )) {
                    ForEach(TimeFormat.allCases, id: \.self) { format in
                        Text(format.label).tag(format)
                    }
                }
            }

            // MARK: - Data Range
            Section("Data Range") {
                VStack(alignment: .leading) {
                    Text("Eclipse range in years (\(settingsStore.eclipseYearsRange))")
                    Slider(
                        value: Binding(
                            get: { Double(settingsStore.eclipseYearsRange) },
                            set: { settingsStore.setEclipseYearsRange(Int($0.rounded())) }
                        ),
                        in: 1...5,
                        step: 1
                    )
                    .accessibilityLabel("Eclipse range in years")
                    .accessibilityValue("\(settingsStore.eclipseYearsRange)")
                }
            }

            // MARK: - Privacy
            Section("Privacy") {
                ForEach(PrivacyNote.all) { note in
                    VStack(alignment: .leading, spacing: Theme.spacingXS) {
                        Text(note.title)
                        Text(note.text)
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .accessibilityElement(children: .combine)
                }
                Link("Privacy policy", destination: PrivacyNote.policy)
            }

            // MARK: - About
            Section("About") {
                LabeledContent("Version", value: Credits.appVersion)
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    Link("Weather data by Open-Meteo.com", destination: Credits.openMeteo)
                    Text("PhotoPro calculates the scores from this data.")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                }
                // Its own row, so each link has its own tap target.
                Link("Weather data licensed under CC BY 4.0", destination: Credits.ccBy4)
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    Text("Terrain data from Terrain Tiles on AWS")
                    ForEach(Credits.terrain, id: \.self) { credit in
                        Text(credit)
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    Link("Terrain data sources", destination: Credits.terrainSources)
                        .font(.caption)
                }
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    Text("Eclipse Predictions by Fred Espenak, NASA’s GSFC")
                    Link("Comet positions from JPL Horizons", destination: Credits.horizons)
                        .font(.caption)
                }
                Link("Comet magnitudes from Jonathan Shanklin’s comet prospects", destination: Credits.cometProspects)
                    .font(.caption)
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    Text("Sun and Moon calculations use SunCalc")
                    Text(Credits.sunCalcCopyright)
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                    DisclosureGroup("MIT License") {
                        Text(Credits.mitPermission)
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .font(.caption)
                    Text("SunCalc is a port of suncalc.js")
                        .padding(.top, Theme.spacingXS)
                    Text(Credits.sunCalcJSCopyright)
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                    DisclosureGroup("BSD 2-Clause License") {
                        Text(Credits.bsdNotice)
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .font(.caption)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .onDisappear { search.cancelSelection() }
        .navigationTitle("Settings")
        .toolbarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Save \(placeToSave?.name ?? "this place")?",
            isPresented: Binding(get: { placeToSave != nil }, set: { if !$0 { placeToSave = nil } }),
            titleVisibility: .visible
        ) {
            Button("Save to Saved Locations") {
                if let place = placeToSave {
                    locationStore.addSavedLocation(
                        name: place.name,
                        latitude: place.latitude,
                        longitude: place.longitude,
                        timeZoneIdentifier: place.timeZoneIdentifier ?? locationStore.coordinateTimeZoneIdentifier
                    )
                }
                placeToSave = nil
            }
            Button("Not Now", role: .cancel) { placeToSave = nil }
        } message: {
            Text("It's now the current location.")
        }
        .sheet(item: $locationForm) { form in
            LocationDialog(editingLocation: form.location) { name, lat, lon in
                form.save(name: name, latitude: lat, longitude: lon, to: locationStore)
            }
        }
    }

    private func editButton(_ saved: SavedLocation) -> some View {
        Button {
            locationForm = .edit(saved)
        } label: {
            Label("Edit", systemImage: "pencil")
        }
    }

    private func deleteButton(_ saved: SavedLocation) -> some View {
        Button(role: .destructive) {
            locationStore.removeSavedLocation(id: saved.id)
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}

// MARK: - Search

extension SettingsPage {
    /// Set the picked place as the location, then offer to save it.
    private func pick(_ place: PlaceResult) {
        locationStore.useSearchedPlace(place)
        search.clear()
        searchFocused = false
        if !locationStore.isSaved(latitude: place.latitude, longitude: place.longitude) { placeToSave = place }
    }
}

// MARK: - Privacy

/// What leaves the phone, to whom and why. Keep in step with `WeatherService`, `TerrainTiles`,
/// `PlaceSearchModel`, `LocationStore.mapKitReverseGeocode` and PrivacyInfo.xcprivacy.
private struct PrivacyNote: Identifiable {
    let title: String
    let text: String
    var id: String { title }

    /// PRIVACY.md on the main branch. App Store Connect gives the same address.
    static let policy = URL(string: "https://github.com/xcrap/photopro/blob/main/PRIVACY.md")!

    static let all = [
        PrivacyNote(title: "Forecast: Open-Meteo",
                    text: "Gets your location rounded to about 1 km, to return its weather, and that of the saved places you turn on for alerts. The widgets and alerts also ask for it while the app is closed. Its server logs may keep the coordinates for up to 90 days."),
        PrivacyNote(title: "Terrain: Amazon S3",
                    text: "Gets requests for the elevation map tiles around your location, to work out the skyline."),
        PrivacyNote(title: "Places and maps: Apple",
                    text: "Gets your place searches, the coordinates of your location and the map area you view, to find places, name them, look up their time zone and draw the map."),
        PrivacyNote(title: "On this iPhone",
                    text: "There is no account and no tracking. Saved locations and settings stay on your iPhone and in its backups.")
    ]
}

// MARK: - About

/// Version and data credits. The terrain lines are the attribution the Terrain Tiles dataset
/// requires, word for word (tilezen/joerd docs/attribution.md, Mapzen's hosted tiles).
private enum Credits {
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(version) (\(build))"
    }

    static let horizons = URL(string: "https://ssd.jpl.nasa.gov/horizons/")!
    static let cometProspects = URL(string: "https://people.ast.cam.ac.uk/~jds/")!
    static let openMeteo = URL(string: "https://open-meteo.com/")!
    static let ccBy4 = URL(string: "https://creativecommons.org/licenses/by/4.0/")!
    static let terrainSources = URL(string: "https://github.com/tilezen/joerd/blob/master/docs/attribution.md")!

    static let terrain = [
        "Mapzen",
        "ArcticDEM terrain data DEM(s) were created from DigitalGlobe, Inc., imagery and funded under National Science Foundation awards 1043681, 1559691, and 1542736;",
        "Australia terrain data © Commonwealth of Australia (Geoscience Australia) 2017;",
        "Austria terrain data © offene Daten Österreichs – Digitales Geländemodell (DGM) Österreich;",
        "Canada terrain data contains information licensed under the Open Government Licence – Canada;",
        "Europe terrain data produced using Copernicus data and information funded by the European Union - EU-DEM layers;",
        "Global ETOPO1 terrain data U.S. National Oceanic and Atmospheric Administration",
        "Mexico terrain data source: INEGI, Continental relief, 2016;",
        "New Zealand terrain data Copyright 2011 Crown copyright (c) Land Information New Zealand and the New Zealand Government (All rights reserved);",
        "Norway terrain data © Kartverket;",
        "United Kingdom terrain data © Environment Agency copyright and/or database right 2015. All rights reserved;",
        "United States 3DEP (formerly NED) and global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey."
    ]

    /// From ios/SunCalc/LICENSE.
    static let sunCalcCopyright = """
        Copyright (c) 2014 Chimani, LLC.
        Copyright (c) 2023 Alexandre Colucci
        """

    /// From the LICENSE of github.com/mourner/suncalc, the library the package was ported from.
    static let sunCalcJSCopyright = "Copyright (c) 2026, Volodymyr Agafonkin\nAll rights reserved."

    static let bsdNotice = """
        Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

        1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.

        2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

        THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
        """

    static let mitPermission = """
        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
        """
}

// MARK: - Location Dialog

/// What the location form is for. The sheet is built from this one value, so its fields and its
/// save always mean the same place.
enum LocationForm: Identifiable {
    case add
    case edit(SavedLocation)

    var id: String { location?.id ?? "add" }

    var location: SavedLocation? {
        if case .edit(let saved) = self { saved } else { nil }
    }

    @MainActor
    func save(name: String, latitude: Double, longitude: Double, to store: LocationStore) {
        switch self {
        case .add:
            store.addSavedLocation(name: name, latitude: latitude, longitude: longitude)
        case .edit(let saved):
            store.updateSavedLocation(id: saved.id, name: name, latitude: latitude, longitude: longitude)
        }
    }
}

struct LocationDialog: View {
    let editingLocation: SavedLocation?
    let onSave: (String, Double, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var latitude = ""
    @State private var longitude = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Latitude", text: $latitude)
                    .coordinateField()
                TextField("Longitude", text: $longitude)
                    .coordinateField()
                CoordinateErrors(latitude: latitude, longitude: longitude)
            }
            .navigationTitle(editingLocation == nil ? "Add Location" : "Edit Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let coordinate = CoordinateInput.validated(latitude: latitude, longitude: longitude),
                           !trimmedName.isEmpty {
                            onSave(trimmedName, coordinate.latitude, coordinate.longitude)
                            dismiss()
                        }
                    }
                    .disabled(
                        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || CoordinateInput.validated(latitude: latitude, longitude: longitude) == nil
                    )
                }
            }
        }
        .onAppear {
            if let loc = editingLocation {
                name = loc.name
                latitude = String(loc.latitude)
                longitude = String(loc.longitude)
            }
        }
    }
}

// MARK: - Coordinate Entry

private extension View {
    /// Keyboard with a minus sign and both "." and "," (parsed by `CoordinateInput`).
    func coordinateField() -> some View {
        keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
    }
}

/// Range errors for typed coordinates (shown only for non-empty fields).
private struct CoordinateErrors: View {
    let latitude: String
    let longitude: String

    var body: some View {
        let errors = [CoordinateInput.latitudeError(latitude), CoordinateInput.longitudeError(longitude)].compactMap { $0 }
        if !errors.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(errors, id: \.self) { error in
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Theme.destructive)
                }
            }
        }
    }
}
