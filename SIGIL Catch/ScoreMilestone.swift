import SwiftUI

/// A score the game celebrates on the sane 10/5 scale: a hundred, 250,
/// 500 and a thousand. The celebration holds the field for a breather
/// so a run never ends on a tile that fell behind a popup, and the field starts
/// with clear room when the run comes back.
enum ScoreMilestone: Int, CaseIterable, Identifiable, Hashable {
    case hundred = 100
    case twoFifty = 250
    case fiveHundred = 500
    case thousand = 1_000

    var id: Int { rawValue }

    /// The score the celebration shouts, in the game's own type.
    var headline: String {
        switch self {
        case .hundred: "100!"
        case .twoFifty: "250!"
        case .fiveHundred: "500!"
        case .thousand: "1,000!"
        }
    }

    var title: String {
        switch self {
        case .hundred: "ONE HUNDRED!"
        case .twoFifty: "250!"
        case .fiveHundred: "500!"
        case .thousand: "ONE THOUSAND!"
        }
    }

    var subtitle: String {
        switch self {
        case .hundred: "A hundred points, and the field keeps falling."
        case .twoFifty: "250 points! Enjoy the breather."
        case .fiveHundred: "500 points! Have a longer breather."
        case .thousand: "You did it! A thousand points. Take a minute."
        }
    }

    /// The breather the celebration gives, in seconds. The field is cleared and
    /// nothing falls for it, so the celebration never costs the run it
    /// celebrates. A hundred lets the run carry on, so it holds nothing.
    var breatherSeconds: Double {
        switch self {
        case .hundred: 0
        case .twoFifty: 2
        case .fiveHundred: 3
        case .thousand: 5
        }
    }

    /// True while the game holds the run for the celebration's breather.
    var holdsTheRun: Bool { self != .hundred }

    /// How many claps the burst throws: more energy with every milestone.
    var claps: Int {
        switch self {
        case .hundred: 2
        case .twoFifty: 3
        case .fiveHundred: 5
        case .thousand: 7
        }
    }

    var accent: Color {
        switch self {
        case .hundred: ArcadePalette.yellow
        case .twoFifty: ArcadePalette.orange
        case .fiveHundred: ArcadePalette.pink
        case .thousand: ArcadePalette.lime
        }
    }
}
