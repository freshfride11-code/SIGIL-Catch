import SwiftUI

/// The sound check: four beats the player taps along to, so the phone's own
/// sound delay is measured rather than guessed, and two sliders to set the sound
/// and the picture by hand. The delays are saved on the device, and every run is
/// judged from the calibrated music clock.
struct SoundCalibrationView: View {
    @ObservedObject var game: GameSession
    @ObservedObject var calibration: SoundCalibration
    @Environment(\.dismiss) private var dismiss

    @State private var isBeating = false
    @State private var beatOn = false
    @State private var beatStartedAt: TimeInterval?
    @State private var taps: [Double] = []
    @State private var measured: Double?
    @State private var beatingTask: Task<Void, Never>?
    @State private var soundDelay: Double = 0
    @State private var pictureDelay: Double = 0

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.12, green: 0.055, blue: 0.24),
                    Color(red: 0.075, green: 0.035, blue: 0.17),
                    Color(red: 0.16, green: 0.045, blue: 0.21)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            Circle()
                .fill(ArcadePalette.cyan.opacity(0.12))
                .frame(width: 240, height: 240)
                .blur(radius: 70)
                .offset(x: 150, y: -320)
                .allowsHitTesting(false)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Button {
                            stopBeating()
                            dismiss()
                        } label: {
                            Label("BACK", systemImage: "chevron.left")
                                .font(GameFonts.display(13))
                                .tracking(1)
                                .foregroundStyle(ArcadePalette.yellow)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Back to settings")

                        Spacer()
                    }

                    ArcadeLabel(
                        "SOUND CHECK",
                        size: 30,
                        fill: AnyShapeStyle(LinearGradient(
                            colors: [ArcadePalette.lime, ArcadePalette.cyan],
                            startPoint: .top,
                            endPoint: .bottom
                        )),
                        outline: 3,
                        depth: 4,
                        glow: ArcadePalette.cyan.opacity(0.35),
                        tracking: 1
                    )

                    Text("Turn the music up, then tap the ring on each beat — four beats. Wearing the headphones you play in.")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.80))
                        .fixedSize(horizontal: false, vertical: true)

                    beatCard

                    delaysCard

                    warningCard
                }
                .padding(22)
                .padding(.top, 14)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .onAppear {
            soundDelay = calibration.audioOffset
            pictureDelay = calibration.visualOffset
        }
        .onDisappear(perform: stopBeating)
    }

    // MARK: The beats

    private var beatCard: some View {
        VStack(spacing: 14) {
            Button(action: tapOrStart) {
                ZStack {
                    Circle()
                        .fill(beatOn ? ArcadePalette.lime.opacity(0.30) : Color.white.opacity(0.07))
                        .frame(width: beatOn ? 176 : 164, height: beatOn ? 176 : 164)

                    Circle()
                        .stroke(
                            isBeating ? ArcadePalette.lime : ArcadePalette.cyan,
                            lineWidth: beatOn ? 7 : 4
                        )
                        .frame(width: 150, height: 150)

                    VStack(spacing: 2) {
                        Text(verbatim: isBeating ? "\(taps.count) / \(SoundCalibration.metronomeBeats)" : "TAP")
                            .font(GameFonts.display(isBeating ? 22 : 30))
                            .tracking(1)
                            .foregroundStyle(.white)
                        Text(verbatim: isBeating ? "TAP ON THE BEAT" : "TO CHECK THE BEAT")
                            .font(GameFonts.display(11))
                            .tracking(0.6)
                            .foregroundStyle(isBeating ? ArcadePalette.lime : ArcadePalette.cyan)
                    }
                }
                .frame(width: 190, height: 190)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isBeating ? "Tap on the beat" : "Start the sound check")
            .accessibilityHint(isBeating
                ? "Tap twice a second, on each tick"
                : "Plays four beats, then tells you your sound delay")

            if let measured {
                measuredRow(measured)
            } else if !isBeating, !taps.isEmpty {
                Text("Too few taps landed on a beat — tap the ring to try again.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(ArcadePalette.cyan.opacity(0.45), lineWidth: 1.5))
    }

    private func measuredRow(_ seconds: Double) -> some View {
        VStack(spacing: 10) {
            ArcadeLabel(
                measuredHeadline(seconds),
                size: 20,
                fill: AnyShapeStyle(LinearGradient(
                    colors: [ArcadePalette.yellow, ArcadePalette.orange],
                    startPoint: .top,
                    endPoint: .bottom
                )),
                outline: 3,
                depth: 3,
                glow: ArcadePalette.orange.opacity(0.4),
                tracking: 0.8
            )
            .multilineTextAlignment(.center)

            Button {
                game.playSettingsFeedback()
                calibration.setAudioOffset(seconds)
                soundDelay = calibration.audioOffset
                dismiss()
            } label: {
                Text(verbatim: "USE IT")
                    .font(GameFonts.display(18))
                    .tracking(1.2)
                    .foregroundStyle(ArcadePalette.ink)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 46)
                    .background(ArcadePalette.lime, in: Capsule())
                    .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 2.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Use this sound delay")
        }
    }

    /// What the beats came to, in the words the player thinks in: sound that
    /// arrives after the picture is late, before it is early.
    private func measuredHeadline(_ seconds: Double) -> String {
        let milliseconds = Int((abs(seconds) * 1000).rounded())
        if milliseconds < 15 { return "ON TIME!" }
        return seconds > 0 ? "\(milliseconds) MS LATE" : "\(milliseconds) MS EARLY"
    }

    private func tapOrStart() {
        if isBeating {
            recordTap()
        } else {
            startBeating()
        }
    }

    private func recordTap() {
        guard let started = beatStartedAt, taps.count < SoundCalibration.metronomeBeats else { return }
        taps.append(ProcessInfo.processInfo.systemUptime - started)
        if taps.count == SoundCalibration.metronomeBeats {
            withAnimation(.snappy(duration: 0.2)) { beatOn = false }
        }
    }

    /// Plays the four beats and listens for the taps under them. The beats are
    /// spaced on the same clock the taps are measured on, so the delay is the
    /// taps' own distance from the beat.
    private func startBeating() {
        stopBeating()
        taps.removeAll()
        measured = nil
        isBeating = true
        beatingTask = Task { @MainActor in
            // A moment before the first beat, so the hand is ready for it.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            beatStartedAt = ProcessInfo.processInfo.systemUptime
            for _ in 0..<SoundCalibration.metronomeBeats {
                guard !Task.isCancelled else { return }
                flashBeat()
                game.playCalibrationBeat()
                try? await Task.sleep(
                    for: .milliseconds(Int((SoundCalibration.metronomeBeatSeconds * 1000).rounded()))
                )
            }
            // A beat after the last one, so a tap that lands just behind it is
            // still counted rather than landing after the check.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            beatStartedAt = nil
            isBeating = false
            withAnimation(.snappy(duration: 0.2)) {
                beatOn = false
                measured = SoundCalibration.estimate(taps: taps)
            }
        }
    }

    private func flashBeat() {
        withAnimation(.easeOut(duration: 0.07)) { beatOn = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(95))
            withAnimation(.easeOut(duration: 0.22)) { beatOn = false }
        }
    }

    private func stopBeating() {
        beatingTask?.cancel()
        beatingTask = nil
        beatStartedAt = nil
        isBeating = false
    }

    // MARK: The delays

    private var delaysCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            delaySlider(
                title: "SOUND DELAY",
                detail: "Sound arriving after the picture",
                tint: ArcadePalette.cyan,
                value: $soundDelay,
                onChange: calibration.setAudioOffset
            )

            Rectangle()
                .fill(.white.opacity(0.11))
                .frame(height: 1)

            delaySlider(
                title: "PICTURE DELAY",
                detail: "A screen that shows the field late",
                tint: ArcadePalette.pink,
                value: $pictureDelay,
                onChange: calibration.setVisualOffset
            )

            Button {
                game.playSettingsFeedback()
                calibration.reset()
                soundDelay = 0
                pictureDelay = 0
                measured = nil
            } label: {
                Text(verbatim: "RESET BOTH")
                    .font(GameFonts.display(13))
                    .tracking(0.9)
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                    .background(Color.white.opacity(0.10), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1.4))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset both delays to none")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(ArcadePalette.pink.opacity(0.45), lineWidth: 1.5))
    }

    private func delaySlider(
        title: String,
        detail: String,
        tint: Color,
        value: Binding<Double>,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(verbatim: title)
                    .font(GameFonts.display(13))
                    .tracking(0.9)
                    .foregroundStyle(tint)
                Spacer(minLength: 6)
                Text(verbatim: millisecondsLabel(value.wrappedValue))
                    .font(GameFonts.display(14))
                    .tracking(0.4)
                    .foregroundStyle(.white)
            }

            Slider(
                value: value,
                in: -SoundCalibration.maximumOffsetSeconds...SoundCalibration.maximumOffsetSeconds
            )
            .tint(tint)
            .onChange(of: value.wrappedValue) { _, seconds in
                onChange(seconds)
            }
            .accessibilityLabel(title)
            .accessibilityValue(millisecondsLabel(value.wrappedValue))

            Text(verbatim: detail)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    private func millisecondsLabel(_ seconds: Double) -> String {
        let milliseconds = Int((seconds * 1000).rounded())
        if milliseconds == 0 { return "0 ms" }
        return milliseconds > 0 ? "+\(milliseconds) ms" : "\(milliseconds) ms"
    }

    private var warningCard: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "headphones")
                .font(.system(size: 18, weight: .black))
                .foregroundStyle(ArcadePalette.yellow)

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "BLUETOOTH HEADPHONES")
                    .font(GameFonts.display(13))
                    .tracking(0.8)
                    .foregroundStyle(ArcadePalette.yellow)
                Text("Wireless headphones add about 150 to 300 ms. Set the delay with the pair you play in — the speaker and wired headphones need little or none.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ArcadePalette.yellow.opacity(0.42), lineWidth: 1.4))
    }
}
