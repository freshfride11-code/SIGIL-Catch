import StoreKit
import SwiftUI

struct ContentView: View {
    @StateObject private var game = GameSession()
    @StateObject private var gameCenter = GameCenterService()
    /// The people on a FaceTime call playing the same run, when there are any.
    @StateObject private var together = PlayTogether()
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
    /// True once this launch has asked the system to share a run with a call, so
    /// a share set aside is not asked for again until the app is opened again.
    @State private var askedToPlayTogether = false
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

                        // The friend's score, on a run that is the same field
                        // on both phones: under the best, so neither score is
                        // covered by the other.
                        if together.isPlaying {
                            rivalPill
                                .transition(.scale(scale: 0.7).combined(with: .opacity))
                        }

                        // A call the run can be shared in: the game offers it
                        // under the best while the run is still to start.
                        if together.isOnCall, !together.isPlaying, game.phase == .ready {
                            playTogetherButton
                                .transition(.scale(scale: 0.7).combined(with: .opacity))
                        }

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

                        // The music counts four beats in before the first pad:
                        // the ball bounces on the spot and the field says what the
                        // one thing the hand does is, so the first pad is no
                        // surprise and nothing has to be explained.
                        if game.phase == .running && game.isCountingIn {
                            ArcadeLabel(
                                "DRAG TO STEER",
                                size: 20,
                                fill: AnyShapeStyle(LinearGradient(
                                    colors: [ArcadePalette.cyan, ArcadePalette.lime],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )),
                                outline: 2,
                                depth: 3,
                                glow: ArcadePalette.cyan.opacity(0.5),
                                tracking: 1
                            )
                            .padding(.top, 10)
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                            .accessibilityLabel("Drag to steer")
                        }

                        // The Perfects in a row, under the multiplier: it pops
                        // with every one, so a chain is seen climbing rather
                        // than only felt in the hand.
                        if game.phase == .running && game.perfectStreak > 1 {
                            perfectStreakBadge
                                .padding(.top, 6)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }

