import AVFoundation
import SwiftUI
import UIKit

struct FirstLaunchTutorialPopup: View {
    let availableSize: CGSize

    private let videoAspectRatio: CGFloat = 1284.0 / 1802.0

    var body: some View {
        let cardWidth = min(max(availableSize.width - 32, 0), 390)
        let videoHeightLimit = availableSize.height * 0.54
        let videoWidth = min(max(cardWidth - 40, 0), videoHeightLimit * videoAspectRatio)
        let videoHeight = videoWidth / videoAspectRatio

        VStack(spacing: 14) {
            Text("How to play Ballaster")
                .font(GameFonts.display(25))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)

            LoopingTutorialVideo()
                .frame(width: videoWidth, height: videoHeight)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(ArcadePalette.cyan.opacity(0.72), lineWidth: 2)
                }
                .accessibilityLabel("Ballaster gameplay tutorial video, playing automatically")

            Text("Move the ball hit the tiles.")
                .font(GameFonts.display(18))
                .foregroundStyle(ArcadePalette.yellow)
                .multilineTextAlignment(.center)
                .accessibilityLabel("Move the ball hit the tiles.")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 20)
        .frame(width: cardWidth)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(
                    colors: [
                        Color(red: 0.15, green: 0.07, blue: 0.30),
                        Color(red: 0.08, green: 0.035, blue: 0.18)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(ArcadePalette.violet.opacity(0.9), lineWidth: 2.5)
        }
        .compositingGroup()
        .shadow(color: ArcadePalette.ink.opacity(0.7), radius: 24, x: 0, y: 12)
        .accessibilityElement(children: .contain)
    }
}

private struct LoopingTutorialVideo: UIViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> TutorialVideoLayerView {
        let view = TutorialVideoLayerView()
        let videoURL = Bundle.main.url(forResource: "ballaster_tutorial", withExtension: "mp4")
            ?? Bundle.main.url(forResource: "ballaster_tutorial", withExtension: "mp4", subdirectory: "Resources/Tutorials")
            ?? Bundle.main.url(forResource: "ballaster_tutorial", withExtension: "mp4", subdirectory: "Tutorials")
        guard let url = videoURL else {
            return view
        }

        let player = AVQueuePlayer()
        player.isMuted = true
        player.volume = 0
        let item = AVPlayerItem(url: url)
        let looper = AVPlayerLooper(player: player, templateItem: item)

        context.coordinator.player = player
        context.coordinator.looper = looper
        view.playerLayer.player = player
        player.play()
        return view
    }

    func updateUIView(_ uiView: TutorialVideoLayerView, context: Context) {
        if let player = context.coordinator.player, player.rate == 0 {
            player.play()
        }
    }

    static func dismantleUIView(_ uiView: TutorialVideoLayerView, coordinator: Coordinator) {
        coordinator.player?.pause()
        uiView.playerLayer.player = nil
        coordinator.looper = nil
        coordinator.player = nil
    }

    @MainActor
    final class Coordinator {
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
    }
}

@MainActor
private final class TutorialVideoLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
