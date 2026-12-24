import Foundation

struct ScoringPreset: Identifiable, Codable, Equatable, Sendable {
    static let standard = ScoringPreset(id: "photopro", name: "PhotoPro")
    let id: String
    var name: String
    var rules: ScoringRules

    init(id: String = UUID().uuidString, name: String, rules: ScoringRules = .standard) {
        self.id = id
        self.name = name
        self.rules = rules
    }

    var isStandard: Bool { id == Self.standard.id }
    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
}