                        // A run pauses when the finger lifts. The pause sits
                        // under the score and the best, so it never covers
                        // them, and its banner is only shown once it has a
                        // fill rather than as an empty box.
                        if game.isPaused {
                            PauseOverlay(bannerAd: bannerAd) {
                                game.playSettingsFeedback()
                                game.endRun()
                            }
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

                    // A revived run waits for the player's hand: the field says
                    // so, and the same circle a round counts in runs 3, 2, 1
                    // once they touch, before the tiles fall again.
                    if game.revivePending {
                        ArcadeLabel(
                            "TOUCH TO CONTINUE",
                            size: 26,
                            fill: AnyShapeStyle(LinearGradient(
                                colors: [ArcadePalette.lime, ArcadePalette.cyan],
                                startPoint: .top,
                                endPoint: .bottom
                            )),
                            outline: 3,
                            depth: 4,
                            glow: ArcadePalette.lime.opacity(0.5),
                            tracking: 1
                        )
                        .position(x: fieldWidth / 2, y: fieldHeight * 0.42)
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                        .zIndex(14)
                    }

                    if game.reviveCountdownRemaining > 0 {
                        ReviveCountdownView(
                            remaining: game.reviveCountdownRemaining,
                            total: GameSession.reviveCountdownSeconds
                        )
                        .position(x: fieldWidth / 2, y: fieldHeight * 0.42)
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                        .zIndex(14)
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

                    // Yesterday's runs, once a day when the game opens: the day
                    // before added up, over the start screen. A tap puts it
                    // away, so a run is still one tap from here.
                    if let day = game.yesterday, hasAcceptedLegalDocuments,
                       !shouldShowFirstLaunchTutorial, game.phase == .ready {
                        YesterdayCard(day: day, onDismiss: game.dismissYesterdayCard)
                            .frame(width: columnWidth)
                            .position(x: fieldWidth / 2, y: fieldHeight * 0.44)
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                            .zIndex(9)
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
                .animation(.snappy(duration: 0.24), value: game.revivePending)
                .animation(.snappy(duration: 0.24), value: game.reviveCountdownRemaining > 0)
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
            // A player who has never finished the scripted first run plays it
            // next, so the game opens on its lesson rather than the endless run.
            game.prepareFirstCourse()
            // One ad is loaded in the background, so the game-over panel can
            // offer a revive without waiting on the network.
            ads.start()
            // And one full-screen ad is loaded for the end of a run.
            interstitial.start()
            // The pause banner is loaded with them, so a lifted finger has a
            // banner filled rather than waiting for one in front of it.
            bannerAd.start()
            // Decode the opening looks before the first run needs them.
            ThemeArt.shared.prefetch(theme: 0)
            ThemeArt.shared.prefetch(theme: 1)
            // And every look behind those, so no run ever paints a tile itself.
            ThemeArt.shared.prefetchAll()
            // A look added on the server arrives here, and is painted behind
            // the ones on screen: a new background needs no new build.
            GameThemes.add(await RemoteThemePack.fetch())
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                showReturnAdIfNeeded()
            case .background:
                // An ad over the game can take the app away and back around
                // it; that is the ad's own doing, not the player leaving.
                guard !isPresentingReturnAd else { return }
                // The player left the game for another app: the run pauses
                // fully and waits for their hand, and the moment it was left is
                // remembered, so a glance is told from a return from another app.
                leftGameAt = ProcessInfo.processInfo.systemUptime
                game.pauseForSystem()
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
        .onChange(of: together.isOnCall) { _, _ in
            askToPlayTogetherIfNeeded()
        }
        .onChange(of: game.launchReady) { _, ready in
            askToPlayTogetherIfNeeded()
            // The game is ready to play: yesterday's card goes up if it has not
            // been shown today, once the terms and the tutorial are out of the way.
            if ready, hasAcceptedLegalDocuments, !shouldShowFirstLaunchTutorial {
                game.showYesterdayCardIfNeeded()
            }
        }
        .onChange(of: hasAcceptedLegalDocuments) { _, _ in
            askToPlayTogetherIfNeeded()
            if hasAcceptedLegalDocuments, game.launchReady, !shouldShowFirstLaunchTutorial {
                game.showYesterdayCardIfNeeded()
            }
        }
        .onChange(of: together.isPlaying) { _, playing in
            game.sharedRunSeed = playing ? together.runSeed : nil
        }
        .onChange(of: together.runSeed) { _, seed in
            guard together.isPlaying else { return }
            game.sharedRunSeed = seed
        }
        .onChange(of: game.score) { _, score in
            // The score goes out about four times a second: the friend's score
            // stays live, and a score that is missed is replaced by the next.
            together.publish(score: score, round: game.round)
        }
        .onChange(of: game.phase) { _, phase in
            switch phase {
            case .running:
                // A run starts at zero on both phones: the friend's score goes
                // back to zero with this one rather than staying at the last run.
                together.publish(score: game.score, round: game.round, final: true)
            case .gameOver:
                together.publish(score: game.score, round: game.round, final: true)
            default:
                break
            }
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
            game.launchReady
                ? (game.isFirstCoursePending ? "Touch and drag!" : "Hold to start!")
                : "Loading…",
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
        .accessibilityLabel(game.isFirstCoursePending ? "Touch and drag" : "Hold to start")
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

    /// The Perfects in a row, on their own pill under the multiplier: it pops
    /// with every one and turns gold at five, and a Good takes it away, so the
    /// chain is seen climbing rather than only felt in the hand.
    private var perfectStreakBadge: some View {
        let hot = game.perfectStreak >= 5
        let color = hot ? ArcadePalette.yellow : ArcadePalette.cyan
        return HStack(spacing: 5) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .black))
            Text(verbatim: "PERFECT x\(game.perfectStreak)")
                .font(GameFonts.display(16))
                .tracking(1)
        }
        .foregroundStyle(ArcadePalette.ink)
        .padding(.horizontal, 13)
        .padding(.vertical, 5)
        .background(color, in: Capsule())
        .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 2.5))
        .compositingGroup()
        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
        .shadow(color: color.opacity(0.7), radius: 12)
        .rotationEffect(.degrees(hot ? 3 : -3))
        // Every Perfect pops the pill, so the count is felt as it climbs.
        .scaleEffect(game.streakPulse.isMultiple(of: 2) ? 1 : GameRules.streakPopScale)
        .animation(.spring(response: 0.18, dampingFraction: 0.42), value: game.streakPulse)
        .accessibilityLabel("\(game.perfectStreak) Perfects in a row")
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

