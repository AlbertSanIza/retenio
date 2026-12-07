import AVFoundation
import Foundation
@preconcurrency import WebRTC
import os

@MainActor
protocol VoiceConnection: AnyObject {
    var onEvent: ((VoiceSession.Event) -> Void)? { get set }
    var onDisconnect: (() -> Void)? { get set }
    func connect(voice: ConversationVoice) async throws
    func resolveVoiceHangup(callIDs: [String], accepted: Bool)
    func setMuted(_ muted: Bool)
    func requestClose() -> Bool
    func disconnect()
    func audioLevels() async -> (input: Float, output: Float, isOutputAudible: Bool)
}

@MainActor
final class VoiceSession: NSObject, VoiceConnection {
    private nonisolated static let logger = Logger(subsystem: "com.albertsaniza.retenio", category: "VoiceSession")
    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory()
    }()
    private var peer: RTCPeerConnection?
    private var events: RTCDataChannel?
    private var microphone: RTCAudioTrack?
    private var receivedAudio: [String: (energy: Double, duration: Double)] = [:]
    var onEvent: ((Event) -> Void)?
    var onDisconnect: (() -> Void)?

    nonisolated struct Event: Decodable {
        struct Delegation: Decodable {
            let id: String
            let target: String
            let response_id: String?
        }

        struct ResponseEvent: Decodable {
            struct Item: Decodable {
                let id: String
                let type: String?
                let status: String?
                let server_label: String?
                let name: String?
                let call_id: String?
            }

            struct Response: Decodable {
                let id: String
            }

            let type: String
            let item_id: String?
            let item: Item?
            let response: Response?
        }

        struct ServerError: Decodable {
            let client_event_id: String?
        }

        let type: String
        let delta: String?
        let start_ms: Double?
        let end_ms: Double?
        let delegation: Delegation?
        let delegation_id: String?
        let event: ResponseEvent?
        let offset_ms: Double?
        let error: ServerError?
    }

    func connect(voice: ConversationVoice) async throws {
        let backend = Backend()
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
        let answer = try await backend.answer(for: sdp, voice: voice)
        try Task.checkCancellation()
        try await peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer))
    }

    func setMuted(_ muted: Bool) {
        microphone?.isEnabled = !muted
    }

    func requestClose() -> Bool {
        send(Data(#"{"type":"session.close"}"#.utf8))
    }

    func resolveVoiceHangup(callIDs: [String], accepted: Bool) {
        struct Result: Encodable {
            struct Item: Encodable {
                let type = "function_call_output"
                let call_id: String
                let output: String
            }
            let type = "response.item.create"
            let event_id = "voice-hangup-\(UUID())"
            let item: Item
        }
        let output = accepted ? "Say one brief farewell. The app will then end the call." : "Keep the call open and listen to the caller."
        for id in callIDs {
            let result = Result(item: .init(call_id: id, output: output))
            guard let data = try? JSONEncoder().encode(result), send(data) else {
                Self.logger.error("Could not send the voice hang-up result")
                return
            }
        }
        if !send(Data(#"{"type":"response.create","event_id":"voice-hangup-\#(UUID())"}"#.utf8)) {
            Self.logger.error("Could not continue after the voice hang-up result")
        }
    }

    private func send(_ data: Data) -> Bool {
        guard let events, events.readyState == .open else { return false }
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
        receivedAudio.removeAll()
    }

    func audioLevels() async -> (input: Float, output: Float, isOutputAudible: Bool) {
        guard let peer else { return (0, 0, false) }
        let report = await peer.statistics()
        guard self.peer === peer else { return (0, 0, false) }
        let audibleRMS = 0.002
        var input: Float = 0
        var output: Float = 0
        var isOutputAudible = false
        var samples: [String: (energy: Double, duration: Double)] = [:]
        for stat in report.statistics.values {
            guard stat.values["kind"] as? String == "audio" else { continue }
            let level = min(1, sqrt(max(0, (stat.values["audioLevel"] as? NSNumber)?.floatValue ?? 0)))
            if stat.type == "media-source" { input = max(input, level) }
            guard stat.type == "inbound-rtp" else { continue }
            output = max(output, level)
            if let energy = (stat.values["totalAudioEnergy"] as? NSNumber)?.doubleValue,
                let duration = (stat.values["totalSamplesDuration"] as? NSNumber)?.doubleValue
            {
                samples[stat.id] = (energy, duration)
                // The counters cover speech that played between two meter readings.
                if let previous = receivedAudio[stat.id], duration > previous.duration,
                    (energy - previous.energy) / (duration - previous.duration) > audibleRMS * audibleRMS
                {
                    isOutputAudible = true
                }
            }
        }
        receivedAudio = samples
        return (input, output, isOutputAudible || Double(output * output) > audibleRMS)
    }
}

extension VoiceSession: RTCPeerConnectionDelegate, RTCDataChannelDelegate {
    nonisolated func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard let event = try? JSONDecoder().decode(Event.self, from: buffer.data) else { return }
        if event.type == "error" {
            if event.error?.client_event_id?.hasPrefix("quiet-delegation-") == true {
                Self.logger.error("GPT Live could not suppress the delegation acknowledgment")
                return
            }
            Self.logger.error("GPT Live reported a session error")
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            if event.type == "session.delegation.created", event.delegation?.target == "responses" {
                // Cancel automatic filler while allowing the Live model to acknowledge lookups on its own.
                let quiet = #"{"type":"session.thinking.append","event_id":"quiet-delegation-\#(UUID())","delegation_id":null,"content":""}"#
                if !send(Data(quiet.utf8)) { Self.logger.error("Could not suppress the delegation acknowledgment") }
            }
            onEvent?(event)
        }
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

struct Backend {
    #if targetEnvironment(simulator)
        private let url = URL(string: "http://localhost:3000/api")!
    #else
        private let url = URL(string: "https://www.retenio.app/api")!
    #endif
    var load: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }

    func answer(for sdp: String, voice: ConversationVoice) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["sdp": sdp, "voice": voice.rawValue])
        let (data, response) = try await load(request)
        struct Answer: Decodable { let sdp: String }
        struct Failure: Decodable { let error: String }
        guard let response = response as? HTTPURLResponse, response.statusCode == 201 else {
            let failure = try? JSONDecoder().decode(Failure.self, from: data)
            throw VoiceError.connection(failure?.error ?? "The backend could not start the voice session.")
        }
        return try JSONDecoder().decode(Answer.self, from: data).sdp
    }
}
