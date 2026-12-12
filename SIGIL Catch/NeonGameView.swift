import SwiftUI
import UIKit

// MARK: - Neon Rain game view
//
// Wet reflective neon highway, rain, equalizer walls that form the song,
// gold crystal right notes vs dark obsidian bad notes. Rendering is one
// Canvas driven by TimelineView at display refresh (120Hz on ProMotion);
// per-frame state is plain vars on the session — @Published fires only on
// judgements/HUD events, never per frame. Flat fills and alpha halos only:
// no shadow blur, no per-frame gradient allocation.

@MainActor
final class NeonSession: ObservableObject {
    enum Phase { case title, playing, paused, finished }

    @Published private(set) var phase: Phase = .title
    @Published private(set) var run = NeonRunState()
    @Published private(set) var judgement: (text: String, good: Bool, at: Double)?
    @Published private(set) var best: Int
    @Published var soundEnabled: Bool
    @Published var musicEnabled: Bool
    @Published var hapticsEnabled: Bool

    let chart = NeonChart.load()
    let audio = NeonAudio()
    private let haptics = GameHaptics()
    private let defaults = UserDefaults.standard

    // Fresh best for the new core; old-loop scores don't carry over.
    private static let bestKey = "ballaster-neon-best-v1"
    private static let soundKey = "sigil-catch-sound-enabled"
    private static let musicKey = "sigil-catch-music-enabled"
    private static let hapticsKey = "sigil-catch-haptics-enabled"

    // Per-frame state (plain vars, deliberately not @Published).
    var ballX: Double = 0            // -1 left … +1 right
    var targetX: Double = 0
    var steerLean: Double = 0
    var currentBeat: Double = -4
    var lastHitAt: Double = -10      // song seconds, for squash/flash
    var lastBadAt: Double = -10
    var particles: [NeonParticle] = []
    var rings: [NeonRing] = []

    private var startTime: Double = 0        // CACurrentMediaTime at count-in start
    private var pausedAt: Double = 0
    private var nextRowIndex = 0
    private var lastBeatPlayed = -1
    private var judgedRows: Set<Int> = []
    var onFinish: ((Int) -> Void)?

    init() {
        best = defaults.integer(forKey: Self.bestKey)
        soundEnabled = defaults.object(forKey: Self.soundKey) as? Bool ?? true
        musicEnabled = defaults.object(forKey: Self.musicKey) as? Bool ?? true
        hapticsEnabled = defaults.object(forKey: Self.hapticsKey) as? Bool ?? true
        audio.soundEnabled = soundEnabled
        audio.musicEnabled = musicEnabled
    }

    var countInSeconds: Double { Double(chart.countInBeats) * chart.beatDuration }
    var ruined: Bool { run.isRuined(atBeat: currentBeat) }

    func start() {
        run = NeonRunState()
        judgement = nil
        ballX = 0; targetX = 0; steerLean = 0
        currentBeat = -Double(chart.countInBeats)
        nextRowIndex = 0
        lastBeatPlayed = -1
        judgedRows = []
        particles = []; rings = []
        lastHitAt = -10; lastBadAt = -10
        phase = .playing
        startTime = CACurrentMediaTime()
        audio.soundEnabled = soundEnabled
        audio.musicEnabled = musicEnabled
        audio.startSong(countInSeconds: countInSeconds)
        if hapticsEnabled { haptics.prepare() }
    }

    func pause() {
        guard phase == .playing else { return }
        phase = .paused
        pausedAt = CACurrentMediaTime()
        audio.pauseSong()
    }

    func resume() {
        guard phase == .paused else { return }
        startTime += CACurrentMediaTime() - pausedAt
        phase = .playing
        audio.resumeSong()
    }

    func quitToTitle() {
        audio.stopSong()
        phase = .title
    }

    func steer(toX x: Double) {
        targetX = min(1.15, max(-1.15, x))
    }

