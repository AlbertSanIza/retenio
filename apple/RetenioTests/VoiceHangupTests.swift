import Foundation
import Testing

@testable import Retenio

@MainActor struct VoiceHangupTests {
    @Test func closesAsSoonAsTheToolArrivesIfTheFarewellHasAlreadyPlayed() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        try hearCaller(&hangup, at: now)
        try hearFarewell(&hangup, at: now + .milliseconds(400))
        _ = hangup.shouldEnd(isOutputAudible: true, at: now + .milliseconds(800))
        try delegate(&hangup, at: now + .seconds(1))
        let beforeTool = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(3))
        #expect(!beforeTool)

        #expect(try complete(&hangup, at: now + .seconds(3)) == ["call-goodbye"])
        let afterTool = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(3))
        #expect(afterTool)
    }

    @Test func waitsForTheRestOfAFarewellAlreadyInProgress() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        try hearCaller(&hangup, at: now)
        try hearFarewell(&hangup, at: now + .milliseconds(400))
        _ = hangup.shouldEnd(isOutputAudible: true, at: now + .milliseconds(800))
        try delegate(&hangup, at: now + .seconds(1))
        #expect(try complete(&hangup, at: now + .milliseconds(1200)) == ["call-goodbye"])

        let duringPause = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(2))
        _ = hangup.receive(
            try event(#"{"type":"session.output_transcript.delta","delta":" Take care!","end_ms":3200}"#),
            at: now + .milliseconds(2150),
        )
        let waitingForPlayback = hangup.shouldEnd(isOutputAudible: false, at: now + .milliseconds(2600))
        let duringPlayback = hangup.shouldEnd(isOutputAudible: true, at: now + .seconds(3))
        let waitingForQuiet = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(4))
        let afterFarewell = hangup.shouldEnd(isOutputAudible: false, at: now + .milliseconds(4500))
        #expect(!duringPause)
        #expect(!waitingForPlayback)
        #expect(!duringPlayback)
        #expect(!waitingForQuiet)
        #expect(afterFarewell)
    }

    @Test func earlierAssistantReplyDoesNotCountAsTheFarewell() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        try hearCaller(&hangup, at: now)
        _ = hangup.receive(
            try event(#"{"type":"session.output_transcript.delta","delta":"Here is an example.","end_ms":900}"#),
            at: now + .milliseconds(100),
        )
        _ = hangup.shouldEnd(isOutputAudible: true, at: now + .milliseconds(300))
        try delegate(&hangup, at: now + .seconds(1))
        #expect(try complete(&hangup, at: now + .seconds(2)) == ["call-goodbye"])

        let beforeFallback = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(9))
        let afterFallback = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(10))
        #expect(!beforeFallback)
        #expect(afterFallback)
    }

    @Test func waitsForPlaybackEvenAfterTheFallbackDeadline() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        try delegate(&hangup, at: now)
        #expect(try complete(&hangup, at: now) == ["call-goodbye"])
        let duringPlayback = hangup.shouldEnd(isOutputAudible: true, at: now + .seconds(8))
        let duringPause = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(9))
        let afterPlayback = hangup.shouldEnd(isOutputAudible: false, at: now + .milliseconds(9500))
        #expect(!duringPlayback)
        #expect(!duringPause)
        #expect(afterPlayback)
    }

    @Test func callerSpeechDoesNotVetoOrCancelAnEndCallRequest() throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        try hearCaller(&hangup, at: now)
        try hearFarewell(&hangup, at: now + .milliseconds(400))
        _ = hangup.shouldEnd(isOutputAudible: true, at: now + .milliseconds(800))
        try delegate(&hangup, at: now + .seconds(1))
        let moreSpeech = try event(#"{"type":"session.input_transcript.delta","delta":"Wait","start_ms":3500,"end_ms":3800}"#)
        _ = hangup.receive(moreSpeech, at: now + .milliseconds(1200))
        #expect(try complete(&hangup, at: now + .milliseconds(1400)) == ["call-goodbye"])
        _ = hangup.receive(
            try event(#"{"type":"session.input_transcript.delta","delta":" one more thing","start_ms":3900,"end_ms":4100}"#),
            at: now + .milliseconds(1500),
        )
        let shouldEnd = hangup.shouldEnd(isOutputAudible: false, at: now + .milliseconds(2300))
        #expect(shouldEnd)
    }

    @Test(arguments: ["response.failed", "response.incomplete"])
    func unfinishedResponsesNeverScheduleHangup(terminalEvent: String) throws {
        let now = ContinuousClock.now
        var hangup = VoiceHangup()
        try delegate(&hangup, at: now)
        #expect(try complete(&hangup, at: now, terminalEvent: terminalEvent) == nil)
        let shouldEnd = hangup.shouldEnd(isOutputAudible: false, at: now + .seconds(9))
        #expect(!shouldEnd)
    }

    private func hearCaller(_ hangup: inout VoiceHangup, at now: ContinuousClock.Instant) throws {
        _ = hangup.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Goodbye!","end_ms":1000}"#), at: now)
    }

    private func hearFarewell(_ hangup: inout VoiceHangup, at now: ContinuousClock.Instant) throws {
        _ = hangup.receive(try event(#"{"type":"session.output_transcript.delta","delta":"Bye for now!","end_ms":1800}"#), at: now)
    }

    private func delegate(_ hangup: inout VoiceHangup, at now: ContinuousClock.Instant) throws {
        _ = hangup.receive(
            try event(#"{"type":"session.delegation.created","offset_ms":2000,"delegation":{"id":"bye","target":"responses"}}"#),
            at: now,
        )
    }

    private func complete(
        _ hangup: inout VoiceHangup, at now: ContinuousClock.Instant, terminalEvent: String = "response.completed",
    ) throws -> [String]? {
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
