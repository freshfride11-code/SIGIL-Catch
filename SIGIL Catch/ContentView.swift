import SwiftUI

struct ContentView: View {
    @StateObject private var game = GameSession()
    @State private var promptBounce = false
    @State private var retryPulse = false

    /// Rough height of the "Hold to start" line, used to keep it clear of the orb.
    private static let startPromptHeight: CGFloat = 50

    var body: some View {
        GeometryReader { geometry in
            let fieldWidth = min(geometry.size.width, 520)
            let fieldSize = CGSize(width: fieldWidth, height: geometry.size.height)

            ZStack {
                ThemeBackground(themeIndex: game.themeIndex)
                    .ignoresSafeArea()

                ZStack(alignment: .top) {
                    GameCanvasRepresentable(session: game)
                        .frame(width: fieldWidth, height: geometry.size.height)

                    if game.phase == .gameOver {
                        ArcadePalette.ink.opacity(0.45)
                            .frame(width: fieldWidth, height: geometry.size.height)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }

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

                    VStack(spacing: 6) {
                        ArcadeLabel(
                            game.score.formatted(),
                            size: 66,
                            fill: AnyShapeStyle(LinearGradient(
                                colors: [ArcadePalette.yellow, ArcadePalette.orange],
                                startPoint: .top,
                                endPoint: .bottom
                            )),
                            outline: 4,
                            depth: 5,
                            glow: ArcadePalette.orange.opacity(0.45),
                            tracking: 2
                        )
                        // Stay clear of the sound, music and haptics buttons; big scores shrink to fit.
                        .frame(maxWidth: max(140, fieldWidth - 224))
                        // Digits roll up as the score climbs in 60s.
                        .contentTransition(.numericText(value: Double(game.score)))
                        .animation(.snappy(duration: 0.22), value: game.score)
                        .scaleEffect(game.scorePulse.isMultiple(of: 2) ? 1 : 1.14)
                        .rotationEffect(.degrees(game.scorePulse.isMultiple(of: 2) ? 0 : -3))
                        .animation(.spring(response: 0.2, dampingFraction: 0.45), value: game.scorePulse)

                        bestPill

                        if game.phase == .ready {
                            nextLookPill
                                .padding(.top, 8)
                                .transition(.scale(scale: 0.7).combined(with: .opacity))
                        }

                        if game.phase == .running && game.bestScore > 0 {
                            bestScoreMarker
                        }

                        if game.phase == .running && game.multiplier > 1 {
                            multiplierBadge
                                .padding(.top, 6)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                    .padding(.top, 8)
                    .animation(.spring(response: 0.28, dampingFraction: 0.55), value: game.multiplier)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Score \(game.score), best \(game.bestScore)")

                    if game.phase == .ready {
                        startPrompt
                            .padding(.horizontal, 20)
                            .allowsHitTesting(false)
                            .position(
                                x: fieldWidth / 2,
                                y: GameRules.startPromptCenterY(fieldSize: fieldSize, promptHeight: Self.startPromptHeight)
                            )
                    }

                    if game.phase == .gameOver, let reason = game.endReason {
                        gameOverPanel(reason: reason)
                            .allowsHitTesting(false)
                            .position(x: fieldWidth / 2, y: geometry.size.height * 0.5)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.38, dampingFraction: 0.58), value: game.phase)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
    }

    // MARK: Start

    private var startPrompt: some View {
        ArcadeLabel(
            "Hold to start!",
            size: 38,
            letterColors: ArcadePalette.rainbow,
            outline: 4,
            depth: 5,
            glow: ArcadePalette.pink.opacity(0.55),
            tracking: 1.5
        )
        .rotationEffect(.degrees(promptBounce ? 3 : -3))
        .scaleEffect(promptBounce ? 1.06 : 0.96)
        .onAppear {
            promptBounce = false
            withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) {
                promptBounce = true
            }
        }
        // Coming back from the game-over screen re-runs onAppear; reset so it bobs again.
        .onDisappear { promptBounce = false }
        .accessibilityLabel("Hold to start")
    }

    // MARK: HUD

    private var bestPill: some View {
        HStack(spacing: 5) {
            Image(systemName: "crown.fill")
                .font(.system(size: 12, weight: .black))
                .foregroundStyle(ArcadePalette.yellow)
            Text(verbatim: "BEST \(game.bestScore.formatted())")
                .font(GameFonts.display(16))
                .tracking(1.2)
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 5)
        .background(
            Capsule().fill(LinearGradient(
                colors: [ArcadePalette.pink, ArcadePalette.violet],
                startPoint: .leading,
                endPoint: .trailing
            ))
        )
        .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 2.5))
        .compositingGroup()
        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
        .rotationEffect(.degrees(-3))
    }

    /// Where the player stands on the road to the next look: earned with
    /// Perfect catches over every run, so the looks unlock one by one.
    private var nextLookPill: some View {
        Group {
            if let next = game.nextUnlock {
                VStack(spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11, weight: .black))
                            .foregroundStyle(Color(uiColor: next.theme.accent))
                        Text(verbatim: "NEXT LOOK: \(next.theme.plainName)")
                            .font(GameFonts.display(14))
                            .tracking(1)
                            .foregroundStyle(.white)
                    }
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.16))
                            Capsule()
                                .fill(LinearGradient(
                                    colors: [ArcadePalette.lime, Color(uiColor: next.theme.accent)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ))
                                .frame(width: max(6, geometry.size.width * GameThemes.progressToNextUnlock(perfects: game.lifetimePerfects)))
                        }
                    }
                    .frame(width: 150, height: 6)
                    Text(verbatim: next.remaining == 1 ? "1 MORE PERFECT!" : "\(next.remaining) PERFECTS TO GO")
                        .font(GameFonts.display(12))
                        .tracking(1)
                        .foregroundStyle(ArcadePalette.yellow)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Next look \(next.theme.plainName): \(next.remaining) more perfect catches")
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11, weight: .black))
                        .foregroundStyle(ArcadePalette.yellow)
                    Text(verbatim: "ALL LOOKS UNLOCKED!")
                        .font(GameFonts.display(14))
                        .tracking(1)
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(ArcadePalette.ink.opacity(0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(uiColor: game.theme.accent).opacity(0.9), lineWidth: 2)
        )
        .compositingGroup()
        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
        .rotationEffect(.degrees(2))
        .animation(.easeOut(duration: 0.25), value: game.lifetimePerfects)
    }

    private var bestScoreMarker: some View {
        HStack(spacing: 4) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.14))
                    Capsule()
                        .fill(LinearGradient(
                            colors: [ArcadePalette.pink, ArcadePalette.yellow],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .frame(width: geometry.size.width * GameRules.bestScoreProgress(score: game.score, bestScore: game.bestScore))
                }
            }
            .frame(width: 56, height: 4)

            Image(systemName: "flag.fill")
                .font(.system(size: 9, weight: .black))
                .foregroundStyle(game.score >= game.bestScore ? ArcadePalette.yellow : .white.opacity(0.5))
        }
        .frame(height: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(game.score) of \(game.bestScore) to match your best score")
        .animation(.easeOut(duration: 0.18), value: game.score)
        .animation(.easeOut(duration: 0.18), value: game.bestScore)
    }

    private var multiplierBadge: some View {
        let gold = game.multiplier >= 3
        let color = gold ? ArcadePalette.yellow : ArcadePalette.pink
        return Text(verbatim: "x\(game.multiplier)")
            .font(GameFonts.display(24))
            .foregroundStyle(ArcadePalette.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(color, in: Capsule())
            .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 2.5))
            .compositingGroup()
            .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
            .shadow(color: color.opacity(0.8), radius: 12)
            .rotationEffect(.degrees(gold ? 4 : -4))
            .id(game.multiplier)
            .accessibilityLabel("Combo multiplier \(game.multiplier)")
    }

    // MARK: Game over

    private func gameOverPanel(reason: GameEndReason) -> some View {
        VStack(spacing: 16) {
            ArcadeLabel(
                "\(reason.rawValue)!",
                size: 66,
                fill: AnyShapeStyle(LinearGradient(
                    colors: [ArcadePalette.yellow, ArcadePalette.orange, ArcadePalette.red],
                    startPoint: .top,
                    endPoint: .bottom
                )),
                outline: 5,
                depth: 7,
                glow: ArcadePalette.red.opacity(0.6),
                tracking: 3
            )
            .rotationEffect(.degrees(-6))

            scoreCard

            if game.looksUnlockedThisRun > 0 {
                ArcadeLabel(
                    "New look: \(game.theme.plainName)!",
                    size: 22,
                    fill: AnyShapeStyle(Color(uiColor: game.theme.accent)),
                    outline: 3,
                    depth: 3,
                    glow: Color(uiColor: game.theme.accent).opacity(0.5)
                )
                .rotationEffect(.degrees(-3))
            }

            nextLookPill

            ArcadeLabel(
                "Tap to continue",
                size: 22,
                fill: AnyShapeStyle(ArcadePalette.lime),
                outline: 3,
                depth: 3,
                glow: ArcadePalette.lime.opacity(0.45)
            )
            .scaleEffect(retryPulse ? 1.07 : 0.95)
            .onAppear {
                retryPulse = false
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                    retryPulse = true
                }
            }
            .onDisappear { retryPulse = false }
            .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(reason.rawValue). Score \(game.score), best \(game.bestScore). Tap to continue")
    }

    private var scoreCard: some View {
        HStack(spacing: 0) {
            statColumn(title: "SCORE", value: game.score, color: ArcadePalette.yellow)
            Capsule()
                .fill(ArcadePalette.ink.opacity(0.55))
                .frame(width: 3, height: 52)
            statColumn(title: "BEST", value: game.bestScore, color: ArcadePalette.cyan)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .frame(width: 262)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.33, green: 0.13, blue: 0.56), Color(red: 0.20, green: 0.07, blue: 0.38)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(ArcadePalette.pink, lineWidth: 3.5)
        )
        .compositingGroup()
        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 6)
        .overlay(alignment: .bottomTrailing) {
            if game.isNewBest {
                newBestBurst
                    .offset(x: 52, y: 8)
            }
        }
        .rotationEffect(.degrees(2))
    }

    private func statColumn(title: String, value: Int, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(verbatim: title)
                .font(GameFonts.display(15))
                .tracking(2.5)
                .foregroundStyle(.white.opacity(0.78))
            ArcadeLabel(
                value.formatted(),
                size: 34,
                fill: AnyShapeStyle(color),
                outline: 3,
                depth: 3,
                tracking: 1.5
            )
        }
        .frame(maxWidth: .infinity)
    }

    private var newBestBurst: some View {
        ZStack {
            StarburstShape()
                .fill(ArcadePalette.yellow)
                .overlay(StarburstShape().stroke(ArcadePalette.ink, lineWidth: 2.5))
            Text(verbatim: "NEW\nBEST!")
                .font(GameFonts.display(13))
                .multilineTextAlignment(.center)
                .lineSpacing(-4)
                .foregroundStyle(ArcadePalette.ink)
        }
        .frame(width: 74, height: 74)
        .compositingGroup()
        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 4)
        .rotationEffect(.degrees(14))
    }

    // MARK: Toggles

    private var soundButton: some View {
        Button(action: game.toggleSound) {
            Image(systemName: game.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(game.soundEnabled ? 0.92 : 0.45))
                .frame(width: 38, height: 38)
                .background(ArcadePalette.ink.opacity(0.38), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(game.soundEnabled ? "Turn sound off" : "Turn sound on")
    }

    private var musicButton: some View {
        let active = game.musicEnabled && game.soundEnabled
        return Button(action: game.toggleMusic) {
            Image(systemName: "music.note")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(active ? 0.92 : 0.45))
                .overlay {
                    if !game.musicEnabled {
                        Capsule()
                            .fill(.white.opacity(0.45))
                            .frame(width: 1.8, height: 22)
                            .rotationEffect(.degrees(-45))
                    }
                }
                .frame(width: 38, height: 38)
                .background(ArcadePalette.ink.opacity(0.38), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(game.musicEnabled ? "Turn music off" : "Turn music on")
    }

    private var hapticsButton: some View {
        Button(action: game.toggleHaptics) {
            Image(systemName: game.hapticsEnabled ? "hand.tap" : "hand.raised.slash")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(game.hapticsEnabled ? 0.92 : 0.45))
                .frame(width: 38, height: 38)
                .background(ArcadePalette.ink.opacity(0.38), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(game.hapticsEnabled ? "Turn haptics off" : "Turn haptics on")
    }
}

/// The current theme's backdrop, cross-fading when the look changes.
private struct ThemeBackground: View {
    let themeIndex: Int

    var body: some View {
        ZStack {
            Color(red: 0.106, green: 0.078, blue: 0.188)
            Color.clear
                .overlay(
                    Image(GameThemes.backgroundImageName(theme: themeIndex))
                        .resizable()
                        .scaledToFill()
                )
                .clipped()
                .id(themeIndex)
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.6), value: themeIndex)
        .accessibilityHidden(true)
    }
}

#Preview {
    ContentView()
}
