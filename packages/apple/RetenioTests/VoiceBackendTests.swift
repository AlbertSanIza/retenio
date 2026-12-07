import Foundation
import Testing

@testable import Retenio

@MainActor struct VoiceBackendTests {
    @Test func sendsOfferAndSelectedVoiceAndReadsAnswer() async throws {
        let backend = Backend { request in
            #expect(request.url?.path == "/api/voice")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            let body = try #require(request.httpBody)
            #expect(try JSONDecoder().decode([String: String].self, from: body) == ["sdp": "sample offer", "voice": "cedar"])
            return try reply(to: request, status: 201, body: #"{"sdp":"sample answer"}"#)
        }
        let answer = try await backend.answer(for: "sample offer", voice: .cedar)
        #expect(answer.sdp == "sample answer")
        #expect(answer.companionTicket == nil)
    }

    @Test func readsCompanionTicketForTheCurrentDevice() async throws {
        let backend = Backend { request in
            let body = try #require(request.httpBody)
            #expect(try JSONDecoder().decode([String: String].self, from: body)["deviceToken"] == "device")
            return try reply(to: request, status: 201, body: #"{"sdp":"answer","companionTicket":"ticket"}"#)
        }
        let answer = try await backend.answer(for: "offer", voice: .cedar, deviceToken: "device")
        #expect(answer.companionTicket == "ticket")
    }

    @Test func endsCompanionCallWithTheSignedTicket() async throws {
        var submitted = false
        let backend = Backend { request in
            #expect(request.url?.path == "/api/companion")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer device")
            let body = try #require(request.httpBody)
            let call = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(call["ticket"] as? String == "ticket")
            #expect(call["ended"] as? Bool == true)
            submitted = true
            return try reply(to: request, status: 204, body: "")
        }
        await backend.markCompanionCall("ticket", deviceToken: "device", ended: true)
        #expect(submitted)
    }

    @Test(arguments: [
        (#"{"error":"Session unavailable"}"#, "Session unavailable"),
        ("Invalid JSON", "The backend could not start the voice session."),
    ])
    func failedRequestReportsTheBackendErrorOrFallback(_ body: String, _ message: String) async throws {
        let backend = Backend { request in try reply(to: request, status: 502, body: body) }
        do {
            _ = try await backend.answer(for: "offer", voice: .marin)
            Issue.record("Expected a rejected voice session")
        } catch {
            #expect(error.localizedDescription == message)
        }
    }

    @Test func successfulResponseWithoutSDPIsRejected() async {
        let backend = Backend { request in try reply(to: request, status: 201, body: "{}") }
        await #expect(throws: DecodingError.self) { try await backend.answer(for: "offer", voice: .marin) }
    }

    private func reply(to request: URLRequest, status: Int, body: String) throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        return (Data(body.utf8), response)
    }
}
