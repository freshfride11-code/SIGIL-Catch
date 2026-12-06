import StoreKit
import SwiftUI

struct ContentView: View {
    @StateObject private var game = GameSession()
    @StateObject private var gameCenter = GameCenterService()
    @StateObject private var ads = RewardedAdService()
    /// The one full-screen ad between runs, loaded as the app opens so it is
    /// ready when a run ends.
    @StateObject private var interstitial = InterstitialAdService()
    /// The banner shown at the top of a paused run.
    @StateObject private var bannerAd = BannerAdService()
    /// Observed so the opening screen follows the art decoding, and turns into
    /// "Hold to start" only once every look is painted.
    @ObservedObject private var art = ThemeArt.shared
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    @State private var promptBounce = false
    @State private var retryPulse = false
    /// When the player left the game for another app, and whether this run has
    /// already met a return ad. The run is held while the app is away.
    @State private var leftGameAt: TimeInterval?
    @State private var returnAdShownThisRun = false
    @State private var lastReturnAdAt: TimeInterval?
    @State private var isPresentingReturnAd = false
    @State private var isSettingsPresented = false
    @State private var isGameCenterPresented = false
    @AppStorage("sigil-catch-first-launch-tutorial-completed") private var hasCompletedFirstLaunchTutorial = false
    /// The terms and the privacy policy are accepted once, on the first
    /// launch, and the game does not start before that.
    @AppStorage("ballaster-accepted-legal-documents") private var hasAcceptedLegalDocuments = false

    /// Rough height of the "Hold to start" line, used to keep it clear of the orb.
    private static let startPromptHeight: CGFloat = 50

    private var shouldShowFirstLaunchTutorial: Bool {
        !hasCompletedFirstLaunchTutorial && game.runsPlayed == 0 && game.phase == .ready
    }

