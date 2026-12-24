import Foundation
import Observation

/// A short pin move can change the skyline even inside the same weather grid cell.
struct TerrainKey: Hashable, Sendable {
    let latitude: Double
    let longitude: Double
}

/// Terrain skylines, computed once per exact pin and reused for every date and time.
@MainActor
@Observable
final class HorizonStore {
    typealias Compute = @Sendable (Double, Double) async -> HorizonProfile

    enum State {
        case idle
        case loading
        case loaded(HorizonProfile)
        case failed
    }

    private(set) var state: State = .idle
    /// A skyline with missing tiles stays loaded while they are requested again.
    private(set) var isRetrying = false
    private var currentKey: TerrainKey?
    @ObservationIgnored private let compute: Compute
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var readers: Set<UUID> = []
    @ObservationIgnored private var cache: [TerrainKey: Entry] = [:]
    @ObservationIgnored private var order: [TerrainKey] = []
    private static let maxProfiles = 12
    /// Missing tiles are requested again on Retry, or on a later visit after this pause.
    static let retryInterval: TimeInterval = 5 * 60
    /// The level the user chose for a pin on steep ground, the latest last.
    @ObservationIgnored private var standings: [ChosenStanding]
    @ObservationIgnored private let defaults: UserDefaults
    private static let standingsKey = "photopro-standings"
    private static let maxStandings = 50

    private struct ChosenStanding: Codable {
        let latitude: Double
        let longitude: Double
        let standing: HorizonProfile.Standing
    }

    private struct Entry {
        var profile: HorizonProfile
        /// When the tiles were last requested.
        var requested: Date
    }

    init(defaults: UserDefaults = .standard, compute: @escaping Compute = { await TerrainHorizon.compute(latitude: $0, longitude: $1) }) {
        self.compute = compute
        self.defaults = defaults
        standings = defaults.data(forKey: Self.standingsKey).flatMap { try? JSONDecoder().decode([ChosenStanding].self, from: $0) } ?? []
    }

    /// The user says which level of steep ground the current pin is on. It stays so for this pin.
    func stand(_ standing: HorizonProfile.Standing) {
        guard let key = currentKey, let entry = cache[key], entry.profile.standing != standing else { return }
        let profile = entry.profile.seen(from: standing)
        guard profile.standing == standing else { return }
        standings.removeAll { $0.latitude == key.latitude && $0.longitude == key.longitude }
        standings.append(ChosenStanding(latitude: key.latitude, longitude: key.longitude, standing: standing))
        standings = standings.suffix(Self.maxStandings)
        defaults.set(try? JSONEncoder().encode(standings), forKey: Self.standingsKey)
        cache[key]?.profile = profile
        state = .loaded(profile)
    }

    /// Avoid displaying another location's result or failure while switching pins.
    func state(for key: TerrainKey) -> State {
        currentKey == key ? state : .idle
    }

    func profile(for key: TerrainKey) -> HorizonProfile? {
        if case .loaded(let profile) = state(for: key) { return profile }
        return nil
    }

    /// Sun and Map can both request the same skyline. A reader leaving only
    /// cancels the shared operation once the last reader has disappeared.
    /// A skyline with missing tiles is retried in the background, without readers,
    /// after `retryInterval` or at once with `retry`; only a location change cancels it.
    func load(latitude: Double, longitude: Double, retry: Bool = false, now: Date = Date()) async {
        guard !Task.isCancelled else { return }
        let key = TerrainKey(latitude: latitude, longitude: longitude)
        if currentKey != key {
            pending?.cancel()
            pending = nil
            readers.removeAll()
            isRetrying = false
            currentKey = key
        }
        if let cached = cache[key] {
            state = .loaded(cached.profile)
            // Keep a skyline with missing tiles on screen and request them again in the background.
            guard cached.profile.hasMissingTiles, pending == nil,
                  retry || now.timeIntervalSince(cached.requested) >= Self.retryInterval else { return }
            cache[key]?.requested = now
            isRetrying = true
            let compute = self.compute
            pending = Task(priority: retry ? .userInitiated : .utility) { [weak self] in
                let profile = await compute(latitude, longitude)
                guard !Task.isCancelled, let self, self.currentKey == key else { return }
                self.pending = nil
                self.isRetrying = false
                self.apply(profile, for: key, requested: now)
            }
            return
        }

        if pending == nil {
            state = .loading
            let compute = self.compute
            pending = Task(priority: .userInitiated) { [weak self] in
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                let profile = await compute(latitude, longitude)
                guard !Task.isCancelled, let self, self.currentKey == key else { return }
                self.pending = nil
                self.readers.removeAll()
                self.apply(profile, for: key, requested: now)
            }
        }

        guard let pending else { return }
        let reader = UUID()
        readers.insert(reader)
        await withTaskCancellationHandler {
            await pending.value
        } onCancel: {
            Task { @MainActor in
                guard self.readers.remove(reader) != nil, self.readers.isEmpty else { return }
                self.pending?.cancel()
                self.pending = nil
                self.state = .idle
            }
        }
    }

    private func apply(_ profile: HorizonProfile, for key: TerrainKey, requested: Date) {
        let profile = profile.seen(from: standings.last { $0.latitude == key.latitude && $0.longitude == key.longitude }?.standing)
        let cached = cache[key]
        guard profile.hasElevationData else {
            state = cached.map { .loaded($0.profile) } ?? .failed
            return
        }

        // Cache a degraded skyline too, so a revisit does not hide it to download again.
        // A retry replaces it only when more of its tiles have arrived.
        if let cached, profile.missingTiles >= cached.profile.missingTiles {
            state = .loaded(cached.profile)
            return
        }
        cache[key] = Entry(profile: profile, requested: requested)
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > Self.maxProfiles { cache[order.removeFirst()] = nil }
        state = .loaded(profile)
    }
}
