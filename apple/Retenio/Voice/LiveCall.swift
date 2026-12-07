import AVFoundation
import CallKit
import Combine
import Observation
import UIKit
@preconcurrency import WebRTC

@MainActor @Observable
final class LiveCall {
    enum Phase { case idle, connecting, connected, ending }

    private(set) var phase: Phase = .idle
    private(set) var activity = CallCaptions()
    private(set) var workStatus: CallWork.Status?
    private(set) var isMuted = false
    private(set) var isSpeaker = false
    private(set) var inputLevel: Float = 0
    private(set) var level: Float = 0
    private(set) var startedAt: Date?
    var errorMessage: String?
    var isPresentingCall: Bool { phase == .connecting || phase == .connected }
    var isSpeaking: Bool { level > 0.07 }

    let voicePreview = VoicePreview()

    @ObservationIgnored private var session: VoiceSession?
    @ObservationIgnored private var startup: Task<Void, Never>?
    @ObservationIgnored private var meter: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var work = CallWork()
    @ObservationIgnored private var prefersSpeaker = false
    @ObservationIgnored private var audioRouteObservers: Set<AnyCancellable> = []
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
        prefersSpeaker = AppSettings.shared.startsCallsOnSpeaker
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
                await voicePreview.stopAndWait()
                try Task.checkCancellation()
                #if targetEnvironment(simulator)
                    try activateSimulatorAudio()
                #else
                    try await systemCall.start(id: UUID())
                #endif
                try Task.checkCancellation()
                startAudioRouting()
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
        startup?.cancel()
        meter?.cancel()
        deadline?.cancel()
        session?.setMuted(true)
        if wasConnected, session?.requestClose() == true {
            setDeadline(.seconds(3)) { [weak self] in self?.endSystemCall() }
        } else {
            endSystemCall()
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

    func toggleSpeaker() {
        guard phase == .connected else { return }
        let previousPreference = prefersSpeaker
        prefersSpeaker = !audioOutputPorts.contains(.builtInSpeaker)
        do {
            try setSpeakerOverride(prefersSpeaker && !isNearEar)
            refreshAudioRoute(applyPreference: false)
        } catch {
            prefersSpeaker = previousPreference
            errorMessage = "Could not change the audio output."
        }
    }

    private var isNearEar: Bool {
        let device = UIDevice.current
        return device.isProximityMonitoringEnabled && device.proximityState
    }

    private var audioOutputPorts: [AVAudioSession.Port] {
        AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
    }

    private func startAudioRouting() {
        let notifications = NotificationCenter.default
        notifications.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                self?.refreshAudioRoute(applyPreference: reason != AVAudioSession.RouteChangeReason.override.rawValue)
            }
            .store(in: &audioRouteObservers)
        notifications.publisher(for: UIDevice.proximityStateDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshAudioRoute() }
            .store(in: &audioRouteObservers)
        refreshAudioRoute()
    }

    private func refreshAudioRoute(applyPreference: Bool = true) {
        guard !audioRouteObservers.isEmpty else { return }
        let outputs = audioOutputPorts
        let usesBuiltInOutput = !outputs.isEmpty && outputs.allSatisfy { $0 == .builtInReceiver || $0 == .builtInSpeaker }
        isSpeaker = outputs.contains(.builtInSpeaker)

        let device = UIDevice.current
        let shouldMonitor = device.userInterfaceIdiom == .phone && usesBuiltInOutput
        if device.isProximityMonitoringEnabled != shouldMonitor {
            device.isProximityMonitoringEnabled = shouldMonitor
        }

        // Automatic switches are only for the handset's own outputs.
        let nearEar = isNearEar
        let speaker = prefersSpeaker && !nearEar
        if usesBuiltInOutput, applyPreference || nearEar, isSpeaker != speaker {
            try? setSpeakerOverride(speaker)
            isSpeaker = audioOutputPorts.contains(.builtInSpeaker)
        }
    }

    private func setSpeakerOverride(_ enabled: Bool) throws {
        let rtc = RTCAudioSession.sharedInstance()
        rtc.lockForConfiguration()
        defer { rtc.unlockForConfiguration() }
        try rtc.overrideOutputAudioPort(enabled ? .speaker : .none)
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
                    try? await Task.sleep(for: .milliseconds(55))
                }
            }
        case "session.closed":
            phase = .ending
            endSystemCall()
        case "error":
            fail("GPT Live reported a voice session error.")
        case "session.input_transcript.delta", "session.output_transcript.delta":
            if isPresentingCall { activity.receive(event) }
        case "session.paused", "session.resumed", "session.delegation.created", "response.event":
            guard phase == .connected else { return }
            work.receive(event)
            let status = work.status
            if workStatus != status { workStatus = status }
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
        let wasRoutingAudio = !audioRouteObservers.isEmpty
        audioRouteObservers.removeAll()
        session?.disconnect()
        session = nil
        if wasRoutingAudio, UIDevice.current.isProximityMonitoringEnabled {
            UIDevice.current.isProximityMonitoringEnabled = false
        }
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
        work = CallWork()
        workStatus = nil
        startedAt = nil
        isMuted = false
        isSpeaker = false
        phase = .idle
    }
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
