import AVFoundation
import CallKit
import Observation
@preconcurrency import WebRTC

@MainActor @Observable
final class LiveCall {
    enum Phase { case idle, connecting, connected, ending }

    private(set) var phase: Phase = .idle
    private(set) var activity = CallCaptions()
    private(set) var isMuted = false
    private(set) var isSpeaker = false
    private(set) var inputLevel: Float = 0
    private(set) var level: Float = 0
    private(set) var startedAt: Date?
    private(set) var featureRequest: FeatureRequest?
    var errorMessage: String?
    var isPresentingCall: Bool { phase != .idle }
    var isSpeaking: Bool { level > 0.07 }

    @ObservationIgnored private var session: VoiceSession?
    @ObservationIgnored private var startup: Task<Void, Never>?
    @ObservationIgnored private var meter: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var featureRequestCallIDs = Set<String>()
    @ObservationIgnored private lazy var systemCall: SystemCall = {
        let call = SystemCall { try Self.configureAudio() }
        call.onEnd = { [weak self] in self?.finish() }
        call.onFailure = { [weak self] in self?.fail("System call audio became unavailable.") }
        call.onMute = { [weak self] muted in
            guard let self else { return }
            isMuted = muted
            session?.setMuted(muted || phase != .connected)
        }
        return call
    }()

    #if targetEnvironment(simulator)
        @ObservationIgnored private var simulatorAudioActive = false
    #endif

    #if targetEnvironment(simulator)
        private func activateSimulatorAudio() throws {
            // CallKit cannot start calls in Simulator.
            try Self.configureAudio()
            let rtc = RTCAudioSession.sharedInstance()
            rtc.lockForConfiguration()
            defer { rtc.unlockForConfiguration() }
            try rtc.setActive(true)
            simulatorAudioActive = true
            rtc.isAudioEnabled = true
        }
    #endif

    private static func configureAudio() throws {
        let rtc = RTCAudioSession.sharedInstance()
        rtc.useManualAudio = true
        rtc.isAudioEnabled = false
        let configuration = RTCAudioSessionConfiguration.webRTC()
        configuration.categoryOptions = [.allowBluetoothHFP]
        RTCAudioSessionConfiguration.setWebRTC(configuration)
        rtc.lockForConfiguration()
        defer { rtc.unlockForConfiguration() }
        try rtc.setConfiguration(configuration)
    }

