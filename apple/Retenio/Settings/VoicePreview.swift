import AVFoundation
import Observation

@MainActor @Observable
final class VoicePreview: NSObject, AVAudioPlayerDelegate {
    @ObservationIgnored private(set) var player: AVAudioPlayer?
    @ObservationIgnored private var transition: Task<Void, Never>?
    @ObservationIgnored private var requestID = UUID()
    private(set) var failed = false

    func play(_ voice: ConversationVoice) {
        stop()
        failed = false
        // Each bundled clip contains the same greeting spoken by its GPT-Live voice.
        guard let url = Bundle.main.url(forResource: "voice-preview-\(voice.rawValue)", withExtension: "m4a") else {
            failed = true
            return
        }

        let id = requestID
        let previous = transition
        transition = Task {
            // Finish any outstanding audio-session change before starting the next one.
            await previous?.value
            guard requestID == id else { return }
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.delegate = self
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, options: .mixWithOthers)
                if try await session.activate() {
                    if requestID == id, await startPlayback(player), requestID == id {
                        self.player = player
                        return
                    }
                    player.stop()
                    _ = try? await session.deactivate()
                }
                if requestID == id { failed = true }
            } catch {
                if requestID == id { failed = true }
            }
        }
    }

    func stop() {
        requestID = UUID()
        guard let player else { return }
        self.player = nil
        player.stop()
        transition = Task {
            _ = try? await AVAudioSession.sharedInstance().deactivate()
        }
    }

    func stopAndWait() async {
        stop()
        await transition?.value
    }

    @concurrent
    private func startPlayback(_ player: AVAudioPlayer) async -> Bool {
        // AVAudioPlayer can activate the audio session as part of starting playback.
        player.play()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        finishPlayback(ObjectIdentifier(player), failed: !flag)
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        finishPlayback(ObjectIdentifier(player), failed: true)
    }

    private nonisolated func finishPlayback(_ playerID: ObjectIdentifier, failed: Bool) {
        Task { @MainActor [weak self] in
            guard let self, let player, ObjectIdentifier(player) == playerID else { return }
            stop()
            self.failed = failed
        }
    }
}
