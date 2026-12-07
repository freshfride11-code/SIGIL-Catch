import Combine
import GroupActivities
import SwiftUI

/// A run of SIGIL Catch that one person shares with the people on a FaceTime
/// call. Both phones build their field from the same seed, so the tiles are the
/// same run, and only the scores cross the wire: every phone plays its own field
/// at its own frame rate, so a slow network can never stutter the game.
struct PlayTogetherActivity: GroupActivity {
    /// The seed both fields are built from. One person draws it when the run
    /// starts and it travels in the invitation, so no tile is ever sent.
    var seed: UInt64

    static let activityIdentifier = "com.allertackie.ballastergame.same-run"

    var metadata: GroupActivityMetadata {
        var metadata = GroupActivityMetadata()
        metadata.title = "Same run, live score"
        metadata.type = .generic
        return metadata
    }
}

/// A score as it travels between phones: how far this run has got, and which
/// run it belongs to, so a run that starts again is not read as the last one.
struct PlayTogetherScore: Codable, Sendable {
    let seed: UInt64
    let score: Int
    let round: Int
}

/// The people in a FaceTime call who are playing the same run.
///
/// The game shares itself through Group Activities, which uses the call to put
/// every phone in one session: the system asks whether to share when a call is
/// live, and the session's messenger carries the scores. Nothing here starts on
/// its own without a call, and nothing is sent when there is no group.
@MainActor
final class PlayTogether: ObservableObject {
    /// True while a FaceTime call is live, so the game can be shared in it.
    @Published private(set) var isOnCall = false
    /// True once the group is playing, on this phone or another one.
    @Published private(set) var isPlaying = false
    /// How many people the run has, this phone included.
    @Published private(set) var playerCount = 0
    /// The score the other people have reached in this run.
    @Published private(set) var rivalScore = 0
    /// The seed the run is built from, once the group is playing.
    @Published private(set) var runSeed: UInt64?

    /// How often a score is sent: four times a second is live to the eye on
    /// the other phone, and a few bytes on the wire.
    static let scoreInterval: TimeInterval = 0.25

    private let call = GroupStateObserver()
    private var callSink: AnyCancellable?
    private var sessionSink: AnyCancellable?
    /// Waits for a run another person starts, so opening the game on a call
    /// that is already playing joins it rather than starting a run alone.
    private var incoming: Task<Void, Never>?
    private var listening: Task<Void, Never>?
    private var groupSession: GroupSession<PlayTogetherActivity>?
    private var messenger: GroupSessionMessenger?
    private var lastSentAt: TimeInterval = 0

    init() {
        isOnCall = call.isEligibleForGroupSession
        callSink = call.$isEligibleForGroupSession
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isOnCall in
                Task { @MainActor in self?.isOnCall = isOnCall }
            }
        incoming = Task { [weak self] in
            for await session in PlayTogetherActivity.sessions() {
                await MainActor.run { self?.join(session) }
            }
        }
    }

    /// Asks the system to share a run with the call. The system shows its own
    /// prompt, which offers playing alone as well, so a person on a call is
    /// never forced into the group. Nothing happens when there is no call.
    func start() {
        guard groupSession == nil else { return }
        Task {
            let activity = PlayTogetherActivity(seed: Self.freshSeed())
            switch await activity.prepareForActivation() {
            case .activationPreferred:
                _ = try? await activity.activate()
            default:
                return
            }
        }
    }

    /// Sends this phone's score to the others, at most four times a second.
    /// The message goes out best effort: a score that is missed is replaced by
    /// the next one, and the run on the other phone never waits on it. The end
    /// of a run is always sent, so the friend's panel reads the whole score.
    func publish(
        score: Int,
        round: Int,
        at now: TimeInterval = ProcessInfo.processInfo.systemUptime,
        final: Bool = false
    ) {
        guard isPlaying, let messenger, let runSeed else { return }
        guard final || now - lastSentAt >= Self.scoreInterval else { return }
        lastSentAt = now
        let message = PlayTogetherScore(seed: runSeed, score: score, round: round)
        Task {
            try? await messenger.send(message, to: .all)
        }
    }

    /// Leaves the group: the run carries on here, and the other phones stop
    /// expecting this one's score.
    func leave() {
        groupSession?.leave()
        forget()
    }

    // MARK: Session

    private func join(_ session: GroupSession<PlayTogetherActivity>) {
        guard groupSession == nil else { return }
        groupSession = session
        runSeed = session.activity.seed
        // The messenger is made best effort: a score that is lost on the wire is
        // replaced by the next one, and a run never waits for a delivery.
        let messenger = GroupSessionMessenger(session: session, deliveryMode: .unreliable)
        self.messenger = messenger
        sessionSink = session.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak session] state in
                guard let session else { return }
                Task { @MainActor in self?.apply(state, of: session) }
            }
        listening = Task { [weak self] in
            for await (score, _) in messenger.messages(of: PlayTogetherScore.self) {
                await MainActor.run { self?.receive(score) }
            }
        }
        session.join()
    }

    private func apply(_ state: GroupSession<PlayTogetherActivity>.State, of session: GroupSession<PlayTogetherActivity>) {
        switch state {
        case .joined:
            isPlaying = true
            playerCount = session.activeParticipants.count
        case .waiting:
            isPlaying = false
        case .invalidated:
            forget()
        @unknown default:
            break
        }
    }

    private func receive(_ message: PlayTogetherScore) {
        rivalScore = Self.rivalScore(after: message, on: runSeed, shown: rivalScore)
    }

    /// The friend's score after one of their messages arrives. A run's score
    /// only goes up, so a message that arrives late never takes it back down,
    /// and a message that belongs to another run says nothing about this one.
    /// A run that starts again is the same run on both phones: its score goes
    /// back to zero, so the friend's last run is put away with it.
    nonisolated static func rivalScore(after message: PlayTogetherScore, on seed: UInt64?, shown: Int) -> Int {
        guard let seed, message.seed == seed else { return shown }
        if message.round == 1, message.score == 0 { return 0 }
        return max(shown, message.score)
    }

    private func forget() {
        listening?.cancel()
        listening = nil
        sessionSink?.cancel()
        sessionSink = nil
        messenger = nil
        groupSession = nil
        runSeed = nil
        isPlaying = false
        playerCount = 0
        rivalScore = 0
    }

    private static func freshSeed() -> UInt64 {
        UInt64.random(in: 1...UInt64.max)
    }
}
