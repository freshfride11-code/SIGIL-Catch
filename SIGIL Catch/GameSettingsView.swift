import StoreKit
import SwiftUI

struct GameSettingsView: View {
    @ObservedObject var game: GameSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.requestReview) private var requestReview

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
                .fill(ArcadePalette.pink.opacity(0.13))
                .frame(width: 250, height: 250)
                .blur(radius: 70)
                .offset(x: 155, y: -360)
                .allowsHitTesting(false)

            Circle()
                .fill(ArcadePalette.cyan.opacity(0.10))
                .frame(width: 230, height: 230)
                .blur(radius: 70)
                .offset(x: -170, y: 280)
                .allowsHitTesting(false)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    header

                    settingsGroup(title: "SOUND & MUSIC", icon: "waveform", tint: ArcadePalette.pink) {
                        VStack(spacing: 0) {
                            SettingsToggleRow(
                                title: "Sound",
                                subtitle: "Master audio on or off",
                                symbol: "speaker.wave.2.fill",
                                tint: ArcadePalette.pink,
                                isOn: game.soundEnabled,
                                action: game.toggleSound
                            )
                            rowDivider
                            SettingsToggleRow(
                                title: "Music",
                                subtitle: "Toggle the soundtrack",
                                symbol: "music.note",
                                tint: ArcadePalette.violet,
                                isOn: game.musicEnabled,
                                action: game.toggleMusic
                            )
                            rowDivider
                            SettingsToggleRow(
                                title: "Personalized music",
                                subtitle: game.personalizedMusic
                                    ? "Plays more of what you like"
                                    : "Plays a random mix",
                                symbol: "music.note.list",
                                tint: ArcadePalette.lime,
                                isOn: game.personalizedMusic,
                                action: game.togglePersonalizedMusic
                            )
                            rowDivider
                            NavigationLink {
                                SoundCalibrationView(game: game, calibration: game.calibration)
                            } label: {
                                SettingsLinkRow(
                                    title: "Sound check",
                                    subtitle: game.calibration.isSet
                                        ? "Your sound delay is set"
                                        : "Line the beats up with the music",
                                    symbol: "tuningfork",
                                    tint: ArcadePalette.yellow
                                )
                            }
                            .buttonStyle(.plain)
                            rowDivider
                            Button(action: game.resetMusicRecommendationData) {
                                SettingsLinkRow(
                                    title: "Reset music data",
                                    subtitle: "Forget what this device has learned",
                                    symbol: "trash.fill",
                                    tint: ArcadePalette.red,
                                    trailing: "RESET"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    settingsGroup(title: "GAME FEEL", icon: "square.grid.2x2.fill", tint: ArcadePalette.cyan) {
                        VStack(spacing: 0) {
                            SettingsToggleRow(
                                title: "Haptics",
                                subtitle: "Feel every catch",
                                symbol: "hand.tap.fill",
                                tint: ArcadePalette.cyan,
                                isOn: game.hapticsEnabled,
                                action: game.toggleHaptics
                            )
                            rowDivider
                            SettingsToggleRow(
                                title: "Screen shake",
                                subtitle: "A little wobble when you miss",
                                symbol: "iphone",
                                tint: ArcadePalette.orange,
                                isOn: game.screenShakeEnabled,
                                action: game.toggleScreenShake
                            )
                        }
                    }

                    settingsGroup(title: "MORE FUN", icon: "gamecontroller.fill", tint: ArcadePalette.yellow) {
                        VStack(spacing: 0) {
                            NavigationLink {
                                HowToPlaySettingsView()
                            } label: {
                                SettingsLinkRow(
                                    title: "How to play",
                                    subtitle: "Quick tips for your next run",
                                    symbol: "hand.draw.fill",
                                    tint: ArcadePalette.lime
                                )
                            }
                            .buttonStyle(.plain)
                            rowDivider
                            NavigationLink {
                                LegalReaderView()
                            } label: {
                                SettingsLinkRow(
                                    title: "Terms & privacy",
                                    subtitle: "The terms and privacy policy",
                                    symbol: "doc.text.fill",
                                    tint: ArcadePalette.violet
                                )
                            }
                            .buttonStyle(.plain)
                            rowDivider
                            Button(action: rateGame) {
                                SettingsLinkRow(
                                    title: "Rate Ballaster!",
                                    subtitle: "Tell us how it plays",
                                    symbol: "star.fill",
                                    tint: ArcadePalette.pink,
                                    trailing: "RATE"
                                )
                            }
                            .buttonStyle(.plain)
                            rowDivider
                            Button {
                                game.replayFirstRun()
                                dismiss()
                            } label: {
                                SettingsLinkRow(
                                    title: "Replay first run",
                                    subtitle: "Play the lesson from its first tile again",
                                    symbol: "arrow.counterclockwise.circle.fill",
                                    tint: ArcadePalette.cyan,
                                    trailing: "REPLAY"
                                )
                            }
                            .buttonStyle(.plain)
                            rowDivider
                            Button(action: game.restoreDefaultSettings) {
                                SettingsLinkRow(
                                    title: "Restore defaults",
                                    subtitle: "Turn all game settings back on",
                                    symbol: "arrow.counterclockwise",
                                    tint: ArcadePalette.orange,
                                    trailing: "RESET"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
    }

    /// Opens the App Store's write-review page when the app's id is on file, so
    /// a player can rate even when iOS has already spent the system prompt.
    private func rateGame() {
        game.playSettingsFeedback()
        if let url = ReviewPrompt.writeReviewURL(
            appStoreID: ApiKeyManager.shared.get(key: ReviewPrompt.appStoreIDKey)
        ) {
            openURL(url)
        } else {
            requestReview()
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            ArcadeLabel(
                "SETTINGS",
                size: 34,
                fill: AnyShapeStyle(LinearGradient(
                    colors: [ArcadePalette.yellow, ArcadePalette.orange],
                    startPoint: .top,
                    endPoint: .bottom
                )),
                outline: 3,
                depth: 4,
                glow: ArcadePalette.orange.opacity(0.32),
                tracking: 1.5
            )

            Spacer(minLength: 12)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(ArcadePalette.pink.gradient, in: Circle())
                    .overlay(Circle().stroke(ArcadePalette.ink, lineWidth: 2.5))
                    .compositingGroup()
                    .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close settings")
        }
    }

    private func settingsGroup<Content: View>(
        title: String,
        icon: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(tint)
                Text(title)
                    .font(GameFonts.display(14))
                    .tracking(1.8)
                    .foregroundStyle(tint)
            }
            .padding(.leading, 4)

            content()
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(
                    LinearGradient(
                        colors: [Color.white.opacity(0.085), Color.white.opacity(0.045)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 21, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(tint.opacity(0.52), lineWidth: 1.6))
                .compositingGroup()
                .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 5)
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.11))
            .frame(height: 1)
            .padding(.leading, 62)
            .padding(.trailing, 12)
    }

}

private struct SettingsToggleRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(tint.opacity(0.42), lineWidth: 1))

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(GameFonts.display(16))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.60))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 4)

                SettingsOnOffPill(isOn: isOn)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(isOn ? "on" : "off")")
        .accessibilityHint("Double-tap to toggle")
    }
}

