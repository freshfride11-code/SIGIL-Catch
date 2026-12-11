import CoreGraphics
import Testing
@testable import SIGIL_Catch

/// Steers the orb the way a thumb does. The drag is relative: the orb moves by
/// the thumb's own movement times the drag gain, so a test that wants the orb at
/// a spot moves the thumb by however far the orb still has to go.
@MainActor
struct DragSteering {
    private(set) var thumbX: CGFloat
    let size: CGSize

    init(startX: CGFloat, size: CGSize) {
        thumbX = startX
        self.size = size
    }

    mutating func steer(_ session: GameSession, toward x: CGFloat) {
        thumbX += (x - session.ballX) / GameRules.dragGain
        session.moveTouch(x: thumbX, size: size)
    }
}