    /// The end panel's words: a finished course says so plainly, a first run left
    /// short is one more try, and any other run says why it ended.
    private func panelHeadline(_ reason: GameEndReason) -> String {
        if reason == .courseCompleted { return "COURSE DONE!" }
        if game.showsTryAgain { return game.gameOverHeadline }
        return "\(reason.rawValue)!"
    }

    private func gameOverPanel(reason: GameEndReason) -> some View {
        VStack(spacing: 12) {
            ArcadeLabel(
                // The course's end is its own small panel: the pads it hit, the
                // perfects and the best combo. A first run left short of its
                // hits is one more try; any other run says why it ended.
                panelHeadline(reason),
                size: reason == .courseCompleted ? 34 : (game.showsTryAgain ? 34 : 54),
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

            // A finished course says what it was in one line: the pads it hit, the
            // perfects among them and the best combo, so a first run's score is
            // small, clear and worth reading.
            if reason == .courseCompleted {
                Text(verbatim: GameRules.courseLine(
                    hits: game.tilesCaught,
                    total: game.chart.tiles.count,
                    perfects: game.perfectCatches,
                    bestCombo: game.bestCombo
                ))
                .font(GameFonts.display(14))
                .tracking(0.6)
                .foregroundStyle(.white.opacity(0.86))
                .allowsHitTesting(false)
                .accessibilityLabel("Course finished")
            }

            // The run was the same field on both phones, so the higher score is
            // the better run of the same fall.
            if together.isPlaying {
                duelBadge
                    .allowsHitTesting(false)
            }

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

            if game.showsTryAgain {
                // One large Try again, at least 56 pt tall, which starts the
                // next run from the panel itself rather than the field behind it.
                Button {
                    game.playSettingsFeedback()
                    game.restartRunFromPanel(now: ProcessInfo.processInfo.systemUptime)
                } label: {
                    Text(verbatim: "TRY AGAIN")
                        .font(GameFonts.display(26))
                        .tracking(1.5)
                        .foregroundStyle(ArcadePalette.ink)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 56)
                        .background(ArcadePalette.lime, in: Capsule())
                        .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 3))
                        .compositingGroup()
                        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 4)
                        .shadow(color: ArcadePalette.lime.opacity(0.5), radius: 12)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                .accessibilityLabel("Try again")
            }

