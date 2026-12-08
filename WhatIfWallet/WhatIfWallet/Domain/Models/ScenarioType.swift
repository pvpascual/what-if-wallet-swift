import Foundation

/// Retrospective = "What if I had invested?"; prospective = "What if it hits $X?" (TRD Section 4.2).
enum ScenarioType: String, Codable, Sendable, CaseIterable, Identifiable {
    case retrospective, prospective

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .retrospective: "Retrospective"
        case .prospective: "Prospective"
        }
    }

    var question: String {
        switch self {
        case .retrospective: "What if I had invested?"
        case .prospective: "What if it hits $X?"
        }
    }
}
