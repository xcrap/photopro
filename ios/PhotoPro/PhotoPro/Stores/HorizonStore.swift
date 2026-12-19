import Foundation
import Observation

/// Terrain skylines, computed once per location key (3-decimal coordinates) in a background task
/// and reused for every date and time.
@MainActor
@Observable
final class HorizonStore {
    enum State {
        case idle
        case loading
        case loaded(HorizonProfile)
        case failed
    }

    private(set) var state: State = .idle
    private var currentKey: String?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var readers: Set<UUID> = []
    @ObservationIgnored private var cache: [String: HorizonProfile] = [:]
    @ObservationIgnored private var order: [String] = []
    private static let maxProfiles = 12

    /// Avoid displaying another location's result or failure while switching pins.
    func state(for key: String) -> State {
        currentKey == key ? state : .idle
    }

    func profile(for key: String) -> HorizonProfile? {
        if case .loaded(let profile) = state(for: key) { return profile }
        return nil
    }

    /// Sun and Map can both request the same skyline. A reader leaving only
    /// cancels the shared operation once the last reader has disappeared.
    func load(latitude: Double, longitude: Double) async {
        guard !Task.isCancelled else { return }
        let key = LocationKey.make(latitude: latitude, longitude: longitude)
        if currentKey != key {
            pending?.cancel()
            pending = nil
            readers.removeAll()
            currentKey = key
        }
        if let cached = cache[key] {
            state = .loaded(cached)
            return
        }

        if pending == nil {
            state = .loading
            pending = Task(priority: .userInitiated) { [weak self] in
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                let profile = await TerrainHorizon.compute(latitude: latitude, longitude: longitude)
                guard !Task.isCancelled, let self, self.currentKey == key else { return }
                self.pending = nil
                self.readers.removeAll()
                self.apply(profile, for: key)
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

    private func apply(_ profile: HorizonProfile, for key: String) {
        guard profile.hasElevationData else {
            state = .failed
            return
        }

        // Retain successful tiles in the tile cache, but let a later visit or a
        // retry request missing tiles instead of reusing a degraded skyline.
        if !profile.hasMissingTiles {
            cache[key] = profile
            order.append(key)
            while order.count > Self.maxProfiles { cache[order.removeFirst()] = nil }
        }
        state = .loaded(profile)
    }
}
