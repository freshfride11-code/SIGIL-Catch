import SwiftUI
import UIKit

struct GameCanvasRepresentable: UIViewRepresentable {
    let session: GameSession

    func makeUIView(context: Context) -> GameCanvasView {
        GameCanvasView(session: session)
    }

    func updateUIView(_ uiView: GameCanvasView, context: Context) {
        uiView.session = session
        // The still start screen changes as the opening art and the first run
        // settle, so it is drawn again when the view is handed a new frame.
        uiView.setNeedsDisplay()
    }
}

@MainActor
final class GameCanvasView: UIView {
    var session: GameSession
    private var displayLink: CADisplayLink?
    private var activeTouch: UITouch?
    private var frameTime: TimeInterval?
    /// True on the last frame the field moved, so it is drawn once more as it
    /// comes to rest rather than being left on an older frame.
    private var wasMoving = false

    /// A run is drawn as fast as this device can take and its screen can show,
    /// and the still start and game-over screens drop to an idle rate, which
    /// keeps the device cool so the play frames stay steady. Low Power Mode and
    /// a hot device lower the play rate through the device profile.
    private var playRate: CAFrameRateRange {
        let rate = Float(DeviceProfile.shared.playFrameRate)
        return CAFrameRateRange(minimum: min(30, rate), maximum: rate, preferred: rate)
    }

    private var idleRate: CAFrameRateRange {
        let rate = Float(DeviceProfile.shared.idleFrameRate)
        return CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    init(session: GameSession) {
        self.session = session
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        isOpaque = false
        contentMode = .redraw
        backgroundColor = .clear
        // Low Power Mode or a hot device changes what the field is drawn at, so
        // the link follows it: the run stays smooth rather than dropping frames.
        DeviceProfile.shared.onChange = { [weak self] in
            self?.applyFrameRate()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The field the game is drawn in: the full height of the screen and at
    /// most a phone's width, centred. On an iPhone Duo's inner display, four
    /// lanes across the whole screen would each be as wide as a small phone.
    private var fieldSize: CGSize {
        CGSize(width: GameRules.fieldWidth(for: bounds.width), height: bounds.height)
    }

    /// The field's left edge inside the view, so a touch anywhere on the
    /// screen is measured against the column it steers the orb inside.
    private var fieldOriginX: CGFloat {
        max(0, (bounds.width - fieldSize.width) / 2)
    }

    private func fieldX(of point: CGPoint) -> CGFloat {
        point.x - fieldOriginX
    }

    /// The first touch that can steer the orb: a finger, the Apple Pencil, or a
    /// click and drag from a trackpad, which an iPad delivers as an indirect
    /// pointer event.
    private func steeringTouch(in touches: Set<UITouch>) -> UITouch? {
        touches.first { touch in
            touch.type == .direct || touch.type == .pencil || touch.type == .indirectPointer
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            displayLink?.invalidate()
            displayLink = nil
        } else if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(renderFrame(_:)))
            link.preferredFrameRateRange = session.phase == .running ? playRate : idleRate
            link.add(to: .main, forMode: .common)
            displayLink = link
            // A new player's start screen holds the course's first tile, so the
            // game is on screen from the moment the app opens.
            setNeedsDisplay()
            // An iPad with a keyboard steers with the arrow keys, so the field
            // takes the keys while it is on screen.
            becomeFirstResponder()
        }
    }

    // MARK: Keyboard

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(
                input: UIKeyCommand.inputLeftArrow,
                modifierFlags: [],
                action: #selector(steerLeft)
            ),
            UIKeyCommand(
                input: UIKeyCommand.inputRightArrow,
                modifierFlags: [],
                action: #selector(steerRight)
            ),
            // A keyboard starts the next run without reaching for the screen.
            UIKeyCommand(
                input: " ",
                modifierFlags: [],
                action: #selector(startRun),
                discoverabilityTitle: "Start a run"
            )
        ]
    }

    @objc private func startRun() {
        let size = fieldSize
        let middle = size.width / 2
        if session.phase == .running {
            session.moveTouch(x: middle, size: size)
        } else {
            session.beginTouch(
                x: middle,
                size: size,
                now: ProcessInfo.processInfo.systemUptime
            )
        }
        setNeedsDisplay()
    }

    @objc private func steerLeft() {
        session.steer(byLanes: -1, size: fieldSize)
        setNeedsDisplay()
    }

    @objc private func steerRight() {
        session.steer(byLanes: 1, size: fieldSize)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        // The field is drawn as a phone-shaped column in the middle, so on a
        // wider screen the lanes stay a lane's width rather than a screen's.
        context.saveGState()
        context.translateBy(x: fieldOriginX, y: 0)
        // The screen's scale comes from the view, not `UIScreen.main`, which
        // has two answers on a device with two displays.
        session.displayScale = traitCollection.displayScale
        session.draw(
            in: context,
            size: fieldSize,
            now: frameTime ?? ProcessInfo.processInfo.systemUptime
        )
        context.restoreGState()
    }

    /// Puts the display link at the rate this device can take now, so a change
    /// of power mode or heat is followed the moment it happens.
    private func applyFrameRate() {
        displayLink?.preferredFrameRateRange = session.isFieldMoving ? playRate : idleRate
    }

    @objc private func renderFrame(_ link: CADisplayLink) {
        if let activeTouch {
            session.moveTouch(
                x: fieldX(of: activeTouch.location(in: self)),
                size: fieldSize
            )
        }
        // Stepping the run to the moment this frame will be on screen keeps the
        // orb a frame closer to the finger than the moment the frame was made.
        let now = link.targetTimestamp > 0 ? link.targetTimestamp : link.timestamp
        frameTime = now

        // The canvas is only redrawn while the field moves: a paused run, a
        // round breather and the start screen keep the frame they have, so a
        // still screen asks nothing of the phone and a run never heats it by
        // redrawing a field that is not moving.
        let moving = session.isFieldMoving
        let rate = moving ? playRate : idleRate
        if link.preferredFrameRateRange.maximum != rate.maximum {
            link.preferredFrameRateRange = rate
        }
        session.update(at: now, size: fieldSize)
        if moving || wasMoving {
            setNeedsDisplay()
        }
        wasMoving = moving
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouch == nil, let touch = steeringTouch(in: touches) else { return }
        activeTouch = touch
        let point = touch.location(in: self)
        session.beginTouch(
            x: fieldX(of: point),
            size: fieldSize,
            now: ProcessInfo.processInfo.systemUptime,
            y: point.y
        )
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let activeTouch else { return }
        session.moveTouch(
            x: fieldX(of: activeTouch.location(in: self)),
            size: fieldSize
        )
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        activeTouch = nil
        session.endTouch(now: ProcessInfo.processInfo.systemUptime)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        activeTouch = nil
        session.endTouch(now: ProcessInfo.processInfo.systemUptime)
    }
}
