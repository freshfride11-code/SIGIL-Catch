import SwiftUI

/// The gate a new player meets once, before the first run: the terms and the
/// privacy policy, with the one button that accepts both. Nothing in the game
/// starts until it is accepted, and both documents stay in Settings so they can
/// be read again at any time.
struct LegalConsentView: View {
    let onAgree: () -> Void
    @State private var document: LegalDocument = .terms

    var body: some View {
        ZStack {
            LegalBackdrop()

            VStack(spacing: 14) {
                ArcadeLabel(
                    "BALLASTER",
                    size: 40,
                    letterColors: ArcadePalette.rainbow,
                    outline: 4,
                    depth: 5,
                    glow: ArcadePalette.pink.opacity(0.45),
                    tracking: 1.5
                )
                .accessibilityAddTraits(.isHeader)

                Text(verbatim: "Before your first run, read and accept the terms and the privacy policy.")
                    .font(GameFonts.display(15))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.82))

                LegalTabPicker(document: $document)

                LegalTextPane(document: document)

                Button(action: onAgree) {
                    Text(verbatim: "I AGREE")
                        .font(GameFonts.display(24))
                        .tracking(1.5)
                        .foregroundStyle(ArcadePalette.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(ArcadePalette.lime, in: Capsule())
                        .overlay(Capsule().stroke(ArcadePalette.ink, lineWidth: 3))
                        .compositingGroup()
                        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: 4)
                        .shadow(color: ArcadePalette.lime.opacity(0.5), radius: 14)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Accepts the terms and the privacy policy, and starts the game")

                Text(verbatim: "You can read both again in Settings.")
                    .font(GameFonts.display(12))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 18)
            // The words keep a column a phone can read on a wide screen.
            .frame(maxWidth: 560)
        }
    }
}

/// The same documents, opened from Settings, so a player can read them again
/// whenever they like instead of only on the first launch.
struct LegalReaderView: View {
    @State private var document: LegalDocument = .terms

    var body: some View {
        ZStack {
            LegalBackdrop()

            VStack(spacing: 14) {
                LegalTabPicker(document: $document)
                LegalTextPane(document: document)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 560)
        }
        .navigationTitle("Terms & privacy")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
    }
}

/// The two documents as tabs, one at a time.
private struct LegalTabPicker: View {
    @Binding var document: LegalDocument

    var body: some View {
        HStack(spacing: 8) {
            ForEach(LegalDocument.allCases) { item in
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        document = item
                    }
                } label: {
                    Text(verbatim: item.tabTitle)
                        .font(GameFonts.display(15))
                        .tracking(1.5)
                        .foregroundStyle(document == item ? ArcadePalette.ink : Color.white.opacity(0.8))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            document == item ? ArcadePalette.lime : Color.white.opacity(0.10),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(document == item ? .isSelected : [])
            }
        }
    }
}

/// One document, scrolling inside a card. The text is selectable, so a player
/// can copy the contact address out of it.
private struct LegalTextPane: View {
    let document: LegalDocument

    var body: some View {
        ScrollView(showsIndicators: true) {
            Text(verbatim: document.text)
                .font(.system(size: 13))
                .lineSpacing(4)
                .foregroundStyle(.white.opacity(0.88))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .textSelection(.enabled)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(
            Color.black.opacity(0.28),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .accessibilityLabel(document.title)
    }
}

/// The purple wash the settings screen uses, so the documents open on the same
/// screen the player already knows.
private struct LegalBackdrop: View {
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
                .fill(ArcadePalette.cyan.opacity(0.10))
                .frame(width: 230, height: 230)
                .blur(radius: 70)
                .offset(x: -170, y: 280)
                .allowsHitTesting(false)
        }
    }
}