    /// Advance the game. Called every frame by the view; cheap and
    /// allocation-light. Returns song seconds for effects timing.
    @discardableResult
    func update(now: Double) -> Double {
        guard phase == .playing else { return songSeconds }
        let elapsed = now - startTime
        // Beat 0 lands at count-in end + chart offset in the audio.
        currentBeat = (elapsed - countInSeconds - chart.offset) / chart.beatDuration

        // Smooth, tight steering: fast follow, slight lean into the move.
        let previous = ballX
        ballX += (targetX - ballX) * 0.38
        steerLean = (ballX - previous) * 6

        // Groove beats for the synth layers.
        let beatInt = Int(floor(currentBeat))
        if beatInt > lastBeatPlayed, beatInt >= 0 {
            lastBeatPlayed = beatInt
            audio.playBeat(beatInt, layers: run.layers, ruined: ruined)
        }

        // Judge rows as they reach the ball. Every row resolves.
        while nextRowIndex < chart.rows.count,
              chart.rows[nextRowIndex].beat <= currentBeat {
            let row = chart.rows[nextRowIndex]
            judge(row: row, index: nextRowIndex)
            nextRowIndex += 1
        }

        // Particles/rings age out.
        let t = songSeconds
        particles.removeAll { t - $0.born > $0.life }
        rings.removeAll { t - $0.born > 0.45 }

        if currentBeat >= chart.endBeat {
            finish()
        }
        return t
    }

    var songSeconds: Double { max(0, currentBeat) * chart.beatDuration }

    private func judge(row: NeonRow, index: Int) {
        guard !judgedRows.contains(index) else { return }
        judgedRows.insert(index)
        let result = NeonRunState.judge(row: row, ballX: ballX)
        let gained = run.apply(result, atBeat: row.beat)
        judgement = (result.label, result != .bad, songSeconds)
        let laneCentre = Double(row.rightLane - 1)
        switch result {
        case .perfect, .good:
            lastHitAt = songSeconds
            audio.playRightNote(midi: row.midi, perfect: result == .perfect,
                                layers: run.layers)
            audio.applyLayers(run.layers, ruined: false)
            burst(laneX: laneCentre, gold: true,
                  count: result == .perfect ? 26 : 16)
            rings.append(NeonRing(laneX: laneCentre, born: songSeconds,
                                  gold: true))
            if hapticsEnabled {
                haptics.play(result == .perfect ? .hitPerfect : .hitLight)
            }
            if let gained {
                judgement = ("\(gained.name) IN ♪", true, songSeconds)
                audio.playLayerUp()
                if hapticsEnabled { haptics.play(.levelUp) }
            }
        case .bad:
            lastBadAt = songSeconds
            audio.playBadNote()
            audio.applyLayers(run.layers, ruined: true)
            burst(laneX: ballX, gold: false, count: 20)
            rings.append(NeonRing(laneX: ballX, born: songSeconds, gold: false))
            if hapticsEnabled { haptics.play(.shake) }
        }
    }

    private func burst(laneX: Double, gold: Bool, count: Int) {
        guard particles.count < 240 else { return }
        for i in 0..<count {
            let angle = Double(i) / Double(count) * 2 * .pi
                + Double.random(in: -0.3...0.3)
            let speed = Double.random(in: 0.25...0.85)
            particles.append(NeonParticle(
                laneX: laneX, height: 0.12,
                vx: cos(angle) * speed, vy: abs(sin(angle)) * speed + 0.35,
                born: songSeconds, life: Double.random(in: 0.4...0.8),
                gold: gold, size: Double.random(in: 2...5)))
        }
    }

    private func finish() {
        phase = .finished
        audio.stopSong()
        if run.score > best {
            best = run.score
            defaults.set(best, forKey: Self.bestKey)
        }
        onFinish?(run.score)
    }

    func setSound(_ on: Bool) {
        soundEnabled = on
        defaults.set(on, forKey: Self.soundKey)
        audio.soundEnabled = on
        if !on { audio.stopSong() }
    }

    func setMusic(_ on: Bool) {
        musicEnabled = on
        defaults.set(on, forKey: Self.musicKey)
        audio.musicEnabled = on
        if !on { audio.stopSong() }
    }

    func setHaptics(_ on: Bool) {
        hapticsEnabled = on
        defaults.set(on, forKey: Self.hapticsKey)
        if on { haptics.prepare(); haptics.play(.switchedOn) }
    }
}

struct NeonParticle {
    var laneX: Double
    var height: Double
    var vx: Double
    var vy: Double
    var born: Double
    var life: Double
    var gold: Bool
    var size: Double
}

struct NeonRing {
    var laneX: Double
    var born: Double
    var gold: Bool
}

// MARK: - View

