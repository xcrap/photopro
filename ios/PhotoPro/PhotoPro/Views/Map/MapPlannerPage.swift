import SwiftUI
import MapKit

/// The selected day is shared across tabs. The exact preview time belongs to this map.
struct MapPlannerPage: View {
    enum Bodies: String, CaseIterable, Identifiable {
        case sun = "Sun", moon = "Moon"
        var id: String { rawValue }
        var sky: SkyPath.Body { self == .sun ? .sun : .moon }
    }

    @Environment(PlanningStore.self) private var sharedPlan
    @Environment(LocationStore.self) private var locationStore
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(HorizonStore.self) private var horizonStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let eventTime: Date?
    @State private var bodies: Bodies
    @State private var preview = MapPreview()
    @State private var tracks = Memo<MapTrack.Key, MapTrack>()
    @State private var position: MapCameraPosition = .automatic
    @State private var visibleRegion: MKCoordinateRegion?
    /// The same view on the flat map. `nil` until MapKit reports it.
    @State private var visibleRect: MKMapRect?
    @State private var metersPerPoint: Double?
    @State private var camera: MapCamera?
    /// Resets when the drag ends or the system cancels it.
    @GestureState private var dragCoordinate: CLLocationCoordinate2D?
    @State private var showImagery = false
    @State private var didCenter = false
    @State private var search = PlaceSearchModel()
    @State private var searchPresented = false

    init(initialBody: Bodies = .sun, eventTime: Date? = nil) {
        _bodies = State(initialValue: initialBody)
        self.eventTime = eventTime
    }

    private var plan: PlanningStore { preview.plan(shared: sharedPlan) }

    private var pin: CLLocationCoordinate2D {
        dragCoordinate ?? CLLocationCoordinate2D(latitude: locationStore.latitude, longitude: locationStore.longitude)
    }