    var body: some View {
        GeometryReader { geometry in
            // The field fills the screen: a narrower field leaves its edge on
            // screen as a border the player reads as the game ending there.
            let insets = geometry.safeAreaInsets
            let fieldWidth = geometry.size.width
            // The field runs behind the status bar to the very top of the
            // screen, so tiles fall out of the top edge rather than starting
            // under the notch and leaving a band above them. Every play
            // position is measured against this height.
            let fieldHeight = geometry.size.height + insets.top + insets.bottom
            // The canvas keeps a phone-width column in the middle on a wide
            // screen, so the HUD keeps to the column rather than to the
            // edges of an iPad's or an iPhone Duo's display.
            let columnWidth = GameRules.fieldWidth(for: fieldWidth)
            let columnInset = (fieldWidth - columnWidth) / 2
            let fieldSize = CGSize(width: columnWidth, height: fieldHeight)

            ZStack(alignment: .top) {
                ThemeBackground(themeIndex: game.themeIndex)
                    .ignoresSafeArea()

                // The play layer is the size of the screen and pulled up past
                // the safe area, so its top edge is the screen's. The HUD keeps
                // its own padding from the safe area, so it stays clear of the
                // notch while the tiles pass behind it.
                ZStack(alignment: .top) {
                    GameCanvasRepresentable(session: game)
                        .frame(width: fieldWidth, height: fieldHeight)

                    if game.phase == .gameOver {
                        ArcadePalette.ink.opacity(0.45)
                            .frame(width: fieldWidth, height: fieldHeight)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }

                    VStack(spacing: 0) {
                        if !shouldShowFirstLaunchTutorial && !game.isPaused {
                            HStack(spacing: 10) {
                                if gameCenter.isSignedIn {
                                    gameCenterButton
                                }
                                Spacer(minLength: 0)
                                settingsButton
                            }
                            .padding(.horizontal, columnInset + 18)
                            // Clear of the notch or the island, so the corner
                            // buttons sit the same on every screen.
                            .padding(.top, insets.top + 8)
                        }

                        Spacer(minLength: 0)
                    }
                    .frame(width: fieldWidth, height: fieldHeight)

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
                        // Leave clear space for the corner buttons; big scores shrink to fit.
                        .frame(maxWidth: max(140, columnWidth - (gameCenter.isSignedIn ? 146 : 88)))
                        // Digits roll up as the score climbs in 60s.
                        .contentTransition(.numericText(value: Double(game.score)))
                        .animation(.snappy(duration: 0.22), value: game.score)
                        .scaleEffect(game.scorePulse.isMultiple(of: 2) ? 1 : 1.14)
                        .rotationEffect(.degrees(game.scorePulse.isMultiple(of: 2) ? 0 : -3))
                        .animation(.spring(response: 0.2, dampingFraction: 0.45), value: game.scorePulse)

                        bestPill

                        // A new round: the countdown under the best, a circle
                        // whose line runs down 5, 4, 3, 2, 1, 0 before the
                        // run carries on. A new player sees it every round;
                        // after that the shorter badge stands in for it on the
                        // rounds without a count, so it is there at times.
                        if game.roundBreakRemaining > 0, game.round > 1 {
                            Group {
                                if game.roundCountdown {
                                    RoundCountdownView(
                                        round: game.round,
                                        remaining: game.roundBreakRemaining,
                                        total: GameSession.countdownSeconds
                                    )
                                } else {
                                    roundBadge
                                }
                            }
                            .padding(.top, 10)
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                        }

                        if game.phase == .running && game.multiplier > 1 {
                            multiplierBadge
                                .padding(.top, 6)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }

                        // A run pauses when the finger lifts. The pause sits
                        // under the score and the best, so it never covers
                        // them, and its banner is only shown once it has a
                        // fill rather than as an empty box.
                        if game.isPaused {
                            PauseOverlay(bannerAd: bannerAd)
                                .padding(.top, 10)
                                .transition(.opacity)
                        }
                    }
                    .padding(.top, insets.top + 8)
                    .animation(.spring(response: 0.28, dampingFraction: 0.55), value: game.multiplier)
                    .animation(.snappy(duration: 0.24), value: game.isPaused)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Score \(game.score), best \(game.bestScore)")

                    // How the run stands against the other players. It is a
                    // banner over the field with a trophy, so the run carries
                    // on underneath it rather than being stopped by it.
                    if let mark = game.percentileMark {
                        PercentileBanner(percent: mark)
                            .position(x: fieldWidth / 2, y: fieldHeight * 0.3)
                            .allowsHitTesting(false)
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                            .zIndex(12)
                    }

                    if game.phase == .ready && !shouldShowFirstLaunchTutorial {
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
                            .position(x: fieldWidth / 2, y: fieldHeight * 0.46)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }

                    if shouldShowFirstLaunchTutorial {
                        Color.black.opacity(0.74)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)

                        FirstLaunchTutorialPopup(
                            availableSize: CGSize(width: fieldWidth, height: fieldHeight)
                        )
                        .frame(width: fieldWidth, height: fieldHeight)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                        .zIndex(10)
                    }

                    // A score the run just passed. A hundred thousand is a
                    // banner over the field, while a bigger one holds the run
                    // for a breather and the field comes back clear.
                    if let milestone = game.celebration {
                        ScoreCelebrationView(
                            milestone: milestone,
                            remaining: game.celebrationRemaining,
                            onDismiss: game.dismissCelebration
                        )
                        .frame(width: fieldWidth, height: fieldHeight)
                        .transition(.opacity)
                        .zIndex(15)
                    }

                    // The terms and the privacy policy come first, over the
                    // tutorial: nothing is played until they are accepted.
                    if !hasAcceptedLegalDocuments {
                        LegalConsentView(
                            onAgree: {
                                game.playSettingsFeedback()
                                withAnimation(.snappy(duration: 0.3)) {
                                    hasAcceptedLegalDocuments = true
                                }
                            },
                            topInset: insets.top,
                            bottomInset: insets.bottom
                        )
                        .frame(width: fieldWidth, height: fieldHeight)
                        .transition(.opacity)
                        .zIndex(20)
                    }
                }
                .animation(.spring(response: 0.38, dampingFraction: 0.58), value: game.phase)
                .animation(.snappy(duration: 0.24), value: game.isPaused)
                .frame(width: fieldWidth, height: fieldHeight, alignment: .top)
                // Lifted by the top inset, so the field's first row is the
                // screen's top edge and the tiles fall from there.
                .offset(y: -insets.top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        .task {
            gameCenter.authenticate()
            // One ad is loaded in the background, so the game-over panel can
            // offer a revive without waiting on the network.
            ads.start()
            // And one full-screen ad is loaded for the end of a run.
            interstitial.start()
            // Decode the opening looks before the first run needs them.
            ThemeArt.shared.prefetch(theme: 0)
            ThemeArt.shared.prefetch(theme: 1)
            // And every look behind those, so no run ever paints a tile itself.
            ThemeArt.shared.prefetchAll()
            // A look added on the server arrives here, and is painted behind
            // the ones on screen: a new background needs no new build.
            GameThemes.add(await RemoteThemePack.fetch())
        }
        .task(id: hasAcceptedLegalDocuments) {
            // The two permissions a new player is asked for, once, over the
            // start screen: tracking for the ads, then notifications. They
            // wait for the terms, so the player is asked one thing at a time.
            guard hasAcceptedLegalDocuments else { return }
            await LaunchPermissions.askIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                showReturnAdIfNeeded()
            case .background:
                // An ad over the game can take the app away and back around
                // it; that is the ad's own doing, not the player leaving.
                guard !isPresentingReturnAd else { return }
                // The player left the game for another app: the run is held
                // where it is, and the moment it was left is remembered, so a
                // glance is told from a return from another app.
                leftGameAt = ProcessInfo.processInfo.systemUptime
                game.suspend()
            default:
                break
            }
        }
        .onChange(of: game.isPaused) { _, paused in
            // The banner is loaded as the run pauses, so it has a fill for this
            // pause or the next one rather than being built in front of it.
            if paused {
                _ = bannerAd.makeBanner()
            }
        }
        .onChange(of: game.phase) { oldPhase, phase in
            if phase == .running { returnAdShownThisRun = false }
            if oldPhase == .ready, phase == .running, !hasCompletedFirstLaunchTutorial {
                hasCompletedFirstLaunchTutorial = true
            }
            guard phase == .gameOver else { return }
            gameCenter.submit(score: game.score)
            // The one full-screen ad sits on the game-over panel after the run,
            // never during it and never over the revive offer. It is paced by
            // the runs played and the time since the last one.
            let now = ProcessInfo.processInfo.systemUptime
            guard game.shouldShowInterstitial(at: now) else { return }
            Task { @MainActor in
                // Let the panel land first, so the ad does not hide the score.
                try? await Task.sleep(for: .seconds(0.9))
                let shown = ProcessInfo.processInfo.systemUptime
                guard game.phase == .gameOver, game.shouldShowInterstitial(at: shown) else { return }
                game.noteInterstitialShown(at: shown)
                interstitial.present {}
            }
        }
        .onChange(of: game.reviewPromptPending) { _, pending in
            guard pending else { return }
            // Let the game-over panel land first, then ask.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.4))
                guard game.phase == .gameOver else { return }
                game.noteReviewPromptShown()
                requestReview()
            }
        }
        .onReceive(gameCenter.$percentileMarks) { marks in
            // The board's standings, read off the frame path, decide the marks
            // the run passes. Nothing waits for them: a run without them shows
            // no mark rather than an invented percentage.
            game.updatePercentileMarks(marks)
        }
        .sheet(isPresented: $isSettingsPresented, onDismiss: game.playSettingsFeedback) {
            NavigationStack {
                GameSettingsView(game: game)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(30)
        }
        .sheet(isPresented: $isGameCenterPresented) {
            GameCenterDashboardView(leaderboardID: gameCenter.leaderboardID)
                .ignoresSafeArea()
        }
    }