struct NeonGameView: View {
    @ObservedObject var session: NeonSession
    @State private var showSettings = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geo in
            ZStack {
                TimelineView(.animation(minimumInterval: nil, paused: session.phase == .paused)) { timeline in
                    Canvas { context, size in
                        let now = timeline.date.timeIntervalSinceReferenceDate
                        // TimelineView dates are wall-clock; convert to the
                        // media clock the session runs on.
                        let mediaNow = CACurrentMediaTime()
                        _ = now
                        let t = session.update(now: mediaNow)
                        NeonRenderer.draw(context: &context, size: size,
                                          session: session, songSeconds: t)
                    }
                }
                .ignoresSafeArea()

                hud(size: geo.size)

                if session.phase == .playing {
                    // Steering layer only while playing, so title/pause/end
                    // buttons and the HUD pause button stay tappable. It sits
                    // below the top HUD band.
                    Color.clear
                        .contentShape(Rectangle())
                        .padding(.top, 150)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let x = (value.location.x / geo.size.width) * 2 - 1
                                    session.steer(toX: x * 1.25)
                                }
                        )
                }

                switch session.phase {
                case .title: titleOverlay
                case .paused: pauseOverlay
                case .finished: endOverlay
                case .playing: EmptyView()
                }
            }
        }
        .background(Color(red: 0.34, green: 0.08, blue: 0.72).ignoresSafeArea())
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session.pause() }
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
    }

    // MARK: HUD

    @ViewBuilder
    private func hud(size: CGSize) -> some View {
        if session.phase == .playing || session.phase == .paused {
            VStack(spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(session.run.score)")
                            .font(.system(size: 40, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .shadow(color: .cyan.opacity(0.7), radius: 8)
                        if session.run.combo >= 2 {
                            Text("×\(session.run.combo) COMBO")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 1, green: 0.83, blue: 0.3))
                        }
                    }
                    Spacer()
                    Button {
                        session.phase == .playing ? session.pause() : session.resume()
                    } label: {
                        Image(systemName: session.phase == .playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                }
                layerPills
                if let judgement = session.judgement,
                   session.songSeconds - judgement.at < 0.9 {
                    Text(judgement.text)
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(judgement.good
                            ? Color(red: 1, green: 0.83, blue: 0.3)
                            : Color(red: 1, green: 0.35, blue: 0.4))
                        .shadow(color: .black.opacity(0.6), radius: 4)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 54)
            .allowsHitTesting(true)
        }
    }

    private var layerPills: some View {
        HStack(spacing: 6) {
            ForEach(NeonLayer.allCases, id: \.rawValue) { layer in
                let on = layer.rawValue <= session.run.layers && !session.ruined
                Text(layer.name)
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .foregroundStyle(on ? .black : .white.opacity(0.45))
                    .background(on
                        ? Color(red: 0.2, green: 0.95, blue: 1)
                        : Color.white.opacity(session.ruined ? 0.25 : 0.10),
                        in: Capsule())
            }
        }
    }

    // MARK: Overlays

    private var titleOverlay: some View {
        VStack(spacing: 14) {
            Spacer()
            Text("BALLASTER")
                .font(.system(size: 52, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .cyan.opacity(0.9), radius: 16)
            Text("NEON RAIN")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .tracking(8)
                .foregroundStyle(Color(red: 1, green: 0.35, blue: 0.85))
                .shadow(color: .pink.opacity(0.9), radius: 10)
            Text("Smash the gold notes to build the song.\nDark notes ruin it.")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.85))
            if session.best > 0 {
                Text("BEST \(session.best)")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 1, green: 0.83, blue: 0.3))
            }
            Button {
                session.start()
            } label: {
                Text("▶  BOUNCE WITH ME")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 34)
                    .padding(.vertical, 16)
                    .background(Color(red: 1, green: 0.83, blue: 0.3), in: Capsule())
                    .shadow(color: .orange.opacity(0.8), radius: 14)
            }
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
            }
            Spacer()
                .frame(height: 60)
        }
        .padding(.horizontal, 24)
    }

    private var pauseOverlay: some View {
        VStack(spacing: 18) {
            Text("PAUSED")
                .font(.system(size: 34, weight: .black, design: .rounded))
                .foregroundStyle(.white)
            Button("Resume") { session.resume() }
                .buttonStyle(NeonButtonStyle())
            Button("Restart") { session.start() }
                .buttonStyle(NeonButtonStyle())
            Button("Quit") { session.quitToTitle() }
                .buttonStyle(NeonButtonStyle())
        }
        .padding(28)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 24))
    }

    private var endOverlay: some View {
        let run = session.run
        return VStack(spacing: 12) {
            Text(run.grade)
                .font(.system(size: 84, weight: .black, design: .rounded))
                .foregroundStyle(Color(red: 1, green: 0.83, blue: 0.3))
                .shadow(color: .orange.opacity(0.9), radius: 18)
            Text("\(run.score)")
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            Text("BEST \(max(session.best, run.score))")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.7))
            VStack(spacing: 4) {
                statRow("Perfect", "\(run.perfects)")
                statRow("Good", "\(run.goods)")
                statRow("Bad notes", "\(run.badNotes)")
                statRow("Best combo", "×\(run.bestCombo)")
                statRow("Peak layers", "\(run.peakLayers)/5")
            }
            .padding(.vertical, 8)
            Button("Play again") { session.start() }
                .buttonStyle(NeonButtonStyle())
            Button("Title") { session.quitToTitle() }
                .buttonStyle(NeonButtonStyle())
        }
        .padding(28)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 24))
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.white.opacity(0.75))
            Spacer()
            Text(value).fontWeight(.bold).foregroundStyle(.white)
        }
        .font(.system(size: 16, design: .rounded))
        .frame(width: 220)
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Toggle("Sound", isOn: Binding(
                    get: { session.soundEnabled },
                    set: { session.setSound($0) }))
                Toggle("Music", isOn: Binding(
                    get: { session.musicEnabled },
                    set: { session.setMusic($0) }))
                Toggle("Haptics", isOn: Binding(
                    get: { session.hapticsEnabled },
                    set: { session.setHaptics($0) }))
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }
}

