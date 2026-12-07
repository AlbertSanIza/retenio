#if DEBUG && targetEnvironment(simulator)
    import Foundation

    /// Feeds representative server events through the normal call controller during UI tests.
    final class TestVoiceConnection: VoiceConnection {
        enum Scenario: String { case conversation, connecting, rejected, disconnected }

        var onEvent: ((VoiceSession.Event) -> Void)?
        var onDisconnect: (() -> Void)?
        let scenario: Scenario
        private var close: Task<Void, Never>?
        private var muted = false

        init(scenario: Scenario) { self.scenario = scenario }

        func connect(voice: ConversationVoice) async throws {
            try await Task.sleep(for: .milliseconds(400))
            if scenario == .rejected { throw VoiceError.connection("The test server rejected the call.") }
            if scenario == .connecting {
                try await Task.sleep(for: .seconds(35))
                return
            }
            emit(#"{"type":"session.started"}"#)
            if scenario == .disconnected {
                try await Task.sleep(for: .seconds(2))
                onDisconnect?()
                return
            }
            emit(#"{"type":"session.delegation.created","delegation":{"id":"search","target":"responses","response_id":"response-1"}}"#)
            emit(#"{"type":"response.event","delegation_id":"search","event":{"type":"response.web_search_call.searching","item_id":"item-1"}}"#)
            emit(#"{"type":"session.input_transcript.delta","delta":"How can I practice?","start_ms":0,"end_ms":500}"#)
            emit(#"{"type":"session.output_transcript.delta","delta":"Try explaining a topic aloud.","start_ms":600,"end_ms":1200}"#)
        }

        func setMuted(_ muted: Bool) { self.muted = muted }

        func requestClose() -> Bool {
            close = Task {
                try? await Task.sleep(for: .milliseconds(700))
                if !Task.isCancelled { emit(#"{"type":"session.closed"}"#) }
            }
            return true
        }

        func disconnect() {
            close?.cancel()
            onEvent = nil
            onDisconnect = nil
        }

        func audioLevels() async -> (input: Float, output: Float) { (muted ? 0 : 0.4, 0.5) }

        private func emit(_ json: String) {
            onEvent?(try! JSONDecoder().decode(VoiceSession.Event.self, from: Data(json.utf8)))
        }
    }
#endif