    // MARK: Start

    private var startPrompt: some View {
        ArcadeLabel(
            game.launchReady ? "Hold to start!" : "Loading…",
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

    /// The round's number on its own, for the rounds that do not count down:
    /// a new round still says which round it is, under the best score.
    private var roundBadge: some View {
        Text(verbatim: "ROUND \(game.round)")
            .font(GameFonts.display(17))
            .tracking(1.2)
            .foregroundStyle(ArcadePalette.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(ArcadePalette.lime, in: Capsule())
            .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 2.5))
            .compositingGroup()
            .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
            .shadow(color: ArcadePalette.lime.opacity(0.6), radius: 10)
            .rotationEffect(.degrees(-2))
            .accessibilityLabel("Round \(game.round)")
    }

    // MARK: Return ad

    /// Brings the run back after the app was away. A return from another app
    /// during a run is met with one full-screen ad, then the run carries on
    /// where it was held; a glance, a run not started, or an ad that is not
    /// ready simply carries on, so a return never waits on an ad.
    private func showReturnAdIfNeeded() {
        // An ad over the game takes the app active again when it is shown: the
        // ad's own flow, not the player coming back from another app.
        guard !isPresentingReturnAd else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let away = leftGameAt.map { max(0, now - $0) } ?? 0
        leftGameAt = nil
        guard ReturnAdPolicy.shouldShow(
            isPresentingAd: isPresentingReturnAd,
            isAdReady: interstitial.isReady,
            phase: game.phase,
            score: game.score,
            awaySeconds: away,
            shownThisRun: returnAdShownThisRun,
            lastShownAt: lastReturnAdAt,
            now: now
        ) else {
            game.resume()
            game.resumeMusic()
            return
        }
        returnAdShownThisRun = true
        lastReturnAdAt = now
        isPresentingReturnAd = true
        interstitial.present {
            isPresentingReturnAd = false
            game.resume()
            game.resumeMusic()
        }
    }

    // MARK: Game over

    private func gameOverPanel(reason: GameEndReason) -> some View {
        VStack(spacing: 12) {
            ArcadeLabel(
                "\(reason.rawValue)!",
                size: 54,
                fill: AnyShapeStyle(LinearGradient(
                    colors: [ArcadePalette.yellow, ArcadePalette.orange, ArcadePalette.red],
                    startPoint: .top,
                    endPoint: .bottom
                )),
                outline: 4,
                depth: 6,
                glow: ArcadePalette.red.opacity(0.6),
                tracking: 3
            )
            .rotationEffect(.degrees(-6))
            .allowsHitTesting(false)

            scoreCard
                .allowsHitTesting(false)

            if let hint = GameRules.nearMissHint(score: game.score, bestScore: game.bestScore) {
                nearMissBadge(hint)
                    .allowsHitTesting(false)
            }

            // The offer is always on the panel while the run can still be
            // revived; the label says whether an ad is loaded right now, so a
            // missing ad is visible instead of the option silently vanishing.
            if game.canRevive {
                reviveOffer
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }

            ArcadeLabel(
                "Tap to play again",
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
            .allowsHitTesting(false)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(reason.rawValue). Score \(game.score), best \(game.bestScore). Tap to play again")
    }

    /// One optional reward a run, and the only place an ad can appear: a
    /// player who taps it and watches to the end carries the run on. It is shown
    /// only on the game-over panel, never during a run.
    private var reviveOffer: some View {
        Button {
            game.playSettingsFeedback()
            ads.present {
                game.revive(at: ProcessInfo.processInfo.systemUptime)
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 15, weight: .black))
                Text(verbatim: ads.isReady
                    ? "WATCH AD TO REVIVE"
                    : (ads.isUnavailable ? "NO REVIVE AD YET" : "LOADING REVIVE AD…"))
                    .font(GameFonts.display(16))
                    .tracking(0.8)
            }
            .foregroundStyle(ArcadePalette.ink)
            .padding(.horizontal, 17)
            .padding(.vertical, 8)
            .background(ArcadePalette.lime, in: Capsule())
            .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 2.5))
            .compositingGroup()
            .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
            .shadow(color: ArcadePalette.lime.opacity(0.55), radius: 10)
        }
        .buttonStyle(.plain)
        .disabled(!ads.isReady)
        .opacity(ads.isReady ? 1 : 0.6)
        .accessibilityLabel(ads.isReady ? "Watch an ad to revive this run" : "No revive ad is available yet")
        .accessibilityHint("Your run is over; it stays over until an ad can be watched")
    }

    private func nearMissBadge(_ hint: String) -> some View {
        Text(verbatim: hint)
            .font(GameFonts.display(15))
            .tracking(1)
            .foregroundStyle(ArcadePalette.ink)
            .padding(.horizontal, 13)
            .padding(.vertical, 5)
            .background(ArcadePalette.cyan, in: Capsule())
            .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 2.5))
            .compositingGroup()
            .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
            .rotationEffect(.degrees(-2))
            .accessibilityLabel(hint)
    }

    private var scoreCard: some View {
        HStack(spacing: 0) {
            statColumn(title: "SCORE", value: game.score, color: ArcadePalette.yellow)
            Capsule()
                .fill(ArcadePalette.ink.opacity(0.55))
                .frame(width: 3, height: 52)
            statColumn(title: "BEST", value: game.bestScore, color: ArcadePalette.cyan)
        }
        .padding(.vertical, 10)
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

    // MARK: Settings

    private var settingsButton: some View {
        Button {
            game.playSettingsFeedback()
            isSettingsPresented = true
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 18, weight: .black))
                .foregroundStyle(ArcadePalette.ink)
                .frame(width: 44, height: 44)
                .background(
                    LinearGradient(
                        colors: [ArcadePalette.yellow, ArcadePalette.orange],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Circle()
                )
                .overlay(Circle().stroke(ArcadePalette.ink, lineWidth: 2.5))
                .compositingGroup()
                .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 4)
                .shadow(color: ArcadePalette.orange.opacity(0.35), radius: 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
        .accessibilityHint("Opens sound, music, haptics, and gameplay settings")
    }

    // MARK: Game Center

    private var gameCenterButton: some View {
        Button {
            game.playSettingsFeedback()
            isGameCenterPresented = true
        } label: {
            Image(systemName: "trophy.fill")
                .font(.system(size: 17, weight: .black))
                .foregroundStyle(ArcadePalette.ink)
                .frame(width: 44, height: 44)
                .background(
                    LinearGradient(
                        colors: [ArcadePalette.cyan, ArcadePalette.violet],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Circle()
                )
                .overlay(Circle().stroke(ArcadePalette.ink, lineWidth: 2.5))
                .compositingGroup()
                .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 4)
                .shadow(color: ArcadePalette.cyan.opacity(0.35), radius: 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Leaderboard")
        .accessibilityHint("Opens the Game Center best score leaderboard")
        .transition(.scale.combined(with: .opacity))
    }
}

/// The pause a lifted finger brings: it sits under the score and the best, so
/// neither is covered by it, with the pause's banner under it once the banner
/// has a fill. A pause with no banner still says how to carry on rather than
/// leaving an empty ad box on the page.
private struct PauseOverlay: View {
    @ObservedObject var bannerAd: BannerAdService

    var body: some View {
        VStack(spacing: 10) {
            ArcadeLabel(
                "PAUSED — TOUCH TO PLAY ON",
                size: 15,
                fill: AnyShapeStyle(ArcadePalette.cyan),
                outline: 2,
                depth: 2,
                glow: ArcadePalette.cyan.opacity(0.5),
                tracking: 0.8
            )

            if bannerAd.isReady {
                PauseBannerView(service: bannerAd)
                    .frame(width: 320, height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(ArcadePalette.ink, lineWidth: 2)
                    )
                    .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.25), value: bannerAd.isReady)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Paused. Touch the screen to play on")
    }
}

/// How the run stands against the other players: "better than 35% of players",
/// on a trophy burst that floats over the field while the run carries on
/// underneath it. It never takes the touch, so nothing is paused for it.
private struct PercentileBanner: View {
    let percent: Int
    @State private var shown = false

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                StarburstShape(points: 14, innerRatio: 0.78)
                    .fill(LinearGradient(
                        colors: [ArcadePalette.yellow, ArcadePalette.orange],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    .overlay(
                        StarburstShape(points: 14, innerRatio: 0.78)
                            .stroke(ArcadePalette.ink, lineWidth: 3)
                    )
                    .shadow(color: ArcadePalette.orange.opacity(0.7), radius: 18)
                    .frame(width: 84, height: 84)
                Image(systemName: "trophy.fill")
                    .font(.system(size: 34, weight: .black))
                    .foregroundStyle(ArcadePalette.ink)
            }
            .rotationEffect(.degrees(shown ? 0 : -18))

            ArcadeLabel(
                "TOP \(percent)%",
                size: 32,
                fill: AnyShapeStyle(LinearGradient(
                    colors: [ArcadePalette.yellow, ArcadePalette.orange],
                    startPoint: .top,
                    endPoint: .bottom
                )),
                outline: 3,
                depth: 4,
                glow: ArcadePalette.orange.opacity(0.6),
                tracking: 2
            )

            ArcadeLabel(
                "BETTER THAN \(percent)% OF PLAYERS",
                size: 14,
                fill: AnyShapeStyle(Color.white),
                outline: 2,
                depth: 2,
                tracking: 0.6
            )
        }
        .scaleEffect(shown ? 1 : 0.6)
        .opacity(shown ? 1 : 0)
        .rotationEffect(.degrees(-4))
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.58)) {
                shown = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Better than \(percent)% of players")
    }
}

