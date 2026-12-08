import Foundation

/// Static NBA reference data (TRD Section 16.3.4). Names and abbreviations only — no logos or
/// official team colors (TRD Section 16.3.9).
struct NBATeam: Sendable, Hashable, Identifiable {
    enum Conference: String, Sendable { case east, west }

    let code: String
    let city: String
    let name: String
    let conference: Conference

    var id: String { code }
    var fullName: String { "\(city) \(name)" }

    /// Looks up a team by code, accepting common alternate abbreviations used by providers
    /// ("GS", "BRK", "PHO", lowercase Polymarket codes…).
    static func team(code: String) -> NBATeam? {
        let upper = code.uppercased()
        let canonical = aliases[upper] ?? upper
        return byCode[canonical]
    }

    /// The canonical code for a provider code, or the input uppercased when unknown.
    static func canonicalCode(_ code: String) -> String {
        team(code: code)?.code ?? code.uppercased()
    }

    static let all: [NBATeam] = [
        NBATeam(code: "ATL", city: "Atlanta", name: "Hawks", conference: .east),
        NBATeam(code: "BOS", city: "Boston", name: "Celtics", conference: .east),
        NBATeam(code: "BKN", city: "Brooklyn", name: "Nets", conference: .east),
        NBATeam(code: "CHA", city: "Charlotte", name: "Hornets", conference: .east),
        NBATeam(code: "CHI", city: "Chicago", name: "Bulls", conference: .east),
        NBATeam(code: "CLE", city: "Cleveland", name: "Cavaliers", conference: .east),
        NBATeam(code: "DAL", city: "Dallas", name: "Mavericks", conference: .west),
        NBATeam(code: "DEN", city: "Denver", name: "Nuggets", conference: .west),
        NBATeam(code: "DET", city: "Detroit", name: "Pistons", conference: .east),
        NBATeam(code: "GSW", city: "Golden State", name: "Warriors", conference: .west),
        NBATeam(code: "HOU", city: "Houston", name: "Rockets", conference: .west),
        NBATeam(code: "IND", city: "Indiana", name: "Pacers", conference: .east),
        NBATeam(code: "LAC", city: "LA", name: "Clippers", conference: .west),
        NBATeam(code: "LAL", city: "Los Angeles", name: "Lakers", conference: .west),
        NBATeam(code: "MEM", city: "Memphis", name: "Grizzlies", conference: .west),
        NBATeam(code: "MIA", city: "Miami", name: "Heat", conference: .east),
        NBATeam(code: "MIL", city: "Milwaukee", name: "Bucks", conference: .east),
        NBATeam(code: "MIN", city: "Minnesota", name: "Timberwolves", conference: .west),
        NBATeam(code: "NOP", city: "New Orleans", name: "Pelicans", conference: .west),
        NBATeam(code: "NYK", city: "New York", name: "Knicks", conference: .east),
        NBATeam(code: "OKC", city: "Oklahoma City", name: "Thunder", conference: .west),
        NBATeam(code: "ORL", city: "Orlando", name: "Magic", conference: .east),
        NBATeam(code: "PHI", city: "Philadelphia", name: "76ers", conference: .east),
        NBATeam(code: "PHX", city: "Phoenix", name: "Suns", conference: .west),
        NBATeam(code: "POR", city: "Portland", name: "Trail Blazers", conference: .west),
        NBATeam(code: "SAC", city: "Sacramento", name: "Kings", conference: .west),
        NBATeam(code: "SAS", city: "San Antonio", name: "Spurs", conference: .west),
        NBATeam(code: "TOR", city: "Toronto", name: "Raptors", conference: .east),
        NBATeam(code: "UTA", city: "Utah", name: "Jazz", conference: .west),
        NBATeam(code: "WAS", city: "Washington", name: "Wizards", conference: .east),
    ]

    private static let byCode = Dictionary(uniqueKeysWithValues: all.map { ($0.code, $0) })

    private static let aliases: [String: String] = [
        "BRK": "BKN", "NJN": "BKN", "CHO": "CHA", "GS": "GSW", "NO": "NOP", "NOR": "NOP",
        "NY": "NYK", "PHO": "PHX", "SA": "SAS", "UTAH": "UTA", "UTH": "UTA", "WSH": "WAS",
    ]
}