private struct SettingsLinkRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .black))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(tint.opacity(0.42), lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(GameFonts.display(16))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.60))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Spacer(minLength: 4)

            if let trailing {
                Text(trailing)
                    .font(GameFonts.display(10))
                    .tracking(0.8)
                    .foregroundStyle(ArcadePalette.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(ArcadePalette.yellow, in: Capsule())
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(.white.opacity(0.54))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

private struct SettingsOnOffPill: View {
    let isOn: Bool

    var body: some View {
        HStack(spacing: 5) {
            if isOn {
                Text("ON")
                Spacer(minLength: 0)
                knob
            } else {
                knob
                Spacer(minLength: 0)
                Text("OFF")
            }
        }
        .font(GameFonts.display(10))
        .tracking(0.4)
        .foregroundStyle(isOn ? ArcadePalette.ink : .white.opacity(0.84))
        .padding(.horizontal, 5)
        .frame(width: 68, height: 34)
        .background(isOn ? ArcadePalette.lime : Color.white.opacity(0.10), in: Capsule())
        .overlay(Capsule().stroke(isOn ? ArcadePalette.lime.opacity(0.85) : .white.opacity(0.22), lineWidth: 1))
        .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isOn)
        .accessibilityHidden(true)
    }

    private var knob: some View {
        Circle()
            .fill(isOn ? .white : ArcadePalette.pink)
            .frame(width: 24, height: 24)
            .overlay(Circle().stroke(ArcadePalette.ink.opacity(0.30), lineWidth: 1))
            .shadow(color: ArcadePalette.ink.opacity(0.25), radius: 2, x: 0, y: 1)
    }
}

private struct HowToPlaySettingsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.12, green: 0.055, blue: 0.24), Color(red: 0.075, green: 0.035, blue: 0.17)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            Label("BACK", systemImage: "chevron.left")
                                .font(GameFonts.display(13))
                                .tracking(1)
                                .foregroundStyle(ArcadePalette.yellow)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }

                    ArcadeLabel(
                        "HOW TO PLAY",
                        size: 30,
                        fill: AnyShapeStyle(LinearGradient(
                            colors: [ArcadePalette.cyan, ArcadePalette.violet],
                            startPoint: .top,
                            endPoint: .bottom
                        )),
                        outline: 3,
                        depth: 4,
                        tracking: 1
                    )

                    VStack(spacing: 12) {
                        guideCard(number: "01", title: "HOLD TO START", detail: "Press and hold the play field to launch your run.", tint: ArcadePalette.yellow, icon: "hand.point.up.left.fill")
                        guideCard(number: "02", title: "CATCH THE TILES", detail: "Drag left and right to steer the orb into falling tiles.", tint: ArcadePalette.cyan, icon: "arrow.left.and.right")
                        guideCard(number: "03", title: "AIM FOR PERFECT", detail: "Hit the middle of each tile to build a streak and score bigger.", tint: ArcadePalette.pink, icon: "sparkles")
                        guideCard(number: "04", title: "KEEP IT GOING", detail: "Miss a tile and the run ends. Tap to reset, then hold to play again.", tint: ArcadePalette.lime, icon: "arrow.clockwise")
                    }
                }
                .padding(22)
                .padding(.top, 16)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func guideCard(number: String, title: String, detail: String, tint: Color, icon: String) -> some View {
        HStack(spacing: 12) {
            Text(number)
                .font(GameFonts.display(15))
                .foregroundStyle(ArcadePalette.ink)
                .frame(width: 34, height: 34)
                .background(tint, in: Circle())
                .overlay(Circle().stroke(ArcadePalette.ink, lineWidth: 2))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(GameFonts.display(15))
                    .tracking(0.5)
                    .foregroundStyle(tint)
                Text(detail)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            Image(systemName: icon)
                .font(.system(size: 20, weight: .black))
                .foregroundStyle(tint.opacity(0.88))
        }
        .padding(14)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(tint.opacity(0.45), lineWidth: 1.4))
    }
}