            // A try again already has its one large button, so the panel says it
            // once; every other run is still one tap on the field away.
            if !game.showsTryAgain {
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
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(game.gameOverHeadline). Score \(game.score), best \(game.bestScore). Tap to play again")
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

    // MARK: Play together

    /// The system asks once whether to share the run, when the app is opened
    /// during a call and is ready to play. Its prompt offers playing alone as
    /// well, so a call is never turned into a game the person did not ask for,
    /// and a share set aside is not asked for again until the app is opened
    /// again.
    private func askToPlayTogetherIfNeeded() {
        guard together.isOnCall, !together.isPlaying, !askedToPlayTogether,
              game.phase == .ready, game.launchReady,
              hasAcceptedLegalDocuments, !shouldShowFirstLaunchTutorial else { return }
        askedToPlayTogether = true
        together.start()
    }

    /// The friend's score on the shared run, under the best. It is the score the
    /// other phone last sent, a few bytes over the call, so the field here is
    /// never sent and never waited on.
    private var rivalPill: some View {
        HStack(spacing: 5) {
            Image(systemName: "shareplay")
                .font(.system(size: 12, weight: .black))
            Text(verbatim: "FRIEND \(together.rivalScore.formatted())")
                .font(GameFonts.display(16))
                .tracking(1.2)
        }
        .foregroundStyle(ArcadePalette.ink)
        .padding(.horizontal, 13)
        .padding(.vertical, 5)
        .background(ArcadePalette.cyan, in: Capsule())
        .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 2.5))
        .compositingGroup()
        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
        .rotationEffect(.degrees(2))
        .accessibilityLabel("Friend's score \(together.rivalScore)")
    }

    /// Sharing this run with the call. The system puts its own prompt over the
    /// game, so the person chooses who to share it with and can play alone.
    private var playTogetherButton: some View {
        Button {
            game.playSettingsFeedback()
            together.start()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "shareplay")
                    .font(.system(size: 14, weight: .black))
                Text(verbatim: "PLAY TOGETHER")
                    .font(GameFonts.display(16))
                    .tracking(0.9)
            }
            .foregroundStyle(ArcadePalette.ink)
            .padding(.horizontal, 15)
            .padding(.vertical, 6)
            .background(
                LinearGradient(
                    colors: [ArcadePalette.lime, ArcadePalette.cyan],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Capsule()
            )
            .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 2.5))
            .compositingGroup()
            .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
            .shadow(color: ArcadePalette.lime.opacity(0.5), radius: 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play together")
        .accessibilityHint("Shares the same run with the people on this FaceTime call")
    }

    /// How the shared run ended: the two scores and which run is ahead. It is
    /// the same field on both phones, so this is the same fall caught better.
    private var duelBadge: some View {
        let ahead = game.score >= together.rivalScore
        return HStack(spacing: 6) {
            Image(systemName: ahead ? "crown.fill" : "person.2.fill")
                .font(.system(size: 13, weight: .black))
            Text(verbatim: ahead
                ? "YOU WIN \(game.score.formatted())-\(together.rivalScore.formatted())"
                : "FRIEND WINS \(together.rivalScore.formatted())-\(game.score.formatted())")
                .font(GameFonts.display(17))
                .tracking(0.8)
        }
        .foregroundStyle(ArcadePalette.ink)
        .padding(.horizontal, 15)
        .padding(.vertical, 7)
        .background(ahead ? ArcadePalette.yellow : ArcadePalette.cyan, in: Capsule())
        .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 2.5))
        .compositingGroup()
        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)
        .shadow(color: (ahead ? ArcadePalette.yellow : ArcadePalette.cyan).opacity(0.6), radius: 12)
        .rotationEffect(.degrees(ahead ? 3 : -3))
        .accessibilityLabel(ahead ? "You win" : "Your friend wins")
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

/// Yesterday on one sticker: what the day before came to when the game is opened
/// for the first time that day. Its shape is the game's own — a candy header, the
/// grade on a starburst, the day's rows of numbers — and a tap puts it away, so
/// nothing here is a menu or a second screen.
private struct YesterdayCard: View {
    let day: DailyPerformance.Day
    let onDismiss: () -> Void
    @State private var shown = false

    /// The card's body: a pale cream, so the numbers sit on paper of the game's
    /// own rather than on the field's dark purple.
    private static let cardPaper = Color(red: 0.99, green: 0.96, blue: 0.88)

