import SwiftUI

/// A score the game celebrates: a hundred thousand, a quarter of a million,
/// half a million and a million. The celebration holds the field for a breather
/// so a run never ends on a tile that fell behind a popup, and the field starts
/// with clear room when the run comes back.
enum ScoreMilestone: Int, CaseIterable, Identifiable, Hashable {
    case hundredThousand = 100_000
    case quarterMillion = 250_000
    case halfMillion = 500_000
    case million = 1_000_000

    var id: Int { rawValue }

    /// The score the celebration shouts, in the game's own type.
    var headline: String {
        switch self {
        case .hundredThousand: "100,000!"
        case .quarterMillion: "250,000!"
        case .halfMillion: "500,000!"
        case .million: "1,000,000!"
        }
    }

    var title: String {
        switch self {
        case .hundredThousand: "HUNDRED THOUSAND!"
        case .quarterMillion: "QUARTER MILLION!"
        case .halfMillion: "HALF A MILLION!"
        case .million: "ONE MILLION!"
        }
    }

    var subtitle: String {
        switch self {
        case .hundredThousand: "A hundred thousand points, and the field keeps falling."
        case .quarterMillion: "A quarter of a million! Enjoy the breather."
        case .halfMillion: "Half a million! Have a longer breather."
        case .million: "You did it! A million points. Take a minute."
        }
    }

    /// The breather the celebration gives, in seconds. The field is cleared and
    /// nothing falls for it, so the celebration never costs the run it
    /// celebrates. A hundred thousand lets the run carry on, so it holds nothing.
    var breatherSeconds: Double {
        switch self {
        case .hundredThousand: 2.4
        case .quarterMillion: 2
        case .halfMillion: 10
        case .million: 30
        }
    }

    /// True while the game holds the run for the celebration's breather.
    var holdsTheRun: Bool { self != .hundredThousand }

    /// How many claps the burst throws: more energy with every milestone.
    var claps: Int {
        switch self {
        case .hundredThousand: 2
        case .quarterMillion: 3
        case .halfMillion: 5
        case .million: 7
        }
    }

    var accent: Color {
        switch self {
        case .hundredThousand: ArcadePalette.yellow
        case .quarterMillion: ArcadePalette.orange
        case .halfMillion: ArcadePalette.pink
        case .million: ArcadePalette.lime
        }
    }
}
