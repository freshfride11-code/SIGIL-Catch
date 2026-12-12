import SwiftUI

/// Ballaster shell. The game is Neon Rain (NeonGameView): roll down the
/// highway, smash gold right notes to build the song, dark notes ruin it.
/// The old bouncing-ball core and its modes (themes, missions, duel, zen)
/// are on hold from 12 Dec 2026 — their code stays in the repo, unsurfaced,
/// until Allen revives them. The old tutorial video shows the old loop, so
/// it is no longer shown.
struct ContentView: View {
    @StateObject private var session = NeonSession()
    @StateObject private var gameCenter = GameCenterService()
    @AppStorage("ballaster-accepted-legal-documents")
    private var hasAcceptedLegalDocuments = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                NeonGameView(session: session)
                    .ignoresSafeArea()

                if !hasAcceptedLegalDocuments {
                    LegalConsentView(
                        onAgree: { hasAcceptedLegalDocuments = true },
                        topInset: geometry.safeAreaInsets.top,
                        bottomInset: geometry.safeAreaInsets.bottom
                    )
                    .ignoresSafeArea()
                }
            }
        }
        .onAppear {
            gameCenter.authenticate()
            session.onFinish = { score in
                gameCenter.submit(score: score)
            }
        }
    }
}