    var body: some View {
        Button(action: onDismiss) {
            VStack(spacing: 0) {
                ArcadeLabel(
                    "YESTERDAY",
                    size: 30,
                    fill: AnyShapeStyle(LinearGradient(
                        colors: [Color.white, ArcadePalette.cyan],
                        startPoint: .top,
                        endPoint: .bottom
                    )),
                    outline: 3,
                    depth: 4,
                    glow: ArcadePalette.violet.opacity(0.7),
                    tracking: 2
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    LinearGradient(
                        colors: [ArcadePalette.violet, ArcadePalette.pink],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

                gradeMedal
                    .padding(.top, 14)

                VStack(spacing: 0) {
                    cardRow(title: "TOTAL", value: day.total, color: ArcadePalette.yellow)
                    Capsule()
                        .fill(ArcadePalette.ink.opacity(0.16))
                        .frame(height: 2)
                    cardRow(title: "RUNS", value: day.runs, color: ArcadePalette.cyan)
                    Capsule()
                        .fill(ArcadePalette.ink.opacity(0.16))
                        .frame(height: 2)
                    cardRow(title: "BEST", value: day.best, color: ArcadePalette.lime)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(Self.cardPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(ArcadePalette.ink, lineWidth: 2.5)
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)

                ArcadeLabel(
                    "TAP TO PLAY ON",
                    size: 15,
                    fill: AnyShapeStyle(LinearGradient(
                        colors: [ArcadePalette.lime, ArcadePalette.cyan],
                        startPoint: .top,
                        endPoint: .bottom
                    )),
                    outline: 2,
                    depth: 2,
                    glow: ArcadePalette.lime.opacity(0.45),
                    tracking: 0.8
                )
                .padding(.vertical, 13)
            }
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Self.cardPaper)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(ArcadePalette.ink, lineWidth: 3.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .compositingGroup()
            .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 7)
            .shadow(color: ArcadePalette.violet.opacity(0.55), radius: 20)
            .rotationEffect(.degrees(-1.5))
            .scaleEffect(shown ? 1 : 0.85)
        }
        .buttonStyle(.plain)
        .onAppear {
            shown = false
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { shown = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Yesterday: \(day.total) points in \(day.runs) runs, best \(day.best), grade \(day.grade). Tap to play on"
        )
    }

    /// The day's grade on a starburst, the way a milestone is celebrated: the
    /// letter is read at a glance, and the rows say what it was made of.
    private var gradeMedal: some View {
        ZStack {
            StarburstShape(points: 14, innerRatio: 0.74)
                .fill(LinearGradient(
                    colors: [ArcadePalette.yellow, ArcadePalette.orange],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .overlay {
                    StarburstShape(points: 14, innerRatio: 0.74)
                        .stroke(ArcadePalette.ink, lineWidth: 3)
                }
                .frame(width: shown ? 106 : 92, height: shown ? 106 : 92)
                .shadow(color: ArcadePalette.orange.opacity(0.6), radius: 16)
                .animation(.spring(response: 0.42, dampingFraction: 0.58), value: shown)

            Text(verbatim: day.grade)
                .font(GameFonts.display(38))
                .foregroundStyle(ArcadePalette.pink)
                .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 2)
        }
        .frame(width: 112, height: 112)
    }

    private func cardRow(title: String, value: Int, color: Color) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: title)
                .font(GameFonts.display(18))
                .tracking(1.4)
                .foregroundStyle(ArcadePalette.ink.opacity(0.72))
            Spacer(minLength: 8)
            ArcadeLabel(
                value.formatted(),
                size: 26,
                fill: AnyShapeStyle(color),
                outline: 3,
                depth: 3,
                tracking: 1
            )
        }
        .padding(.vertical, 7)
    }
}

/// The pause a lifted finger brings: it sits under the score and the best, so
/// neither is covered by it, with the pause's banner under it once the banner
/// has a fill. A pause with no banner still says how to carry on rather than
/// leaving an empty ad box on the page.
private struct PauseOverlay: View {
    @ObservedObject var bannerAd: BannerAdService
    /// Ends the run from the pause, which is the only place it can be done: the
    /// field is held, so nothing is lost by stopping here.
    let onEndRun: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            ArcadeLabel(
                "PAUSED — TOUCH TO RESUME",
                size: 15,
                fill: AnyShapeStyle(ArcadePalette.cyan),
                outline: 2,
                depth: 2,
                glow: ArcadePalette.cyan.opacity(0.5),
                tracking: 0.8
            )