    func start() {
        guard phase == .idle else { return }
        phase = .connecting
        errorMessage = nil
        activity = CallCaptions()
        let connection = VoiceSession()
        session = connection
        connection.onEvent = { [weak self] in self?.receive($0) }
        connection.onDisconnect = { [weak self] in
            guard let self else { return }
            if phase == .ending { endSystemCall() } else { fail("The voice connection was lost.") }
        }
        let voice = AppSettings.shared.voice
        startup = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                #if targetEnvironment(simulator)
                    try activateSimulatorAudio()
                #else
                    try await systemCall.start(id: UUID())
                #endif
                try Task.checkCancellation()
                try await connection.connect(voice: voice)
            } catch {
                guard !Task.isCancelled, session === connection, phase == .connecting else { return }
                fail(error.localizedDescription)
            }
        }
        setDeadline(.seconds(35)) { [weak self] in self?.fail("Timed out connecting to Retenio AI.") }
    }

    func end() {
        guard phase == .connecting || phase == .connected else { return }
        let wasConnected = phase == .connected
        phase = .ending
        featureRequest = nil
        startup?.cancel()
        deadline?.cancel()
        session?.setMuted(true)
        if wasConnected, session?.requestClose() == true {
            setDeadline(.seconds(3)) { [weak self] in self?.endSystemCall() }
        } else {
            endSystemCall()
        }
    }

    func respondToFeatureRequest(_ request: FeatureRequest, approve: Bool) {
        guard featureRequest?.id == request.id, let session else { return }
        featureRequest = nil
        guard approve else {
            session.completeToolCall(request.callID, result: #"{"status":"declined"}"#)
            return
        }
        Task {
            let queued = await session.submit(request)
            guard self.session === session, phase == .connected else { return }
            session.completeToolCall(request.callID, result: queued ? #"{"status":"queued"}"# : #"{"status":"delivery_unconfirmed"}"#)
        }
    }

    func toggleMute() {
        guard phase == .connected else { return }
        #if targetEnvironment(simulator)
            isMuted.toggle()
            session?.setMuted(isMuted)
        #else
            systemCall.setMuted(!isMuted)
        #endif
    }

    func refreshAudioRoute() {
        guard phase == .connected else { return }
        isSpeaker = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
    }

    func toggleSpeaker() {
        guard phase == .connected else { return }
        refreshAudioRoute()
        let rtc = RTCAudioSession.sharedInstance()
        rtc.lockForConfiguration()
        defer { rtc.unlockForConfiguration() }
        do {
            try rtc.overrideOutputAudioPort(isSpeaker ? .none : .speaker)
        } catch {
            errorMessage = "Could not change the audio output."
        }
    }

    private func receive(_ event: VoiceSession.Event) {
        switch event.type {
        case "session.started":
            guard phase == .connecting, let session else { return }
            deadline?.cancel()
            phase = .connected
            startedAt = .now
            refreshAudioRoute()
            #if !targetEnvironment(simulator)
                systemCall.connected()
            #endif
            session.setMuted(isMuted)
            meter = Task { [weak self, weak session] in
                while let session, !Task.isCancelled {
                    let levels = await session.audioLevels()
                    guard !Task.isCancelled, let self else { return }
                    inputLevel = isMuted ? 0 : levels.input
                    level = levels.output
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        case "session.closed":
            phase = .ending
            endSystemCall()
        case "error":
            fail("GPT Live reported a voice session error.")
        case "session.input_transcript.delta", "session.output_transcript.delta":
            activity.receive(event)
        case "response.event":
            guard phase == .connected, event.event?.type == "response.output_item.done",
                let item = event.event?.item, item.type == "function_call", item.name == "submit_feature_request",
                let callID = item.call_id, featureRequestCallIDs.insert(callID).inserted
            else { return }
            guard featureRequest == nil, let arguments = item.arguments,
                let proposal = try? JSONDecoder().decode(FeatureRequest.Arguments.self, from: Data(arguments.utf8)),
                !proposal.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, proposal.summary.count <= 600
            else {
                session?.completeToolCall(callID, result: #"{"status":"invalid_request"}"#)
                return
            }
            featureRequest = FeatureRequest(callID: callID, summary: proposal.summary)
        default:
            break
        }
    }

    private func setDeadline(_ duration: Duration, action: @escaping () -> Void) {
        deadline?.cancel()
        deadline = Task {
            try? await Task.sleep(for: duration)
            if !Task.isCancelled { action() }
        }
    }

    private func endSystemCall() {
        #if targetEnvironment(simulator)
            finish()
        #else
            disconnectSession()
            if systemCall.end() {
                setDeadline(.seconds(5)) { [weak self] in
                    self?.systemCall.finish(reason: .failed)
                    self?.finish()
                }
            } else {
                finish()
            }
        #endif
    }

    private func fail(_ message: String) {
        errorMessage = message
        #if !targetEnvironment(simulator)
            systemCall.finish(reason: .failed)
        #endif
        finish()
    }

    private func disconnectSession() {
        meter?.cancel()
        session?.disconnect()
        session = nil
    }

    private func finish() {
        startup?.cancel()
        deadline?.cancel()
        disconnectSession()
        #if targetEnvironment(simulator)
            if simulatorAudioActive {
                let rtc = RTCAudioSession.sharedInstance()
                rtc.isAudioEnabled = false
                rtc.lockForConfiguration()
                defer { rtc.unlockForConfiguration() }
                try? rtc.setActive(false)
                simulatorAudioActive = false
            }
        #endif
        inputLevel = 0
        level = 0
        startedAt = nil
        isMuted = false
        isSpeaker = false
        featureRequest = nil
        featureRequestCallIDs.removeAll()
        phase = .idle
    }
}

struct FeatureRequest {
    struct Arguments: Decodable { let summary: String }

    let id = UUID()
    let callID: String
    let summary: String
}

struct CallCaptions {
    private(set) var userCaption = ""
    private(set) var assistantCaption = ""
    private var userEnd: Double?
    private var assistantEnd: Double?

    mutating func receive(_ event: VoiceSession.Event) {
        guard let delta = event.delta else { return }
        let user = event.type == "session.input_transcript.delta"
        let end = user ? userEnd : assistantEnd
        let startsUtterance = (event.start_ms ?? 0) - (end ?? 0) > 1600
        if user {
            userCaption = String(((startsUtterance ? "" : userCaption) + delta).suffix(320))
            userEnd = event.end_ms ?? userEnd
        } else {
            assistantCaption = String(((startsUtterance ? "" : assistantCaption) + delta).suffix(420))
            assistantEnd = event.end_ms ?? assistantEnd
        }
    }
}
