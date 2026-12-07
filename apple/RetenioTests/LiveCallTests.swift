#if targetEnvironment(simulator)
    import Foundation
    import Testing

    @testable import Retenio

    @Suite(.serialized) @MainActor struct LiveCallTests {
        @Test func callStartsWithSelectedVoiceAndWaitsForCloseWithoutPresentingTheCall() async throws {
            let connection = Connection()
            var connections = 0
            let call = LiveCall {
                connections += 1
                return connection
            }
            defer { call.end() }

            call.start()
            #expect(call.phase == .connecting)
            call.start()
            #expect(connections == 1)
            try await connect(call, using: connection)
            #expect(call.phase == .connected)
            #expect(call.startedAt != nil)
            #expect(!connection.muted)
            call.toggleMute()
            #expect(call.isMuted && connection.muted)
            call.toggleMute()
            #expect(!call.isMuted && !connection.muted)

            try connection.emit(#"{"type":"session.input_transcript.delta","delta":"Hello!"}"#)
            #expect(call.captions.user.text == "Hello!")
            call.end()
            #expect(call.phase == .ending)
            #expect(!call.isPresentingCall)
            #expect(connection.muted)
            #expect(connection.closeRequests == 1)
            call.start()
            call.end()
            #expect(connections == 1)
            #expect(connection.closeRequests == 1)

            try connection.emit(#"{"type":"session.closed"}"#)
            #expect(call.phase == .idle)
            #expect(!call.isMuted)
            #expect(call.startedAt == nil)
            #expect(connection.onEvent == nil)
            call.start()
            #expect(connections == 2)
            #expect(call.captions.user.text.isEmpty)
            call.end()
            #expect(call.phase == .idle)
        }

        @Test func closeTimeoutReleasesTheConnectionAndAllowsAnotherCall() async throws {
            let connection = Connection()
            let call = LiveCall { connection }
            defer { call.end() }
            call.start()
            try await connect(call, using: connection)

            call.end()
            #expect(call.phase == .ending)
            let deadline = ContinuousClock.now + .seconds(5)
            while call.phase == .ending, .now < deadline {
                try await Task.sleep(for: .milliseconds(30))
            }
            #expect(call.phase == .idle)
            #expect(connection.closeRequests == 1)
            #expect(connection.onEvent == nil)
            #expect(call.errorMessage == nil)
            call.start()
            #expect(call.phase == .connecting)
            call.end()
        }

        @Test func acknowledgmentErrorDoesNotUndoAHangup() async throws {
            let connection = Connection()
            let call = LiveCall { connection }
            defer { call.end() }
            call.start()
            try await connect(call, using: connection)

            try connection.emit(#"{"type":"session.delegation.created","offset_ms":1000,"delegation":{"id":"bye","target":"responses"}}"#)
            try connection.emit(
                #"{"type":"response.event","delegation_id":"bye","event":{"type":"response.output_item.done","item":{"id":"tool","type":"function_call","name":"end_call","call_id":"end-1"}}}"#
            )
            try connection.emit(#"{"type":"response.event","delegation_id":"bye","event":{"type":"response.completed"}}"#)
            #expect(connection.acknowledgedCalls == ["end-1"])
            try connection.emit(#"{"type":"error","error":{"client_event_id":"voice-hangup-test"}}"#)
            try connection.emit(#"{"type":"session.output_transcript.delta","delta":"Bye for now!","end_ms":1800}"#)

            connection.outputLevel = 0.5
            let audioDeadline = ContinuousClock.now + .seconds(2)
            while !call.isSpeaking, .now < audioDeadline { try await Task.sleep(for: .milliseconds(20)) }
            try #require(call.isSpeaking)
            connection.outputLevel = 0
            let closeDeadline = ContinuousClock.now + .seconds(4)
            while call.phase == .connected, .now < closeDeadline { try await Task.sleep(for: .milliseconds(20)) }
            #expect(connection.closeRequests == 1)
            #expect(call.phase == .ending)
            #expect(call.errorMessage == nil)
            try connection.emit(#"{"type":"session.closed"}"#)
        }

        @Test func delegationValidationFailureKeepsTheVoiceCallActive() async throws {
            let connection = Connection()
            let call = LiveCall { connection }
            defer { call.end() }
            call.start()
            try await connect(call, using: connection)

            try connection.emit(#"{"type":"session.delegation.created","delegation":{"id":"search","target":"responses"}}"#)
            #expect(call.workStatus == .working)
            try connection.emit(#"{"type":"error","error":{"code":"responses_validation_failed"}}"#)
            #expect(call.phase == .connected)
            #expect(call.workStatus == nil)
            #expect(call.errorMessage != nil)
            #expect(connection.closeRequests == 0)
            try connection.emit(#"{"type":"session.output_transcript.delta","delta":"We can keep talking."}"#)
            #expect(call.captions.assistant.text == "We can keep talking.")
            call.end()
            call.errorMessage = nil
            try connection.emit(#"{"type":"error","error":{"code":"responses_validation_failed"}}"#)
            #expect(call.phase == .ending)
            #expect(call.errorMessage == nil)
            try connection.emit(#"{"type":"session.closed"}"#)
        }

        private func connect(_ call: LiveCall, using connection: Connection) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while connection.voice == nil, call.isPresentingCall, .now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(connection.voice == AppSettings.shared.voice)
            try connection.emit(#"{"type":"session.started"}"#)
        }

        private final class Connection: VoiceConnection {
            var onEvent: ((VoiceSession.Event) -> Void)?
            var onDisconnect: (() -> Void)?
            var voice: ConversationVoice?
            var muted = true
            var closeRequests = 0
            var acknowledgedCalls: [String] = []
            var outputLevel: Float = 0

            func connect(voice: ConversationVoice) async throws { self.voice = voice }
            func acknowledgeVoiceHangup(callIDs: [String]) { acknowledgedCalls += callIDs }
            func setMuted(_ muted: Bool) { self.muted = muted }
            func requestClose() -> Bool {
                closeRequests += 1
                return true
            }
            func disconnect() {
                onEvent = nil
                onDisconnect = nil
            }
            func audioLevels() async -> (input: Float, output: Float, isOutputAudible: Bool) { (0, outputLevel, outputLevel > 0) }
            func emit(_ json: String) throws {
                onEvent?(try JSONDecoder().decode(VoiceSession.Event.self, from: Data(json.utf8)))
            }
        }
    }
#endif
