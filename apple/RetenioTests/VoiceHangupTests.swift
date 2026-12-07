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
        let beforeFarewell = hangup.shouldEnd(outputLevel: 0, at: now + .milliseconds(900))
        let duringFarewell = hangup.shouldEnd(outputLevel: 0.5, at: now + .seconds(2))
        let duringPause = hangup.shouldEnd(outputLevel: 0, at: now + .milliseconds(2600))
        let afterFarewell = hangup.shouldEnd(outputLevel: 0, at: now + .milliseconds(2900))
        #expect(!beforeFarewell)
        #expect(!duringFarewell)
        #expect(!duringPause)
        #expect(afterFarewell)
    }

    @Test func closesAfterTheGracePeriodIfNoAudioArrives() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        #expect(try request(&hangup, at: now)?.accepted == true)
        let beforeTimeout = hangup.shouldEnd(outputLevel: 0, at: now + .seconds(7))
        let afterTimeout = hangup.shouldEnd(outputLevel: 0, at: now + .seconds(8))
        #expect(!beforeTimeout)
        #expect(afterTimeout)
    }

    @Test func callerInterruptionCancelsTheFarewell() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Goodbye","start_ms":200,"end_ms":900}"#))
        #expect(try request(&hangup, at: now)?.accepted == true)
        _ = hangup.shouldEnd(outputLevel: 0.5, at: now + .seconds(1))
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Wait, one more thing","start_ms":1600}"#))
        let shouldEnd = hangup.shouldEnd(outputLevel: 0, at: now + .seconds(9))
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
        let shouldEnd = hangup.shouldEnd(outputLevel: 0, at: now + .seconds(8))
        #expect(shouldEnd)
    }

    @Test func rejectsADelayedToolResultAfterNewSpeech() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Bye","start_ms":300,"end_ms":750}"#))
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Wait","start_ms":1500}"#))
        let result = try #require(request(&hangup, at: now))
        #expect(!result.accepted)
        let shouldEnd = hangup.shouldEnd(outputLevel: 0, at: now + .seconds(9))
        #expect(!shouldEnd)
    }

    @Test func failedResponsesNeverScheduleHangup() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        #expect(try request(&hangup, at: now, terminalEvent: "response.failed") == nil)
        let afterFailure = hangup.shouldEnd(outputLevel: 0, at: now + .seconds(9))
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
