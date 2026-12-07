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

            func connect(voice: ConversationVoice) async throws { self.voice = voice }
            func resolveVoiceHangup(callIDs: [String], accepted: Bool) -> Bool { true }
            func setMuted(_ muted: Bool) { self.muted = muted }
            func requestClose() -> Bool {
                closeRequests += 1
                return true
            }
            func disconnect() {
                onEvent = nil
                onDisconnect = nil
            }
            func audioLevels() async -> (input: Float, output: Float) { (0, 0) }
            func emit(_ json: String) throws {
                onEvent?(try JSONDecoder().decode(VoiceSession.Event.self, from: Data(json.utf8)))
            }
        }
    }
#endif
