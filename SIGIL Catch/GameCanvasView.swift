import SwiftUI
import UIKit

struct GameCanvasRepresentable: UIViewRepresentable {
    let session: GameSession

    func makeUIView(context: Context) -> GameCanvasView {
        GameCanvasView(session: session)
    }

    func updateUIView(_ uiView: GameCanvasView, context: Context) {
        uiView.session = session
        uiView.setNeedsDisplay()
    }
}

@MainActor
final class GameCanvasView: UIView {
    var session: GameSession
    private var displayLink: CADisplayLink?
    private var activeTouch: UITouch?

    init(session: GameSession) {
        self.session = session
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        isOpaque = false
        contentMode = .redraw
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            displayLink?.invalidate()
            displayLink = nil
        } else if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(renderFrame(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        session.draw(in: context, size: bounds.size, now: ProcessInfo.processInfo.systemUptime)
    }

    @objc private func renderFrame(_ link: CADisplayLink) {
        if let activeTouch {
            session.moveTouch(x: activeTouch.location(in: self).x, size: bounds.size)
        }
        session.update(at: link.timestamp, size: bounds.size)
        setNeedsDisplay()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouch == nil, let touch = touches.first(where: { $0.type == .direct }) else { return }
        activeTouch = touch
        let point = touch.location(in: self)
        session.beginTouch(x: point.x, size: bounds.size, now: ProcessInfo.processInfo.systemUptime)
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let activeTouch else { return }
        session.moveTouch(x: activeTouch.location(in: self).x, size: bounds.size)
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