    private static let defaultSpan = MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.35)

    /// Until MapKit reports the camera, estimate the scale from the region set on appear.
    private func skyRadius(mapSize: CGSize) -> Double {
        let estimate = visibleRegion.map {
            $0.span.latitudeDelta * Geodesy.earthRadius * .pi / 180 / max(1, mapSize.height)
        }
        guard let scale = metersPerPoint ?? estimate else { return 5_000 }
        return SkyPath.radius(metersPerPoint: scale, shortSide: min(mapSize.width, mapSize.height))
    }

    /// Ground scale along the screen line through the camera's centre. Unlike the visible region,
    /// it does not change with pitch, which can stretch the region out to the horizon.
    private static func metersPerPoint(_ proxy: MapProxy, around center: CLLocationCoordinate2D) -> Double? {
        guard let point = proxy.convert(center, to: .local),
              let west = proxy.convert(CGPoint(x: point.x - 50, y: point.y), from: .local),
              let east = proxy.convert(CGPoint(x: point.x + 50, y: point.y), from: .local) else { return nil }
        let meters = CLLocation(latitude: west.latitude, longitude: west.longitude)
            .distance(from: CLLocation(latitude: east.latitude, longitude: east.longitude))
        return meters > 0 ? meters / 100 : nil
    }

    var body: some View {
        let zone = locationStore.timeZone
        let plan = self.plan
        let day = PlannerDay(containing: plan.date(in: zone), in: zone)
        let time = preview.time(on: day, plan: plan)
        let ray = PlannerRays.position(bodies.sky, at: time, lat: pin.latitude, lon: pin.longitude)

        GeometryReader { geo in
            let sideBySide = geo.size.width >= 660 && geo.size.width > geo.size.height
            let size = CGSize(width: sideBySide ? geo.size.width * 0.51 : geo.size.width,
                              height: sideBySide ? geo.size.height : geo.size.height * 0.46)
            let key = MapTrack.Key(day: day, body: bodies.sky, latitude: locationStore.latitude,
                                   longitude: locationStore.longitude, radius: skyRadius(mapSize: size))
            // Built in this pass, so a Sun/Moon switch or a zoom never renders without a track.
            // While the pin moves, the day's geometry still belongs to the old spot.
            let current = dragCoordinate == nil ? tracks.value(for: key, make: MapTrack.init) : nil
            let layout = sideBySide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                map(track: current, ray: ray, radius: key.radius)
                    .frame(width: size.width, height: size.height)
                    .overlay(alignment: .bottomTrailing) {
                        Button {
                            recenter()
                        } label: {
                            Image(systemName: "location.viewfinder")
                                .font(.title3)
                                .frame(width: 44, height: 44)
                                .background(.regularMaterial, in: Circle())
                        }
                        .padding(Theme.spacingMD)
                        .accessibilityLabel("Center on the pin")
                    }
                panel(day: day, ray: ray, events: current?.events)
            }
        }
        .background(Theme.background)
        .overlay(alignment: .top) {
            // The Search key closes the suggestion list, and the message in it.
            if let message = search.feedback {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.foreground)
                    .padding(Theme.spacingMD)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous))
                    .padding(Theme.spacingMD)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle("Map")
        .navigationSubtitle(locationStore.displayName)
        .toolbarTitleDisplayMode(.inline)
        .searchable(text: $search.query, isPresented: $searchPresented,
                    placement: .navigationBarDrawer(displayMode: .always), prompt: "Search places")
        .autocorrectionDisabled()
        .searchSuggestions {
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
                    .foregroundStyle(Theme.mutedForeground)
            }
        }
        .submitsPlaceSearch(search, of: .search, apply: pick)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showImagery.toggle()
                } label: {
                    Image(systemName: showImagery ? "map" : "globe.europe.africa.fill")
                }
                .accessibilityLabel(showImagery ? "Show map" : "Show satellite imagery")
            }
        }
        .onAppear {
            guard !didCenter else { return }
            didCenter = true
            if let eventTime {
                preview.open(eventTime, in: zone, shared: sharedPlan)
            }
            let region = MKCoordinateRegion(center: pin, span: Self.defaultSpan)
            position = .region(region)
            visibleRegion = region
            search.region = region
        }
        .onDisappear { search.cancelSelection() }
        .onChange(of: searchPresented) {
            if !searchPresented { search.cancelSelection() }
        }
        .onChange(of: sharedPlan.now) { old, new in
            preview.day?.store.refresh(at: new)
            preview.keepDay(from: old, to: new, in: zone, shared: sharedPlan)
        }
        .onChange(of: preview.day?.dayChanged == true) {
            preview.applyDayChange(to: sharedPlan, in: zone)
        }
        .onChange(of: LiveState(store: ObjectIdentifier(plan), isLive: plan.isLive)) { old, new in
            // Today in the date navigator follows the clock again. Leaving the private day for
            // the shared one is not a tap on Today.
            if new.isLive, !old.isLive, new.store == old.store { preview.followClock() }
        }
        .onChange(of: locationStore.gpsStatus) {
            if locationStore.gpsStatus == .granted { recenter() }
        }
        .onChange(of: locationStore.gpsMoves) {
            // A fix refreshed on return to the app changes no status, but it moves the pin.
            recenter()
        }
        .onChange(of: MapPlace(key: locationStore.terrainKey, zone: zone)) { old, new in
            preview.placeChanged(from: old, to: new, shared: sharedPlan)
            // A place chosen elsewhere, as by an alert. A pin set on this map is in view.
            if old.key != new.key, visibleRect?.shows(pin) != true {
                visibleRect = nil
                recenter(span: Self.defaultSpan)
            }
        }
        .task(id: locationStore.terrainKey) {
            await horizonStore.load(latitude: locationStore.latitude, longitude: locationStore.longitude)
        }
    }

    private struct LiveState: Equatable {
        let store: ObjectIdentifier
        let isLive: Bool
    }

    /// Rows, the slider and the step buttons only move the time; they never change a day.
    private func show(_ time: Date) {
        preview.show(time, in: locationStore.timeZone)
    }

    // MARK: - Map

    private func map(track: MapTrack?, ray: PlannerEvent, radius: Double) -> some View {
        let body = bodies.sky
        let length = SkyPath.distance(altitude: ray.altitude ?? 0, radius: radius)
        let line = Geodesy.bearingLine(from: pin, bearing: ray.azimuth, meters: length)
        let color = PlannerColors.color(for: ray.kind)

        return MapReader { proxy in
            Map(position: $position) {
                if let track {
                    ForEach(Array(track.paths.enumerated()), id: \.offset) { _, path in
                        MapPolyline(path)
                            .stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                        MapPolyline(path)
                            .stroke((body == .sun ? PlannerColors.sunPath : PlannerColors.moonPath).opacity(0.9),
                                    style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    }
                    ForEach(track.rays) { fixed in
                        MapPolyline(fixed.path)
                            .stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        MapPolyline(fixed.path)
                            .stroke(PlannerColors.color(for: fixed.event.kind), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                }

                if ray.isDashed {
                    // A continuous dark casing keeps the dashes readable on satellite imagery.
                    MapPolyline(coordinates: line)
                        .stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    MapPolyline(coordinates: line)
                        .stroke(color.opacity(0.9), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [7, 6]))
                } else {
                    MapPolyline(coordinates: line)
                        .stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    MapPolyline(coordinates: line)
                        .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }

                if let track {
                    ForEach(track.rays) { fixed in
                        Annotation(fixed.event.label, coordinate: fixed.label, anchor: .center) {
                            rayLabel(fixed.event)
                        }
                        .annotationTitles(.hidden)
                    }
                }

                if !ray.isDashed, let disc = line.last {
                    Annotation(ray.label, coordinate: disc, anchor: .center) {
                        Circle()
                            .fill(body == .sun ? PlannerColors.sunDisc : PlannerColors.moonDisc)
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 2))
                            .allowsHitTesting(false)
                    }
                    .annotationTitles(.hidden)
                }

                Annotation("Selected location", coordinate: pin, anchor: .center) {
                    pinView
                        .gesture(
                            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                                .updating($dragCoordinate) { value, state, _ in
                                    state = proxy.convert(value.location, from: .global)
                                }
                                .onEnded { value in
                                    if let coordinate = proxy.convert(value.location, from: .global) {
                                        commit(coordinate)
                                    }
                                }
                        )
                }
                .annotationTitles(.hidden)
            }
            .mapStyle(showImagery
                      ? .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)
                      : .standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .environment(\.colorScheme, .dark)
            .onMapCameraChange(frequency: .onEnd) { context in
                visibleRegion = context.region
                visibleRect = context.rect
                camera = context.camera
                search.region = context.region
                if let scale = Self.metersPerPoint(proxy, around: context.camera.centerCoordinate) {
                    metersPerPoint = scale
                }
            }
            // Simultaneous, like the long-press: a plain onTapGesture loses to MapKit's own gestures.
            .simultaneousGesture(
                SpatialTapGesture(count: 2, coordinateSpace: .local)
                    .onEnded { value in
                        if let coordinate = proxy.convert(value.location, from: .local) {
                            commit(coordinate)
                        }
                    }
            )
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.5)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                    .onEnded { value in
                        if case .second(true, let drag?) = value,
                           let coordinate = proxy.convert(drag.location, from: .local) {
                            commit(coordinate)
                        }
                    }
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Map at \(locationStore.displayName)")
            .accessibilityHint("Search for a place, choose a saved spot or drag the pin.")
        }
    }

    /// The time of a rise or set, on its line. The rows in the panel carry it for VoiceOver.
    private func rayLabel(_ event: PlannerEvent) -> some View {
        HStack(spacing: Theme.spacingXS) {
            Image(systemName: event.kind.symbol)
            Text(Formatting.formatTime(event.time, format: settingsStore.timeFormat, timeZone: locationStore.timeZone))
        }
        .font(.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(.black)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(PlannerColors.color(for: event.kind), in: Capsule())
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var pinView: some View {
        // A red ring, so the spot never looks like the sun or moon disc.
        ZStack {
            Circle()
                .strokeBorder(Color.white.opacity(0.7), lineWidth: 2)
                .frame(width: 24, height: 24)
            Circle()
                .strokeBorder(Color(red: 0.94, green: 0.27, blue: 0.27), lineWidth: 3)
                .frame(width: 20, height: 20)
        }
        .frame(width: 44, height: 44)
        .contentShape(Circle())
        .accessibilityLabel("Location pin")
        .accessibilityHint("Drag to move the location")
    }

    /// Without a span, keep the zoom, heading and tilt. The visible region of a tilted camera
    /// reaches towards the horizon, so its span would zoom far out.
    private func recenter(span: MKCoordinateSpan? = nil) {
        withAnimation(reduceMotion ? nil : .default) {
            if span == nil, let camera {
                position = .camera(MapCamera(centerCoordinate: pin, distance: camera.distance,
                                             heading: camera.heading, pitch: camera.pitch))
            } else {
                position = .region(MKCoordinateRegion(center: pin, span: span ?? visibleRegion?.span ?? Self.defaultSpan))
            }
        }
    }

    private func pick(_ place: PlaceResult) {
        guard searchPresented else { return }
        locationStore.useSearchedPlace(place)
        search.clear()
        searchPresented = false
        recenter(span: Self.defaultSpan)
    }

    private func commit(_ coordinate: CLLocationCoordinate2D) {
        guard CLLocationCoordinate2DIsValid(coordinate) else { return }
        locationStore.useMapPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    // MARK: - Panel

    private func panel(day: PlannerDay, ray: PlannerEvent, events: [PlannerEvent]?) -> some View {
        ScrollView {
            VStack(spacing: Theme.spacingSM) {
                Picker("Show", selection: $bodies) {
                    ForEach(Bodies.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                DateNavigator()
                    .environment(plan)
                MapTimeControl(
                    day: day, ray: ray, isLive: plan.isLive && preview.instant == nil, isDraggingPin: dragCoordinate != nil,
                    bodyType: bodies.sky, events: events ?? [], preview: show, resume: { preview.resume(sharedPlan) }
                )
                MapSpotControls { recenter(span: Self.defaultSpan) }
                    .padding(.vertical, Theme.spacingMD)
                directions(events, day: day)
                Text("Elevation data excludes trees and buildings. Clearance uses the upper edge of the disc.")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, Theme.spacingLG)
            .padding(.vertical, Theme.spacingMD)
        }
        .frame(maxWidth: .infinity)
    }

    private func directions(_ events: [PlannerEvent]?, day: PlannerDay) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacingSM) {
            Label(bodies.rawValue, systemImage: bodies == .sun ? "sun.max.fill" : "moon.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(bodies == .sun ? Theme.sunAccent : Theme.moonAccent)

            if let events {
                ForEach(events) { event in
                    Button {
                        show(event.time)
                    } label: {
                        HStack(spacing: Theme.spacingMD) {
                            LegendSwatch(color: PlannerColors.color(for: event.kind), dashed: false)
                            VStack(alignment: .leading, spacing: Theme.spacingXS) {
                                Text(event.label)
                                    .font(.subheadline)
                                Text(Formatting.formatTime(event.time, format: settingsStore.timeFormat, timeZone: day.timeZone))
                                    .font(Theme.captionFont.monospacedDigit())
                                    .foregroundStyle(Theme.mutedForeground)
                            }
                            Spacer(minLength: 0)
                            Text(Formatting.formatAzimuth(event.azimuth))
                                .font(.subheadline.weight(.medium).monospacedDigit())
                            Image(systemName: "scope")
                                .foregroundStyle(Theme.primary)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(Theme.foreground)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Preview this event on the map")
                    .accessibilityIdentifier("mapEvent.\(event.kind.rawValue)")
                }
                if events.isEmpty {
                    if bodies == .sun,
                       let message = SunCalculator.getSunTimes(date: day.start, lat: pin.latitude, lon: pin.longitude, timeZone: day.timeZone).polarState.message {
                        PolarNotice(message: message)
                    } else if bodies == .moon {
                        Text("No moonrise or moonset this day.")
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                }
            }

            Divider()
            Label("Over the real horizon", systemImage: "mountain.2.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.mutedForeground)
            switch horizonStore.state(for: locationStore.terrainKey) {
            case .idle, .loading:
                ProgressView("Reading terrain…")
                    .font(Theme.captionFont)
            case .failed:
                TerrainUnavailableView()
            case .loaded(let profile):
                TerrainDayRows(
                    profile: profile, day: day.start, timeZone: day.timeZone,
                    timeFormat: settingsStore.timeFormat, parts: [bodies == .sun ? .sun : .moon]
                )
            }
        }
        .surfaceCard(accent: bodies == .sun ? Theme.sunAccent : Theme.moonAccent)
    }
}

/// Opening an event on another day must not replace the day under the Back
/// button. Only an explicit day change, including Today, updates the shared plan.
@MainActor
struct MapPreviewDay {
    let store: PlanningStore
    private let originalDay: DateComponents?

    init(time: Date, in zone: TimeZone, now: Date) {
        store = PlanningStore(now: now)
        store.select(time, in: zone)
        originalDay = store.pinnedDay
    }

    var dayChanged: Bool {
        store.pinnedDay != originalDay
    }

    func apply(to plan: PlanningStore, in zone: TimeZone) {
        guard dayChanged else { return }
        if store.isLive {
            plan.today()
        } else {
            plan.select(store.date(in: zone), in: zone)
        }
    }
}

extension MKMapRect {
    /// Exact on a zoomed-out or tilted map too, where a region in degrees leaves out some of the corners.
    func shows(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let point = MKMapPoint(coordinate), world = MKMapSize.world.width
        // A view across 180° goes on past the edge of the flat map.
        return [-world, 0, world].contains { contains(MKMapPoint(x: point.x + $0, y: point.y)) }
    }
}

struct MapPlace: Equatable {
    let key: TerrainKey
    let zone: TimeZone
}

/// The map's own time. The day comes from the shared plan, or from a private day when an event
/// opens on another date. Showing a time (an event row, the slider, the step buttons) never
/// re-pins either day: only the date navigator, Today and Now change it.
@MainActor
struct MapPreview {
    private(set) var day: MapPreviewDay?
    private(set) var instant: (time: Date, zone: TimeZone)?
    /// The pin moved after the time was chosen, so only its clock time still counts.
    private var hasMoved = false

    func plan(shared: PlanningStore) -> PlanningStore { day?.store ?? shared }

    /// An event from another screen. On the shared day it needs no private day.
    mutating func open(_ time: Date, in zone: TimeZone, shared: PlanningStore) {
        if !AstroDateHelper.isSameDay(time, shared.date(in: zone), in: zone) {
            day = MapPreviewDay(time: time, in: zone, now: shared.now)
        }
        show(time, in: zone)
    }

    mutating func show(_ time: Date, in zone: TimeZone) {
        instant = (time, zone)
        hasMoved = false
    }

    /// The zone of a place can become known after a time was chosen there. That time is an instant:
    /// it stays, and its day follows the zone.
    mutating func placeChanged(from old: MapPlace, to new: MapPlace, shared: PlanningStore) {
        guard old.key == new.key else {
            hasMoved = true
            return
        }
        let shownDay = PlannerDay(containing: plan(shared: shared).date(in: old.zone), in: old.zone)
        guard let time = instant?.time, !hasMoved, shownDay.contains(time) else { return }
        day = nil
        open(time, in: new.zone, shared: shared)
    }

    /// The shown instant, kept by clock time on another day; otherwise the plan's own time.
    func time(on day: PlannerDay, plan: PlanningStore) -> Date {
        instant.map { day.matching($0.time, from: $0.zone) } ?? plan.date(in: day.timeZone)
    }

    /// Midnight passed while a chosen time was showing on the live day. That time belongs to the
    /// day it was chosen on, so keep that day as a private one, as an event on another day has.
    mutating func keepDay(from old: Date, to new: Date, in zone: TimeZone, shared: PlanningStore) {
        guard day == nil, instant != nil, shared.isLive, !AstroDateHelper.isSameDay(old, new, in: zone) else { return }
        day = MapPreviewDay(time: old, in: zone, now: new)
    }

    /// Today: follow the clock again.
    mutating func followClock() {
        instant = nil
    }

    /// Now: follow the clock on the current day, on every tab.
    mutating func resume(_ shared: PlanningStore) {
        day = nil
        instant = nil
        shared.today()
    }

    /// A day picked in the private date navigator replaces the shared day.
    mutating func applyDayChange(to shared: PlanningStore, in zone: TimeZone) {
        guard let day, day.dayChanged else { return }
        day.apply(to: shared, in: zone)
        self.day = nil
    }
}

/// MapKit geometry is reused across slider changes and live clock ticks.
private struct MapTrack {
    struct Key: Equatable {
        let day: PlannerDay
        let body: SkyPath.Body
        let latitude: Double
        let longitude: Double
        let radius: Double
    }

    struct Ray: Identifiable {
        let event: PlannerEvent
        let path: MKPolyline
        /// Where the time stands on the line (see `SkyPath.labelShares`).
        let label: CLLocationCoordinate2D
        var id: String { event.id }
    }

    let paths: [MKPolyline]
    let rays: [Ray]
    var events: [PlannerEvent] { rays.map(\.event) }

    init(_ key: Key) {
        let pin = CLLocationCoordinate2D(latitude: key.latitude, longitude: key.longitude)
        let runs = SkyPath.runs(key.body, from: key.day.start, to: key.day.end, lat: key.latitude, lon: key.longitude)
        paths = runs.map { run in
            let points = run.map { point in
                Geodesy.destination(from: pin, bearing: point.azimuth,
                                    meters: SkyPath.distance(altitude: point.altitude, radius: key.radius))
            }
            return MKPolyline(coordinates: points, count: points.count)
        }
        let events = PlannerRays.events(key.body, day: key.day, lat: key.latitude, lon: key.longitude)
        rays = zip(events, SkyPath.labelShares(azimuths: events.map(\.azimuth))).map { event, share in
            let points = Geodesy.bearingLine(from: pin, bearing: event.azimuth, meters: key.radius)
            return Ray(event: event, path: MKPolyline(coordinates: points, count: points.count),
                       label: Geodesy.destination(from: pin, bearing: event.azimuth, meters: key.radius * share))
        }
    }
}

/// Legend swatch: a short solid or dashed line in the ray colour.
struct LegendSwatch: View {
    let color: Color
    let dashed: Bool

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 6))
            path.addLine(to: CGPoint(x: 22, y: 6))
        }
        .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: dashed ? [4, 3] : []))
        .frame(width: 22, height: 12)
        .accessibilityHidden(true)
    }
}