/// The countdown to a new round: a circle under the best score whose line runs
/// down as 5, 4, 3, 2, 1, 0, so the run's held moment is counted rather than
/// waited through. The run carries on at the music's faster pace at zero.
private struct RoundCountdownView: View {
    let round: Int
    let remaining: Double
    let total: Double

    /// How much of the circle is left: the line runs down as the count does.
    private var share: CGFloat {
        CGFloat(max(0, min(1, remaining / max(0.1, total))))
    }

    /// The number in the circle, from five down to zero.
    private var number: Int {
        max(0, min(5, Int(remaining.rounded(.up))))
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(ArcadePalette.ink.opacity(0.86))

            // The line runs down round the circle as the breather passes, so
            // the count is read at a glance without reading the number.
            Circle()
                .trim(from: 0, to: share)
                .stroke(
                    AngularGradient(
                        colors: [ArcadePalette.yellow, ArcadePalette.orange, ArcadePalette.pink],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 7, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .padding(5)

            Circle()
                .stroke(ArcadePalette.ink, lineWidth: 3)

            VStack(spacing: -3) {
                Text(verbatim: "ROUND \(round)")
                    .font(GameFonts.display(13))
                    .tracking(0.6)
                    .foregroundStyle(ArcadePalette.lime)

                Text(verbatim: "\(number)")
                    .font(GameFonts.display(38))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(number)))
                    .animation(.snappy(duration: 0.18), value: number)
            }
        }
        .frame(width: 96, height: 96)
        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 4)
        .shadow(color: ArcadePalette.orange.opacity(0.5), radius: 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Round \(round) in \(number)")
    }
}