            // The banner is always mounted while a run is paused, so a banner
            // that fills later still shows; it draws nothing until it has a
            // fill, so a pause without one is clear space rather than a box.
            PauseBannerView(service: bannerAd)
                .frame(width: 320, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    if bannerAd.isReady {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(ArcadePalette.ink, lineWidth: 2)
                    }
                }
                .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 3)

            Button(action: onEndRun) {
                Text(verbatim: "END RUN")
                    .font(GameFonts.display(15))
                    .tracking(1)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(ArcadePalette.ink.opacity(0.55), in: Capsule())
                    .overlay(Capsule().stroke(ArcadePalette.cyan.opacity(0.7), lineWidth: 2))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End this run")
            .accessibilityHint("Stops the run and shows the score")
        }
        .animation(.snappy(duration: 0.25), value: bannerAd.isReady)
        .accessibilityElement(children: .contain)
    }
}

/// How the run stands against the other players: "better than 35% of players",
/// on a trophy burst of the game's own candy colours over the field, with the
/// run carrying on underneath. It has no card around it, never takes the touch,
/// and it is not linked to anything: the mark comes from the run's own score.
private struct PercentileBanner: View {
    let percent: Int
    @State private var shown = false

    var body: some View {
        VStack(spacing: 1) {
            ZStack {
                StarburstShape(points: 12, innerRatio: 0.76)
                    .fill(LinearGradient(
                        colors: [ArcadePalette.yellow, ArcadePalette.orange],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    .overlay(
                        StarburstShape(points: 12, innerRatio: 0.76)
                            .stroke(ArcadePalette.ink, lineWidth: 3)
                    )
                    .frame(width: shown ? 126 : 90, height: shown ? 126 : 90)
                    .shadow(color: ArcadePalette.orange.opacity(0.62), radius: 20)
                    .animation(.spring(response: 0.42, dampingFraction: 0.58), value: shown)

                Image(systemName: "trophy.fill")
                    .font(.system(size: 38, weight: .black))
                    .foregroundStyle(ArcadePalette.ink)
                    .scaleEffect(shown ? 1 : 0.7)
                    .animation(.spring(response: 0.42, dampingFraction: 0.55), value: shown)
            }
            .frame(width: 136, height: 136)

            ArcadeLabel(
                "TOP \(percent)%",
                size: 26,
                fill: AnyShapeStyle(LinearGradient(
                    colors: [ArcadePalette.yellow, ArcadePalette.orange],
                    startPoint: .top,
                    endPoint: .bottom
                )),
                outline: 3,
                depth: 3,
                glow: ArcadePalette.orange.opacity(0.6),
                tracking: 1.5
            )
            .scaleEffect(shown ? 1 : 0.7)

            ArcadeLabel(
                "BETTER THAN \(percent)% OF PLAYERS",
                size: 11,
                fill: AnyShapeStyle(Color.white),
                outline: 2,
                depth: 2,
                tracking: 0.4
            )
            .opacity(shown ? 1 : 0)
        }
        .rotationEffect(.degrees(-3))
        .onAppear {
            shown = false
            withAnimation { shown = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Better than \(percent)% of players")
    }
}

/// The countdown a revived run starts on: the same circle a round counts down
/// in, saying REVIVE with 3, 2, 1, 0, so play starts on a count the player
/// chose rather than behind the rewarded ad.
private struct ReviveCountdownView: View {
    let remaining: Double
    let total: Double

    private var share: CGFloat {
        CGFloat(max(0, min(1, remaining / max(0.1, total))))
    }

    private var number: Int {
        max(0, min(3, Int(remaining.rounded(.up))))
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(ArcadePalette.ink.opacity(0.86))

            Circle()
                .trim(from: 0, to: share)
                .stroke(
                    AngularGradient(
                        colors: [ArcadePalette.lime, ArcadePalette.cyan],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 7, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .padding(5)

            Circle()
                .stroke(ArcadePalette.ink, lineWidth: 3)

            VStack(spacing: -3) {
                Text(verbatim: "REVIVE")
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
        .shadow(color: ArcadePalette.lime.opacity(0.5), radius: 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Playing again in \(number)")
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

/// The celebration a score earns: a burst of the look's own colours with the
/// score inside it, floating over the field the run carries on in — no card
/// around it and no dark page behind it, so the run it celebrates still shows.
/// A bigger score holds the run for a breather, and the thin line under the
/// burst counts that down for the player.
private struct ScoreCelebrationView: View {
    let milestone: ScoreMilestone
    let remaining: Double
    let onDismiss: () -> Void
    @State private var burst = false

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                StarburstShape(points: 14, innerRatio: 0.74)
                    .fill(LinearGradient(
                        colors: [milestone.accent, ArcadePalette.ink.opacity(0.94)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    .overlay(
                        StarburstShape(points: 14, innerRatio: 0.74)
                            .stroke(ArcadePalette.ink, lineWidth: 3)
                    )
                    .frame(width: burst ? 158 : 112, height: burst ? 158 : 112)
                    .shadow(color: milestone.accent.opacity(0.62), radius: 22)
                    .animation(.spring(response: 0.42, dampingFraction: 0.56), value: burst)

                ArcadeLabel(
                    milestone.headline,
                    size: milestone.holdsTheRun ? 32 : 25,
                    letterColors: ArcadePalette.rainbow,
                    outline: 3,
                    depth: 4,
                    glow: milestone.accent.opacity(0.7),
                    tracking: 1
                )
                .scaleEffect(burst ? 1 : 0.55)
                .animation(.spring(response: 0.45, dampingFraction: 0.55), value: burst)

                // A few sparks in the look's own colour, thrown out of the
                // burst, so the celebration belongs to the look it happened in.
                ForEach(0..<8, id: \.self) { index in
                    Circle()
                        .fill(milestone.accent.opacity(0.9))
                        .frame(width: 5, height: 5)
                        .offset(
                            x: burst ? CGFloat(cos(Double(index) / 8 * 2 * .pi)) * 98 : 0,
                            y: burst ? CGFloat(sin(Double(index) / 8 * 2 * .pi)) * 98 : 0
                        )
                        .opacity(burst ? 0.9 : 0)
                        .animation(
                            .easeOut(duration: 0.85).repeatForever(autoreverses: true),
                            value: burst
                        )
                }
            }
            .frame(width: 178, height: 178)

            Text(verbatim: milestone.title)
                .font(GameFonts.display(milestone.holdsTheRun ? 16 : 13))
                .tracking(0.8)
                .foregroundStyle(milestone.accent)
                .multilineTextAlignment(.center)
                .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 2)
                .padding(.horizontal, 18)

            Text(verbatim: milestone.subtitle)
                .font(GameFonts.display(milestone.holdsTheRun ? 12 : 10))
                .tracking(0.4)
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)
                .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 2)
                .padding(.horizontal, 24)

            if milestone.holdsTheRun {
                Capsule()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 148, height: 5)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(milestone.accent)
                            .frame(
                                width: 148 * min(1, max(0, remaining / milestone.breatherSeconds)),
                                height: 5
                            )
                    }
                    .padding(.top, 8)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(maxHeight: .infinity, alignment: milestone.holdsTheRun ? .center : .top)
        .padding(.top, milestone.holdsTheRun ? 0 : 150)
        .allowsHitTesting(milestone.holdsTheRun)
        .onTapGesture(perform: onDismiss)
        .onAppear {
            burst = false
            withAnimation { burst = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(milestone.title) \(milestone.subtitle)")
        .accessibilityAddTraits(.isStaticText)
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
