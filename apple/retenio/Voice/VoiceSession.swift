import AVFoundation
import Foundation
@preconcurrency import WebRTC
import os

@MainActor
final class VoiceSession: NSObject {
    private nonisolated static let logger = Logger(subsystem: "com.albertsaniza.retenio", category: "VoiceSession")
    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory()
    }()
    private var peer: RTCPeerConnection?
    private var events: RTCDataChannel?
    private var microphone: RTCAudioTrack?
    private let backend = Backend()
    private let featureRequestInvite = AppSettings.shared.featureRequestInvite
    var onEvent: ((Event) -> Void)?
    var onDisconnect: (() -> Void)?

    nonisolated struct Event: Decodable {
        let type: String
        let delta: String?
        let start_ms: Double?
        let end_ms: Double?
        let event: DelegatedEvent?

        struct DelegatedEvent: Decodable {
            let type: String
            let item: ToolCall?
        }

        struct ToolCall: Decodable {
            let type: String
            let name: String?
            let call_id: String?
            let arguments: String?
        }
    }

    func connect(voice: ConversationVoice) async throws {
        let configuration = RTCConfiguration()
        configuration.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        let factory = Self.factory
        guard let peer = factory.peerConnection(with: configuration, constraints: constraints, delegate: self) else {
            throw VoiceError.connection("Could not create the voice connection.")
        }
        self.peer = peer
        let track = factory.audioTrack(with: factory.audioSource(with: constraints), trackId: "microphone")
        // The track is negotiated immediately. Sending begins when the session is ready.
        track.isEnabled = false
        microphone = track
        guard peer.add(track, streamIds: ["retenio"]) != nil,
            let events = peer.dataChannel(forLabel: "oai-events", configuration: RTCDataChannelConfiguration())
        else {
            throw VoiceError.connection("Could not prepare the audio and event channels.")
        }
        self.events = events
        events.delegate = self

        let offer = try await peer.offer(for: constraints)
        try Task.checkCancellation()
        try await peer.setLocalDescription(offer)
        let deadline = ContinuousClock.now + .seconds(10)
        while peer.iceGatheringState != .complete {
            guard ContinuousClock.now < deadline else {
                throw VoiceError.connection("Timed out preparing the WebRTC connection.")
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard let sdp = peer.localDescription?.sdp else {
            throw VoiceError.connection("The WebRTC offer is missing.")
        }
        let answer = try await backend.answer(for: sdp, voice: voice, invite: featureRequestInvite)
        try Task.checkCancellation()
        try await peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer))
    }

    func setMuted(_ muted: Bool) {
        microphone?.isEnabled = !muted
    }

    func requestClose() -> Bool {
        sendEvent(["type": "session.close"])
    }

    func submit(_ proposal: FeatureRequest) async -> Bool {
        guard !featureRequestInvite.isEmpty else { return false }
        return await backend.submit(proposal, invite: featureRequestInvite)
    }

    func completeToolCall(_ callID: String, result: String) {
        if sendEvent([
            "type": "response.item.create",
            "item": ["type": "function_call_output", "call_id": callID, "output": result],
        ]) {
            _ = sendEvent(["type": "response.create"])
        }
    }

    private func sendEvent(_ event: [String: Any]) -> Bool {
        guard let events, events.readyState == .open else { return false }
        guard let data = try? JSONSerialization.data(withJSONObject: event) else { return false }
        return events.sendData(RTCDataBuffer(data: data, isBinary: false))
    }

    func disconnect() {
        onEvent = nil
        onDisconnect = nil
        microphone?.isEnabled = false
        events?.delegate = nil
        events?.close()
        events = nil
        peer?.delegate = nil
        peer?.close()
        peer = nil
        microphone = nil
    }

    func audioLevels() async -> (input: Float, output: Float) {
        guard let peer else { return (0, 0) }
        let report = await peer.statistics()
        var input: Float = 0
        var output: Float = 0
        for stat in report.statistics.values {
            guard stat.values["kind"] as? String == "audio",
                let value = stat.values["audioLevel"] as? NSNumber
            else { continue }
            let level = min(1, sqrt(max(0, value.floatValue)))
            if stat.type == "media-source" { input = max(input, level) }
            if stat.type == "inbound-rtp" { output = max(output, level) }
        }
        return (input, output)
    }
}

extension VoiceSession: RTCPeerConnectionDelegate, RTCDataChannelDelegate {
    nonisolated func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard let event = try? JSONDecoder().decode(Event.self, from: buffer.data) else { return }
        if event.type == "error" {
            Self.logger.error("GPT Live reported a session error")
        }
        Task { @MainActor [weak self] in self?.onEvent?(event) }
    }

    nonisolated func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        Task { @MainActor [weak self] in
            guard let self, let events else { return }
            if events.readyState == .closed { onDisconnect?() }
        }
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCPeerConnectionState) {
        guard newState == .failed || newState == .closed else { return }
        if newState == .failed { Self.logger.error("WebRTC peer connection failed") }
        Task { @MainActor [weak self] in self?.onDisconnect?() }
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    nonisolated func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}

enum VoiceError: LocalizedError {
    case connection(String)

    var errorDescription: String? {
        switch self {
        case .connection(let message): message
        }
    }
}

private struct Backend {
    #if targetEnvironment(simulator)
        private let url = URL(string: "http://localhost:3000/api")!
    #else
        private let url = URL(string: "https://www.retenio.app/api")!
    #endif

    func answer(for sdp: String, voice: ConversationVoice, invite: String) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !invite.isEmpty { request.setValue("Bearer \(invite)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(["sdp": sdp, "voice": voice.rawValue])
        let (data, response) = try await URLSession.shared.data(for: request)
        struct Answer: Decodable { let sdp: String }
        struct Failure: Decodable { let error: String }
        guard let response = response as? HTTPURLResponse, response.statusCode == 201 else {
            let failure = try? JSONDecoder().decode(Failure.self, from: data)
            throw VoiceError.connection(failure?.error ?? "The backend could not start the voice session.")
        }
        return try JSONDecoder().decode(Answer.self, from: data).sdp
    }

    func submit(_ proposal: FeatureRequest, invite: String) async -> Bool {
        var request = URLRequest(url: url.appending(path: "feature-requests"), timeoutInterval: 16)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(invite)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONEncoder().encode(["id": proposal.id.uuidString, "summary": proposal.summary])
        guard let (_, response) = try? await URLSession.shared.data(for: request),
            let response = response as? HTTPURLResponse
        else { return false }
        return response.statusCode == 202
    }
}
