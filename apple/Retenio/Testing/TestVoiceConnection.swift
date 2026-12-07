#if DEBUG && targetEnvironment(simulator)
    import Foundation

    /// Feeds representative server events through the normal call controller during UI tests.
    final class TestVoiceConnection: VoiceConnection {
        enum Scenario: String { case conversation, connecting, rejected, disconnected, farewell }

        var onEvent: ((VoiceSession.Event) -> Void)?
        var onDisconnect: (() -> Void)?
        let scenario: Scenario
        private var close: Task<Void, Never>?
        private var muted = false
        private var farewellStartedAt: ContinuousClock.Instant?
        private var didEmitFarewell = false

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
            if scenario == .farewell {
                emit(#"{"type":"session.input_transcript.delta","delta":"Goodbye","start_ms":500,"end_ms":900}"#)
                emit(#"{"type":"session.delegation.created","offset_ms":1000,"delegation":{"id":"farewell","target":"responses"}}"#)
                emit(#"{"type":"session.input_transcript.delta","delta":" and thanks!","start_ms":1020,"end_ms":1150}"#)
                emit(#"{"type":"session.output_transcript.delta","delta":"I'll end the call.","start_ms":1250,"end_ms":1600}"#)
                emit(
                    #"{"type":"response.event","delegation_id":"farewell","event":{"type":"response.output_item.done","item":{"id":"tool","type":"function_call","name":"end_call","call_id":"end-1"}}}"#
                )
                emit(#"{"type":"response.event","delegation_id":"farewell","event":{"type":"response.completed"}}"#)
                return
            }
            emit(#"{"type":"session.delegation.created","delegation":{"id":"search","target":"responses","response_id":"response-1"}}"#)
            emit(#"{"type":"response.event","delegation_id":"search","event":{"type":"response.web_search_call.searching","item_id":"item-1"}}"#)
            emit(#"{"type":"session.input_transcript.delta","delta":"How can I practice?","start_ms":0,"end_ms":500}"#)
            emit(#"{"type":"session.output_transcript.delta","delta":"Try explaining a topic aloud.","start_ms":600,"end_ms":1200}"#)
        }

        func setMuted(_ muted: Bool) { self.muted = muted }

        func resolveVoiceHangup(callIDs: [String], accepted: Bool) {
            guard scenario == .farewell, callIDs == ["end-1"], accepted else { return }
            farewellStartedAt = .now
        }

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

        func audioLevels() async -> (input: Float, output: Float, isOutputAudible: Bool) {
            let input: Float = muted ? 0 : 0.4
            guard scenario == .farewell else { return (input, 0.5, true) }
            guard let farewellStartedAt else { return (input, 0, false) }
            let elapsed = farewellStartedAt.duration(to: .now)
            if elapsed >= .milliseconds(2200), !didEmitFarewell {
                didEmitFarewell = true
                emit(#"{"type":"session.output_transcript.delta","delta":"Bye for now!","start_ms":3300,"end_ms":4000}"#)
            }
            let playingAcknowledgment = elapsed < .milliseconds(350)
            let playingFarewell = elapsed >= .milliseconds(2200) && elapsed < .milliseconds(3500)
            return (input, playingAcknowledgment ? 0.5 : 0, playingAcknowledgment || playingFarewell)
        }

        private func emit(_ json: String) {
            onEvent?(try! JSONDecoder().decode(VoiceSession.Event.self, from: Data(json.utf8)))
        }
    }
#endif
