import Foundation
import Testing

@testable import Retenio

@MainActor struct CallEventTests {
    @Test func captionsKeepSpeakersAndTurnsIndependent() throws {
        var captions = CallCaptions()
        captions.receive(try event(#"{"type":"session.input_transcript.delta","delta":"How","start_ms":0,"end_ms":400}"#))
        let firstUserTurn = captions.user.turn
        let firstDeadline = try #require(captions.user.expiresAt)
        #expect(firstDeadline > .now + .seconds(4))
        #expect(firstDeadline <= .now + .seconds(5))

        captions.receive(try event(#"{"type":"session.input_transcript.delta","delta":" are you?","start_ms":400,"end_ms":1000}"#))
        captions.receive(try event(#"{"type":"session.output_transcript.delta","delta":"Doing well.","start_ms":1100,"end_ms":1500}"#))
        #expect(captions.user.text == "How are you?")
        #expect(captions.user.turn == firstUserTurn)
        #expect(try #require(captions.user.expiresAt) >= firstDeadline)
        #expect(captions.assistant.text == "Doing well.")

        let latestDeadline = captions.user.expiresAt
        captions.receive(try event(#"{"type":"session.input_transcript.delta","delta":""}"#))
        captions.receive(try event(#"{"type":"session.input_transcript.delta"}"#))
        #expect(captions.user.expiresAt == latestDeadline)

        captions.receive(try event(#"{"type":"session.input_transcript.delta","delta":"Next question.","start_ms":2700}"#))
        #expect(captions.user.text == "Next question.")
        #expect(captions.user.turn == firstUserTurn + 1)
        #expect(captions.assistant.text == "Doing well.")
    }

    @Test func captionsKeepTheMostRecentCharactersWithoutSplittingGraphemes() throws {
        let text = String(repeating: "👩🏽‍💻", count: 500)
        var captions = CallCaptions()
        captions.receive(try event(#"{"type":"session.input_transcript.delta","delta":"\#(text)"}"#))
        captions.receive(try event(#"{"type":"session.output_transcript.delta","delta":"\#(text)"}"#))
        #expect(captions.user.text == String(text.suffix(320)))
        #expect(captions.assistant.text == String(text.suffix(420)))
    }

    @Test func workReportsToolsInPriorityOrderAndReturnsToStandby() throws {
        var work = CallWork()
        work.receive(try event(#"{"type":"session.paused"}"#))
        #expect(work.status == .waitingForSpeech)
        work.receive(try event(#"{"type":"session.delegation.created","delegation":{"id":"client","target":"client"}}"#))
        #expect(work.status == .waitingForSpeech)
        work.receive(try event(#"{"type":"session.delegation.created","delegation":{"id":"search","target":"responses","response_id":"r1"}}"#))
        work.receive(try event(#"{"type":"session.delegation.created","delegation":{"id":"docs","target":"responses","response_id":"r2"}}"#))
        #expect(work.status == .working)
        work.receive(try response("response.mcp_call.in_progress", delegation: "docs", fields: #","item_id":"mcp""#))
        #expect(work.status == .openAIDocs)
        work.receive(try response("response.web_search_call.searching", delegation: "search", fields: #","item_id":"web""#))
        #expect(work.status == .webSearch)
        work.receive(try response("response.web_search_call.completed", delegation: "search", fields: #","item_id":"web""#))
        #expect(work.status == .openAIDocs)
        work.receive(try response("response.mcp_call.failed", delegation: "docs", fields: #","item_id":"mcp""#))
        #expect(work.status == .working)
        work.receive(try event(#"{"type":"response.event","event":{"type":"response.completed","response":{"id":"r1"}}}"#))
        #expect(work.status == .working)
        work.receive(try response("response.incomplete", delegation: "docs"))
        #expect(work.status == .waitingForSpeech)
        work.receive(try event(#"{"type":"session.resumed"}"#))
        #expect(work.status == nil)
    }

    @Test(
        arguments: ["response.created", "response.queued", "response.in_progress"],
        ["response.completed", "response.failed", "response.incomplete", "error"],
    )
    func responseLifecycleCanEstablishAndClearWork(_ started: String, _ finished: String) throws {
        var work = CallWork()
        work.receive(try response(started, delegation: "started", fields: #","response":{"id":"r"}"#))
        #expect(work.status == .working)
        work.receive(
            try response("response.output_item.added", delegation: "started", fields: #","item":{"id":"w","type":"web_search_call","status":"searching"}"#))
        #expect(work.status == .webSearch)
        work.receive(try response("response.output_item.done", delegation: "started", fields: #","item":{"id":"w"}"#))
        #expect(work.status == .working)
        work.receive(try response(finished, delegation: "started"))
        #expect(work.status == nil)
    }

    @Test func docsOutputUpdatesStatusOnlyForTheConfiguredServer() throws {
        var work = CallWork()
        work.receive(try response("response.created", delegation: "docs"))
        let otherServer = #","item":{"id":"1","type":"mcp_call","status":"in_progress","server_label":"other"}"#
        work.receive(try response("response.output_item.added", delegation: "docs", fields: otherServer))
        #expect(work.status == .working)
        let docsServer = #","item":{"id":"2","type":"mcp_call","status":"in_progress","server_label":"openai_docs"}"#
        work.receive(try response("response.output_item.added", delegation: "docs", fields: docsServer))
        #expect(work.status == .openAIDocs)
        work.receive(try response("response.mcp_call.completed", delegation: "docs", fields: #","item_id":"2""#))
        #expect(work.status == .working)
    }

    @Test func unrelatedOrMissingEventsLeaveWorkUnchanged() throws {
        var work = CallWork()
        for json in [#"{"type":"unknown"}"#, #"{"type":"response.event"}"#, #"{"type":"response.event","event":{"type":"response.completed"}}"#] {
            work.receive(try event(json))
        }
        work.receive(try response("response.web_search_call.in_progress", delegation: "unknown", fields: #","item_id":"web""#))
        #expect(work.status == nil)
    }

    private func event(_ json: String) throws -> VoiceSession.Event {
        try JSONDecoder().decode(VoiceSession.Event.self, from: Data(json.utf8))
    }

    private func response(_ type: String, delegation: String, fields: String = "") throws -> VoiceSession.Event {
        try event(#"{"type":"response.event","delegation_id":"\#(delegation)","event":{"type":"\#(type)"\#(fields)}}"#)
    }
}
