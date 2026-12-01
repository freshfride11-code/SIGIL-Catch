import SwiftUI

struct ContentView: View {
    @StateObject private var game = GameSession()

    var body: some View {
        GeometryReader { geometry in
            let fieldWidth = min(geometry.size.width, 520)

            ZStack {
                Color(red: 0.106, green: 0.078, blue: 0.188)
                    .ignoresSafeArea()

                ZStack(alignment: .top) {
                    GameCanvasRepresentable(session: game)
                        .frame(width: fieldWidth, height: geometry.size.height)

                    VStack(spacing: 0) {
                        HStack {
                            soundButton
                            musicButton
                            Spacer()
                            hapticsButton
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 8)

                        Spacer(minLength: 0)
                    }
                    .frame(width: fieldWidth, height: geometry.size.height)

                    VStack(spacing: 2) {
                        Text("\(game.score)")
                            .font(.system(size: 68, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .scaleEffect(game.scorePulse.isMultiple(of: 2) ? 1 : 1.12)
                            .animation(.spring(response: 0.2, dampingFraction: 0.48), value: game.scorePulse)

                        Text("BEST \(game.bestScore)")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .tracking(0.7)
                            .monospacedDigit()
                            .foregroundStyle(Color(red: 0.50, green: 0.48, blue: 0.62))

                        if game.phase == .running && game.bestScore > 0 {
                            bestScoreMarker
                        }

                        if game.phase == .running && game.multiplier > 1 {
                            multiplierBadge
                                .padding(.top, 8)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                    .padding(.top, 8)
                    .animation(.spring(response: 0.28, dampingFraction: 0.55), value: game.multiplier)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Score \(game.score), best \(game.bestScore)")

                    if game.phase == .ready {
                        VStack(spacing: 8) {
                            Text("Hold to start")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.93, green: 0.90, blue: 1))

                            Text("Slide to catch every tile. Miss one and you lose.")
                                .font(.system(size: 15, weight: .medium, design: .rounded))
                                .foregroundStyle(Color(red: 0.67, green: 0.60, blue: 0.81))
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)

                            Text("Catch dead centre for PERFECT. Chain them for x2, x3.")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(Color(red: 0.81, green: 0.56, blue: 1).opacity(0.85))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .padding(.horizontal, 22)
                        .position(x: fieldWidth / 2, y: geometry.size.height * 0.82)
                    }

                    if game.phase == .gameOver, let reason = game.endReason {
                        VStack(spacing: 9) {
                            Text(reason.rawValue)
                                .font(.system(size: 23, weight: .semibold, design: .rounded))
                                .tracking(3.2)
                                .foregroundStyle(.white)

                            Text("SCORE \(game.score)  ·  BEST \(game.bestScore)")
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .tracking(0.8)
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.68))

                            Text("Hold to try again")
                                .font(.system(size: 13, weight: .regular, design: .rounded))
                                .foregroundStyle(.white.opacity(0.48))
                                .padding(.top, 5)
                        }
                        .multilineTextAlignment(.center)
                        .position(x: fieldWidth / 2, y: geometry.size.height * 0.48)
                        .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
    }

    private var bestScoreMarker: some View {
        HStack(spacing: 4) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.12))
                    Capsule()
                        .fill(Color(red: 0.71, green: 0.34, blue: 0.96).opacity(0.88))
                        .frame(width: geometry.size.width * GameRules.bestScoreProgress(score: game.score, bestScore: game.bestScore))
                }
            }
            .frame(width: 48, height: 2)

            Image(systemName: "flag.fill")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(game.score >= game.bestScore ? Color(red: 0.81, green: 0.56, blue: 1) : .white.opacity(0.48))
        }
        .frame(height: 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(game.score) of \(game.bestScore) to match your best score")
        .animation(.easeOut(duration: 0.18), value: game.score)
        .animation(.easeOut(duration: 0.18), value: game.bestScore)
    }

    private var soundButton: some View {
        Button(action: game.toggleSound) {
            Image(systemName: game.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(game.soundEnabled ? 0.60 : 0.30))
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.035), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(game.soundEnabled ? "Turn sound off" : "Turn sound on")
    }

    private var multiplierBadge: some View {
        let gold = game.multiplier >= 3
        let color = gold ? Color(red: 1, green: 0.80, blue: 0.36) : Color(red: 0.81, green: 0.56, blue: 1)
        return Text("x\(game.multiplier)")
            .font(.system(size: 22, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 14)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
            .overlay(Capsule().stroke(color.opacity(0.7), lineWidth: 1))
            .shadow(color: color.opacity(0.8), radius: 10)
            .id(game.multiplier)
            .accessibilityLabel("Combo multiplier \(game.multiplier)")
    }

    private var musicButton: some View {
        let active = game.musicEnabled && game.soundEnabled
        return Button(action: game.toggleMusic) {
            Image(systemName: "music.note")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(active ? 0.60 : 0.30))
                .overlay {
                    if !game.musicEnabled {
                        Capsule()
                            .fill(.white.opacity(0.45))
                            .frame(width: 1.8, height: 22)
                            .rotationEffect(.degrees(-45))
                    }
                }
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.035), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(game.musicEnabled ? "Turn music off" : "Turn music on")
    }

    private var hapticsButton: some View {
        Button(action: game.toggleHaptics) {
            Image(systemName: game.hapticsEnabled ? "hand.tap" : "hand.raised.slash")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(game.hapticsEnabled ? 0.60 : 0.30))
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.035), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(game.hapticsEnabled ? "Turn haptics off" : "Turn haptics on")
    }
}

#Preview {
    ContentView()
}