/// The celebration a score earns. A hundred thousand is a banner over the field
/// and the run carries on; every bigger one holds the run and dims the field for
/// a breather, so the run never ends on a tile that fell behind the popup.
private struct ScoreCelebrationView: View {
    let milestone: ScoreMilestone
    let remaining: Double
    let onDismiss: () -> Void
    @State private var clapping = false

    var body: some View {
        ZStack {
            if milestone.holdsTheRun {
                ArcadePalette.ink.opacity(0.62)
                    .ignoresSafeArea()
            }

            VStack(spacing: 12) {
                clap

                ArcadeLabel(
                    milestone.headline,
                    size: milestone.holdsTheRun ? 58 : 36,
                    letterColors: ArcadePalette.rainbow,
                    outline: 4,
                    depth: 6,
                    glow: milestone.accent.opacity(0.6),
                    tracking: 1.5
                )
                .rotationEffect(.degrees(clapping ? 2 : -2))

                Text(verbatim: milestone.title)
                    .font(GameFonts.display(milestone.holdsTheRun ? 22 : 17))
                    .tracking(1.2)
                    .foregroundStyle(milestone.accent)
                    .multilineTextAlignment(.center)

                Text(verbatim: milestone.subtitle)
                    .font(GameFonts.display(milestone.holdsTheRun ? 15 : 13))
                    .foregroundStyle(.white.opacity(0.82))
                    .multilineTextAlignment(.center)

                if milestone.holdsTheRun {
                    countdown
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 22)
            .frame(maxWidth: 420)
            .background {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(LinearGradient(
                        colors: [
                            Color(red: 0.16, green: 0.07, blue: 0.30),
                            Color(red: 0.08, green: 0.035, blue: 0.18)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .stroke(milestone.accent.opacity(0.85), lineWidth: 2.5)
            }
            .compositingGroup()
            .shadow(color: ArcadePalette.ink.opacity(0.6), radius: 26, x: 0, y: 14)
            .frame(maxHeight: .infinity, alignment: milestone.holdsTheRun ? .center : .top)
            .padding(.top, milestone.holdsTheRun ? 0 : 96)
            // A banner over a run that carries on leaves the field alone; the
            // celebration that holds the run takes the tap to come back early.
            .allowsHitTesting(milestone.holdsTheRun)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
        .onAppear {
            clapping = false
            withAnimation { clapping = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(milestone.title) \(milestone.subtitle)")
        .accessibilityAddTraits(.isStaticText)
    }

    /// The claps the celebration throws, one ring after another, over a hand
    /// that keeps clapping and a shadow of the burst under it.
    private var clap: some View {
        ZStack {
            ForEach(0..<milestone.claps, id: \.self) { ring in
                Circle()
                    .stroke(milestone.accent.opacity(0.5), lineWidth: 3)
                    .frame(width: 92, height: 92)
                    .scaleEffect(clapping ? 2.0 + CGFloat(ring) * 0.4 : 0.55)
                    .opacity(clapping ? 0 : 0.85)
                    .animation(
                        .easeOut(duration: 1.1)
                            .repeatForever(autoreverses: false)
                            .delay(Double(ring) * 0.16),
                        value: clapping
                    )
            }

            Circle()
                .fill(milestone.accent.opacity(0.22))
                .frame(width: 116, height: 116)
                .blur(radius: 2)

            Image(systemName: "hands.clap.fill")
                .font(.system(size: milestone.holdsTheRun ? 54 : 38, weight: .black))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(clapping ? -14 : 12))
                .scaleEffect(clapping ? 1.12 : 0.94)
                .animation(
                    .easeInOut(duration: 0.34).repeatForever(autoreverses: true),
                    value: clapping
                )
        }
        .frame(height: milestone.holdsTheRun ? 130 : 96)
        .accessibilityHidden(true)
    }

    /// The breather's countdown, so the player sees how long the field is held.
    private var countdown: some View {
        VStack(spacing: 7) {
            Capsule()
                .fill(Color.white.opacity(0.18))
                .frame(width: 210, height: 8)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(milestone.accent)
                        .frame(
                            width: 210 * min(1, max(0, remaining / milestone.breatherSeconds)),
                            height: 8
                        )
                }

            Text(verbatim: remaining > 0.6
                ? "Back in \(Int(remaining.rounded()))"
                : "Back in a moment")
                .font(GameFonts.display(13))
                .tracking(1.1)
                .foregroundStyle(.white.opacity(0.78))
        }
        .accessibilityLabel("Back in \(Int(max(0, remaining).rounded())) seconds")
    }
}

/// The current look's backdrop, cross-fading when the look changes. Textured and
/// drawn looks both arrive as one image from `ThemeArt`, so they cross-fade the
/// same way and neither one has to be decoded on screen.
private struct ThemeBackground: View {
    let themeIndex: Int
    @State private var backdrop: UIImage?

    var body: some View {
        ZStack {
            Color(red: 0.106, green: 0.078, blue: 0.188)
            if let backdrop {
                Image(uiImage: backdrop)
                    .resizable()
                    .scaledToFill()
                    .id(themeIndex)
                    .transition(.opacity)
            }
        }
        .clipped()
        .animation(.easeInOut(duration: 0.6), value: themeIndex)
        .task(id: themeIndex) {
            // A look's backdrop is 780 x 1688 painted pixels, and painting them
            // on the main thread is a freeze the player feels. It is prepared on
            // a background queue instead, and the field keeps its plain colour
            // for the moment until the pixels land.
            ThemeArt.shared.prefetch(theme: themeIndex)
            if let ready = ThemeArt.shared.cachedBackground(theme: themeIndex) {
                backdrop = ready
                return
            }
            backdrop = nil
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                if let ready = ThemeArt.shared.cachedBackground(theme: themeIndex) {
                    backdrop = ready
                    return
                }
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    ContentView()
}