struct NeonButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .heavy, design: .rounded))
            .foregroundStyle(.black)
            .padding(.horizontal, 30)
            .padding(.vertical, 13)
            .background(Color(red: 0.2, green: 0.95, blue: 1), in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

// MARK: - Renderer

@MainActor
enum NeonRenderer {
    // Palette: explosive and bright, not dark neon. A hot candy sunset sky, an
    // electric cyan-and-pink highway and a gold note against a near-black bad
    // note, so the game shouts colour and a row is still read at a glance.
    static let skyTop = Color(red: 0.34, green: 0.08, blue: 0.72)
    static let skyBand = Color(red: 0.86, green: 0.16, blue: 0.62)
    static let skyLow = Color(red: 1.00, green: 0.45, blue: 0.36)
    static let horizonGlow = Color(red: 1.00, green: 0.86, blue: 0.18)
    static let cyan = Color(red: 0.10, green: 0.96, blue: 0.98)
    static let magenta = Color(red: 1.00, green: 0.16, blue: 0.62)
    static let gold = Color(red: 1.00, green: 0.84, blue: 0.16)
    static let goldHot = Color(red: 1.00, green: 0.98, blue: 0.72)
    static let obsidian = Color(red: 0.09, green: 0.03, blue: 0.16)
    static let badRed = Color(red: 1.00, green: 0.18, blue: 0.28)

    static func draw(context: inout GraphicsContext, size: CGSize,
                     session: NeonSession, songSeconds t: Double) {
        let w = size.width, h = size.height
        let beat = session.currentBeat
        let beatPhase = beat - floor(beat)
        let pulse = max(0, 1 - beatPhase * 2.2)
        let ruined = session.ruined && session.phase == .playing
        let layers = session.run.layers
        let horizon = h * 0.34
        let ballY = h * 0.84
        let centreX = w / 2 - CGFloat(session.ballX) * w * 0.06
            + CGFloat(session.steerLean) * -6
        let laneHalf = w * 0.30   // lane offset at ball depth

        func project(laneX: Double, zBeats: Double) -> (point: CGPoint, scale: Double) {
            // zBeats: beats ahead of the ball. Perspective squeeze to horizon.
            let depth = max(0, zBeats) / 8.0
            let scale = 1.0 / (1.0 + depth * 3.4)
            let y = horizon + (ballY - horizon) * CGFloat(pow(scale, 0.72))
            let x = centreX + CGFloat(laneX) * laneHalf * CGFloat(scale)
            return (CGPoint(x: x, y: y), scale)
        }

        // Sky: four flat bands of a hot sunset, so the top of the field burns
        // bright and the beat swells the glow at the horizon.
        context.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon * 0.45)),
                     with: .color(skyTop))
        context.fill(Path(CGRect(x: 0, y: horizon * 0.28, width: w,
                                 height: horizon * 0.34)),
                     with: .color(skyBand.opacity(0.9)))
        context.fill(Path(CGRect(x: 0, y: horizon * 0.55, width: w,
                                 height: horizon * 0.45)),
                     with: .color(skyLow.opacity(0.92)))
        // Horizon glow, hot yellow on every beat.
        context.fill(Path(ellipseIn: CGRect(x: w * 0.04, y: horizon - h * 0.11,
                                            width: w * 0.92, height: h * 0.20)),
                     with: .color(horizonGlow.opacity(0.45 + pulse * 0.30)))

        drawSkyline(context: &context, size: size, horizon: horizon, pulse: pulse)
        drawWalls(context: &context, size: size, horizon: horizon, ballY: ballY,
                  centreX: centreX, beat: beat, layers: layers,
                  ruined: ruined, pulse: pulse)
        drawFloor(context: &context, size: size, horizon: horizon, ballY: ballY,
                  centreX: centreX, laneHalf: laneHalf, beat: beat,
                  pulse: pulse, ruined: ruined)

        // Note rows, far to near.
        if session.phase == .playing || session.phase == .paused {
            let rows = session.chart.rows
            for row in rows.reversed() {
                let z = row.beat - beat
                if z < -0.35 || z > 8 { continue }
                for lane in 0..<3 {
                    let laneX = Double(lane - 1)
                    let (point, scale) = project(laneX: laneX, zBeats: max(0, z))
                    let fade = min(1, max(0.12, 1.15 - z / 8))
                    if lane == row.rightLane {
                        drawCrystal(context: &context, at: point, scale: scale,
                                    size: size, pulse: pulse, fade: fade,
                                    finale: row.isFinale, t: t)
                    } else {
                        drawObsidian(context: &context, at: point, scale: scale,
                                     size: size, fade: fade, t: t)
                    }
                }
            }
        }

        drawBall(context: &context, size: size, session: session,
                 ballY: ballY, laneHalf: laneHalf, centreX: centreX, t: t)
        drawParticles(context: &context, size: size, session: session,
                      ballY: ballY, laneHalf: laneHalf, centreX: centreX, t: t)
        drawRain(context: &context, size: size, session: session, t: t,
                 chorus: layers >= 4)

        // Bad-note red flash + chromatic fringe.
        let sinceBad = t - session.lastBadAt
        if sinceBad < 0.35 {
            let alpha = 0.28 * (1 - sinceBad / 0.35)
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .color(badRed.opacity(alpha)))
        }
        // Vignette: cheap edge bands.
        context.fill(Path(CGRect(x: 0, y: 0, width: w * 0.07, height: h)),
                     with: .color(.black.opacity(0.35)))
        context.fill(Path(CGRect(x: w * 0.93, y: 0, width: w * 0.07, height: h)),
                     with: .color(.black.opacity(0.35)))
    }

    private static func drawSkyline(context: inout GraphicsContext, size: CGSize,
                                    horizon: CGFloat, pulse: Double) {
        let w = size.width
        for i in 0..<26 {
            let seed = Double(i) * 12.9898
            let bw = w / 22
            let bh = size.height * (0.05 + 0.13 * frac(sin(seed) * 43758.5))
            let x = CGFloat(i) * bw - bw * 0.4
            context.fill(Path(CGRect(x: x, y: horizon - bh, width: bw * 0.82, height: bh)),
                         with: .color(Color(red: 0.03, green: 0.02, blue: 0.09)))
            // Lit windows / neon signs.
            for j in 0..<3 {
                let wy = horizon - bh + CGFloat(j + 1) * bh / 4
                let lit = frac(sin(seed + Double(j) * 7.3) * 12543.2) > 0.45
                if lit {
                    context.fill(Path(CGRect(x: x + bw * 0.18, y: wy,
                                             width: bw * 0.4, height: 2.5)),
                                 with: .color((i + j) % 2 == 0
                                    ? cyan.opacity(0.5 + pulse * 0.3)
                                    : magenta.opacity(0.5 + pulse * 0.3)))
                }
            }
        }
    }

    /// Equalizer walls: pillars streaming past on both sides, taller and
    /// brighter as layers build, glitching red and collapsing when ruined.
    private static func drawWalls(context: inout GraphicsContext, size: CGSize,
                                  horizon: CGFloat, ballY: CGFloat, centreX: CGFloat,
                                  beat: Double, layers: Int, ruined: Bool,
                                  pulse: Double) {
        let w = size.width, h = size.height
        let segments = 16
        for side in [-1.0, 1.0] {
            for i in 0..<segments {
                // Stream: segment position cycles toward the camera per beat.
                let cycle = (Double(i) + (beat.truncatingRemainder(dividingBy: 1))) / Double(segments)
                let depth = cycle  // 0 far … 1 near
                let scale = 0.12 + pow(depth, 1.6) * 1.15
                let yBase = horizon + (ballY - horizon) * CGFloat(pow(scale, 0.72))
                let x = centreX + CGFloat(side) * w * 0.52 * CGFloat(scale)
                let dance = 0.55 + 0.45 * sin(beat * 2.1 + Double(i) * 1.37 + side)
                var height = h * 0.34 * CGFloat(scale) * CGFloat(dance)
                    * CGFloat(0.35 + Double(layers) * 0.17)
                if ruined { height *= 0.32 }
                let width = max(2, w * 0.035 * CGFloat(scale))
                let colour = ruined ? badRed
                    : (i % 2 == 0 ? cyan : magenta)
                let alpha = ruined ? 0.75 : 0.28 + Double(layers) * 0.11 + pulse * 0.12
                let rect = CGRect(x: x - width / 2, y: yBase - height,
                                  width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2),
                             with: .color(colour.opacity(min(0.95, alpha))))
                // Wet reflection smear.
                context.fill(Path(CGRect(x: x - width / 2, y: yBase,
                                         width: width, height: height * 0.4)),
                             with: .color(colour.opacity(min(0.4, alpha * 0.4))))
            }
        }
    }

    private static func drawFloor(context: inout GraphicsContext, size: CGSize,
                                  horizon: CGFloat, ballY: CGFloat, centreX: CGFloat,
                                  laneHalf: CGFloat, beat: Double, pulse: Double,
                                  ruined: Bool) {
        let w = size.width, h = size.height
        // Wet candy road: a rich grape surface brightened by the sunset, so the
        // field is loud without the two-tone slab blur that costs frames.
        var floor = Path()
        floor.move(to: CGPoint(x: centreX - w * 0.16, y: horizon))
        floor.addLine(to: CGPoint(x: centreX + w * 0.16, y: horizon))
        floor.addLine(to: CGPoint(x: centreX + w * 0.85, y: h))
        floor.addLine(to: CGPoint(x: centreX - w * 0.85, y: h))
        floor.closeSubpath()
        context.fill(floor, with: .color(Color(red: 0.30, green: 0.03, blue: 0.42)))
        context.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)),
                     with: .color(Color(red: 0.16, green: 0.01, blue: 0.26).opacity(0.45)))

        // Lane lines converging to horizon, electric cyan over hot pink.
        for laneX in [-1.5, -0.5, 0.5, 1.5] {
            var line = Path()
            line.move(to: CGPoint(x: centreX + CGFloat(laneX) * laneHalf * 0.10, y: horizon))
            line.addLine(to: CGPoint(x: centreX + CGFloat(laneX) * laneHalf, y: h))
            context.stroke(line, with: .color((ruined ? badRed : magenta).opacity(0.7)),
                           lineWidth: 3)
            context.stroke(line, with: .color((ruined ? badRed : cyan).opacity(0.55)),
                           lineWidth: 1.2)
        }
        // Beat lines streaming toward camera, bright yellow on every beat.
        for i in 0..<8 {
            let z = Double(i) - beat.truncatingRemainder(dividingBy: 1)
            let depth = max(0, z) / 8
            let scale = 1.0 / (1.0 + depth * 3.4)
            let y = horizon + (ballY - horizon) * CGFloat(pow(scale, 0.72))
            let half = laneHalf * 1.5 * CGFloat(scale)
            var line = Path()
            line.move(to: CGPoint(x: centreX - half, y: y))
            line.addLine(to: CGPoint(x: centreX + half, y: y))
            context.stroke(line, with: .color(horizonGlow.opacity(0.30 + pulse * 0.35)),
                           lineWidth: 2)
        }
    }

    private static func drawCrystal(context: inout GraphicsContext, at point: CGPoint,
                                    scale: Double, size: CGSize, pulse: Double,
                                    fade: Double, finale: Bool, t: Double) {
        let base = size.width * 0.17 * CGFloat(scale) * (finale ? 1.5 : 1)
        let bob = CGFloat(sin(t * 3.2 + Double(point.x))) * base * 0.05
        let centre = CGPoint(x: point.x, y: point.y - base * 0.85 + bob)
        // Halo (bloom fake).
        context.fill(Path(ellipseIn: CGRect(x: centre.x - base * 1.5,
                                            y: centre.y - base * 1.5,
                                            width: base * 3, height: base * 3)),
                     with: .color(gold.opacity(0.16 * fade + pulse * 0.08)))
        // Reflection smear on wet floor.
        context.fill(Path(ellipseIn: CGRect(x: centre.x - base * 0.8,
                                            y: point.y,
                                            width: base * 1.6, height: base * 0.9)),
                     with: .color(gold.opacity(0.30 * fade)))
        // Crystal body: tall diamond gate.
        var crystal = Path()
        crystal.move(to: CGPoint(x: centre.x, y: centre.y - base * 1.25))
        crystal.addLine(to: CGPoint(x: centre.x + base * 0.62, y: centre.y))
        crystal.addLine(to: CGPoint(x: centre.x, y: centre.y + base * 1.25))
        crystal.addLine(to: CGPoint(x: centre.x - base * 0.62, y: centre.y))
        crystal.closeSubpath()
        context.fill(crystal, with: .color(gold.opacity(0.92 * fade)))
        // Inner light core.
        var core = Path()
        core.move(to: CGPoint(x: centre.x, y: centre.y - base * 0.72))
        core.addLine(to: CGPoint(x: centre.x + base * 0.32, y: centre.y))
        core.addLine(to: CGPoint(x: centre.x, y: centre.y + base * 0.72))
        core.addLine(to: CGPoint(x: centre.x - base * 0.32, y: centre.y))
        core.closeSubpath()
        context.fill(core, with: .color(goldHot.opacity(fade)))
    }

    private static func drawObsidian(context: inout GraphicsContext, at point: CGPoint,
                                     scale: Double, size: CGSize, fade: Double, t: Double) {
        let base = size.width * 0.19 * CGFloat(scale)
        let rect = CGRect(x: point.x - base * 0.62, y: point.y - base * 1.7,
                          width: base * 1.24, height: base * 1.7)
        // Dark reflection.
        context.fill(Path(ellipseIn: CGRect(x: point.x - base * 0.7, y: point.y,
                                            width: base * 1.4, height: base * 0.7)),
                     with: .color(badRed.opacity(0.20 * fade)))
        context.fill(Path(roundedRect: rect, cornerRadius: base * 0.14),
                     with: .color(obsidian.opacity(0.96 * fade)))
        context.stroke(Path(roundedRect: rect, cornerRadius: base * 0.14),
                       with: .color(badRed.opacity(0.55 * fade)), lineWidth: max(1, base * 0.045))
        // Glowing cracks.
        var crack = Path()
        crack.move(to: CGPoint(x: rect.minX + base * 0.25, y: rect.minY + base * 0.2))
        crack.addLine(to: CGPoint(x: rect.midX, y: rect.midY - base * 0.2))
        crack.addLine(to: CGPoint(x: rect.midX - base * 0.2, y: rect.midY + base * 0.25))
        crack.addLine(to: CGPoint(x: rect.maxX - base * 0.3, y: rect.maxY - base * 0.25))
        let flicker = 0.65 + 0.35 * sin(t * 7 + Double(point.x) * 0.05)
        context.stroke(crack, with: .color(badRed.opacity(flicker * fade)),
                       lineWidth: max(1, base * 0.05))
    }

    private static func drawBall(context: inout GraphicsContext, size: CGSize,
                                 session: NeonSession, ballY: CGFloat,
                                 laneHalf: CGFloat, centreX: CGFloat, t: Double) {
        let radius = size.width * 0.085
        let x = centreX + CGFloat(session.ballX) * laneHalf
        let sinceHit = t - session.lastHitAt
        let squash = sinceHit < 0.16 ? 1 - 0.16 * (1 - sinceHit / 0.16) : 1.0
        let bounce = abs(sin(session.currentBeat * .pi)) * radius * 0.22
        let y = ballY - radius - CGFloat(bounce)
        // Reflection.
        context.fill(Path(ellipseIn: CGRect(x: x - radius * 0.9, y: ballY + radius * 0.25,
                                            width: radius * 1.8, height: radius * 0.75)),
                     with: .color(magenta.opacity(0.35)))
        // Halo + trail glow.
        context.fill(Path(ellipseIn: CGRect(x: x - radius * 1.9, y: y - radius * 1.9,
                                            width: radius * 3.8, height: radius * 3.8)),
                     with: .color(magenta.opacity(0.20)))
        // Body: a glossy hot-candy orb, slight squash on hit, lean with steering.
        let ballRect = CGRect(x: x - radius / CGFloat(squash),
                              y: y - radius * CGFloat(squash),
                              width: radius * 2 / CGFloat(squash),
                              height: radius * 2 * CGFloat(squash))
        context.fill(Path(ellipseIn: ballRect),
                     with: .color(Color(red: 1.0, green: 0.24, blue: 0.52)))
        context.stroke(Path(ellipseIn: ballRect),
                       with: .color(.white.opacity(0.95)), lineWidth: 3)
        // Highlight.
        context.fill(Path(ellipseIn: CGRect(x: x - radius * 0.45, y: y - radius * 0.62,
                                            width: radius * 0.55, height: radius * 0.38)),
                     with: .color(.white.opacity(0.9)))
        // Spray from wet floor.
        for i in 0..<6 {
            let seed = Double(i) * 3.7 + floor(t * 14)
            let dx = CGFloat(frac(sin(seed) * 24634.6) - 0.5) * radius * 2.4
            let dy = CGFloat(frac(sin(seed + 9) * 12345.6)) * radius * 0.5
            context.fill(Path(ellipseIn: CGRect(x: x + dx, y: ballY - dy,
                                                width: 3, height: 3)),
                         with: .color(cyan.opacity(0.55)))
        }
    }

    private static func drawParticles(context: inout GraphicsContext, size: CGSize,
                                      session: NeonSession, ballY: CGFloat,
                                      laneHalf: CGFloat, centreX: CGFloat, t: Double) {
        for particle in session.particles {
            let age = t - particle.born
            let x = centreX + CGFloat(particle.laneX + particle.vx * age) * laneHalf
            let y = ballY - CGFloat(particle.height + particle.vy * age
                                    - 1.6 * age * age) * size.height * 0.32
            let alpha = max(0, 1 - age / particle.life)
            let s = CGFloat(particle.size)
            context.fill(Path(CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s)),
                         with: .color((particle.gold ? gold : badRed).opacity(alpha)))
        }
        for ring in session.rings {
            let age = t - ring.born
            let progress = age / 0.45
            let radius = size.width * 0.06 + CGFloat(progress) * size.width * 0.22
            let x = centreX + CGFloat(ring.laneX) * laneHalf
            context.stroke(Path(ellipseIn: CGRect(x: x - radius, y: ballY - radius * 0.4,
                                                  width: radius * 2, height: radius * 0.8)),
                           with: .color((ring.gold ? gold : badRed)
                               .opacity(max(0, 0.8 * (1 - progress)))),
                           lineWidth: 3)
        }
    }

    private static func drawRain(context: inout GraphicsContext, size: CGSize,
                                 session: NeonSession, t: Double, chorus: Bool) {
        let count = chorus ? 130 : 85
        let lean = CGFloat(session.steerLean) * 14 - 6
        var path = Path()
        for i in 0..<count {
            let seed = Double(i) * 17.31
            let speed = 0.55 + frac(sin(seed) * 9876.5) * 0.7
            let x0 = frac(sin(seed + 1) * 54321.9)
            let y0 = frac(sin(seed + 2) * 13579.3 + t * speed)
            let x = CGFloat(x0) * size.width + lean * CGFloat(y0)
            let y = CGFloat(y0) * size.height
            let length = 12 + CGFloat(speed) * 16
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + lean * 0.35, y: y + length))
        }
        context.stroke(path, with: .color(cyan.opacity(0.34)), lineWidth: 1.2)
        // Speed streaks at the edges.
        var streaks = Path()
        for i in 0..<14 {
            let seed = Double(i) * 29.7
            let y0 = frac(sin(seed) * 24680.1 + t * 1.6)
            let left = i % 2 == 0
            let x = left ? size.width * 0.02 : size.width * 0.98
            let y = CGFloat(y0) * size.height
            streaks.move(to: CGPoint(x: x, y: y))
            streaks.addLine(to: CGPoint(x: x + (left ? 1 : -1) * size.width * 0.05,
                                        y: y + size.height * 0.10))
        }
        context.stroke(streaks, with: .color(.white.opacity(0.16)), lineWidth: 2)
    }

    private static func frac(_ value: Double) -> Double {
        value - floor(value)
    }
}
