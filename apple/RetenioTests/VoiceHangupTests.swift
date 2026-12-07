import Foundation
import Testing

@testable import Retenio

@MainActor struct VoiceHangupTests {
    @Test func waitsForTheFarewellAndForSilence() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        let result = try #require(request(&hangup, at: now))
        #expect(result.accepted)
        #expect(result.callIDs == ["call-goodbye"])
        let beforeFarewell = hangup.shouldEnd(isOutputAudible: false, at: now + .milliseconds(900))
        _ = hangup.receive(try event(#"{"type":"session.output_transcript.delta","delta":"Take care","end_ms":2400}"#), at: now + .seconds(2))
        let duringFarewell = hangup.shouldEnd(isOutputAudible: true, at: now + .seconds(2))
        let duringPause = hangup.shouldEnd(isOutputAudible: false, at: now + .milliseconds(3100))
        _ = hangup.receive(try event(#"{"type":"session.output_transcript.delta","delta":" and goodbye.","end_ms":3800}"#), at: now + .milliseconds(3400))
        let waitingForPlayback = hangup.shouldEnd(isOutputAudible: false, at: now + .milliseconds(3800))
        _ = hangup.shouldEnd(isOutputAudible: true, at: now + .seconds(4))
        let waitingForPlaybackToDrain = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(5))
        let afterFarewell = hangup.shouldEnd(isOutputAudible: false, at: now + .milliseconds(5500))
        #expect(!beforeFarewell)
        #expect(!duringFarewell)
        #expect(!duringPause)
        #expect(!waitingForPlayback)
        #expect(!waitingForPlaybackToDrain)
        #expect(afterFarewell)
    }

    @Test func waitsForAFarewellAfterAnEarlierAcknowledgment() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        let acknowledgment = try event(#"{"type":"session.output_transcript.delta","delta":"I'll end the call.","end_ms":1300}"#)
        _ = hangup.receive(acknowledgment, at: now)
        #expect(try request(&hangup, at: now)?.accepted == true)
        _ = hangup.receive(acknowledgment, at: now + .milliseconds(100))
        _ = hangup.shouldEnd(isOutputAudible: true, at: now + .milliseconds(300))
        let betweenUtterances = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(3))
        #expect(!betweenUtterances)

        _ = hangup.receive(try event(#"{"type":"session.output_transcript.delta","delta":"Bye for now!","end_ms":4600}"#), at: now + .seconds(4))
        _ = hangup.shouldEnd(isOutputAudible: true, at: now + .seconds(5))
        let afterFarewell = hangup.shouldEnd(isOutputAudible: false, at: now + .milliseconds(6500))
        #expect(afterFarewell)
    }

    @Test func waitsForPlaybackEvenAfterTheFallbackDeadline() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        #expect(try request(&hangup, at: now)?.accepted == true)
        _ = hangup.shouldEnd(isOutputAudible: true, at: now + .milliseconds(7900))
        let duringPlayback = hangup.shouldEnd(isOutputAudible: true, at: now + .seconds(8))
        let duringPause = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(9))
        let afterPlayback = hangup.shouldEnd(isOutputAudible: false, at: now + .milliseconds(9500))
        #expect(!duringPlayback)
        #expect(!duringPause)
        #expect(afterPlayback)
    }

    @Test func closesAfterTheGracePeriodIfNoAudioArrives() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        #expect(try request(&hangup, at: now)?.accepted == true)
        let beforeTimeout = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(7))
        let afterTimeout = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(8))
        #expect(!beforeTimeout)
        #expect(afterTimeout)
    }

    @Test func callerInterruptionCancelsTheFarewell() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Goodbye","start_ms":200,"end_ms":900}"#))
        #expect(try request(&hangup, at: now)?.accepted == true)
        _ = hangup.shouldEnd(isOutputAudible: true, at: now + .seconds(1))
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Wait, one more thing","start_ms":1600}"#))
        let shouldEnd = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(9))
        #expect(!shouldEnd)
    }

    @Test func fragmentsOfTheSameGoodbyeDoNotBlockOrCancelHangup() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Goodbye","start_ms":500,"end_ms":900}"#))
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":" and","start_ms":1020,"end_ms":1150}"#))
        let result = try #require(request(&hangup, at: now))
        #expect(result.accepted)

        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":" thanks!","start_ms":1450,"end_ms":1630}"#))
        let shouldEnd = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(8))
        #expect(shouldEnd)
    }

    @Test func rejectsADelayedToolResultAfterNewSpeech() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Bye","start_ms":300,"end_ms":750}"#))
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Wait","start_ms":1500}"#))
        let result = try #require(request(&hangup, at: now))
        #expect(!result.accepted)
        let shouldEnd = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(9))
        #expect(!shouldEnd)
    }

    @Test func failedResponsesNeverScheduleHangup() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        #expect(try request(&hangup, at: now, terminalEvent: "response.failed") == nil)
        let afterFailure = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(9))
        #expect(!afterFailure)
    }

    private func request(
        _ hangup: inout VoiceHangup, at now: ContinuousClock.Instant, terminalEvent: String = "response.completed",
    ) throws -> VoiceHangup.Resolution? {
        _ = hangup.receive(try event(#"{"type":"session.delegation.created","offset_ms":1000,"delegation":{"id":"bye","target":"responses"}}"#))
        let item = #"{"id":"tool","type":"function_call","name":"end_call","call_id":"call-goodbye","status":"completed"}"#
        let done = try event(#"{"type":"response.event","delegation_id":"bye","event":{"type":"response.output_item.done","item":\#(item)}}"#)
        _ = hangup.receive(done, at: now)
        _ = hangup.receive(done, at: now)
        return hangup.receive(try event(#"{"type":"response.event","delegation_id":"bye","event":{"type":"\#(terminalEvent)"}}"#), at: now)
    }

    private func event(_ json: String) throws -> VoiceSession.Event {
        try JSONDecoder().decode(VoiceSession.Event.self, from: Data(json.utf8))
    }
}
