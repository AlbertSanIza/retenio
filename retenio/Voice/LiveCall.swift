import AVFoundation
import CallKit
import Combine
import Foundation
import Observation
import UIKit
import os

@MainActor @Observable
final class LiveCall {
    enum Phase { case idle, connecting, connected, ending }
    private(set) var phase: Phase = .idle {
        didSet { updateProximityMonitoring() }
    }
    private(set) var isMuted = false
    private(set) var isSpeaker = false
    private(set) var startedAt: Date?
    private(set) var level: Float = 0
    private(set) var inputLevel: Float = 0
    var errorMessage: String?
    var isPresentingCall: Bool { phase != .idle }
    private(set) var activity = CallActivity()
    private(set) var activityStatus = CallActivity.Status.listening
    private var backendRecoveryAttempted = false
    private var backendUnavailable = false
    private var permissions = AISettings()
    private var cardTools = CardTools()
    private var hangup: VoiceHangup?
    private var reviewTask: Task<Void, Never>?
    private var ratingPrompt: (boundary: RatingBoundary, item: [String: Any], reviewToken: String?)?
    private var ratingPromptTask: Task<Void, Never>?
    private var hangupTask: Task<Void, Never>?
    private var handledCalls: Set<String> = []
    private var toolContinuations = ToolContinuations()
    @ObservationIgnored private var inputEndMS: Double = 0
    @ObservationIgnored private var latestSpeechStartMS: Double?
    @ObservationIgnored private var delegationOffsets: [String: Double] = [:]
    private var previewMode = false
    private let audio = VoiceAudio()
    private let systemCall: SystemCall?
    private let logger = Logger(subsystem: "com.albertsaniza.retenio", category: "LiveCall")
    private var socket: URLSessionWebSocketTask?
    private var session: URLSession?
    private var connectionTask: Task<Void, Never>?
    private var sendTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var closeSendTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var healthTask: Task<Void, Never>?
    private var callID = UUID()
    @ObservationIgnored private var lastPong = Date()

    @ObservationIgnored private var audioNotifications: AnyCancellable?

    init(previewOnly: Bool = false) {
        systemCall = previewOnly ? nil : SystemCall(prepareAudio: { [audio] in try await audio.prepareSession() })
        systemCall?.onEnd = { [weak self] in self?.finishCall() }
        systemCall?.onFailure = { [weak self] in
            self?.fail("The system interrupted the call. Please try again.")
        }
        systemCall?.onMute = { [weak self] muted in
            guard let self, self.phase == .connecting || self.phase == .connected else { return }
            self.isMuted = muted
            if muted { self.inputLevel = 0 }
            self.audio.setMuted(muted)
        }
        let center = NotificationCenter.default
        audioNotifications = center.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
            .merge(
                with: center.publisher(for: AVAudioSession.routeChangeNotification),
                center.publisher(for: AVAudioSession.didBecomeInactiveNotification),
            )
            .receive(on: RunLoop.main)
            .sink { [weak self] notification in
                guard let self else { return }
                switch notification.name {
                case AVAudioSession.didBecomeInactiveNotification:
                    // Playback-only previews have no CallKit activation callbacks.
                    if self.previewMode,
                        let context = notification.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext,
                        context.source == .system
                    {
                        self.end()
                    }
                case AVAudioSession.routeChangeNotification:
                    if self.previewMode,
                        let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                        AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
                    {
                        self.end()
                    }
                    self.updateProximityMonitoring()
                    self.isSpeaker = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
                default:
                    if self.isPresentingCall { self.fail("The audio system restarted. Please start a new call.") }
                }
            }
    }

    func start(preview: Bool = false) {
        guard phase == .idle, preview == (systemCall == nil) else { return }
        guard preview || AVAudioApplication.shared.recordPermission == .granted else {
            errorMessage = "Enable microphone access for Retenio in Settings."
            return
        }
        guard let key = VoiceConfiguration.apiKey, !key.isEmpty else {
            errorMessage = "Voice is unavailable in this build. Please install a configured build."
            return
        }
        errorMessage = nil
        activity = CallActivity()
        refreshActivityStatus()
        backendRecoveryAttempted = false
        backendUnavailable = false
        permissions = AppSettings.shared.ai
        cardTools = CardTools(permissions: permissions)
        phase = .connecting
        isMuted = preview
        previewMode = preview
        audio.setMuted(preview)
        isSpeaker = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
        callID = UUID()
        let id = callID
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled, self?.callID == id, self?.phase == .connecting else { return }
            self?.fail("The call couldn't connect. Check your connection and try again.")
        }
        let startEvent =
            preview
            ? LiveSessionConfiguration.previewEvent
            : LiveSessionConfiguration.event(
                voice: AppSettings.shared.voice, permissions: permissions,
                connections: AppSettings.shared.mcpConnections, )
        connectionTask = Task { [weak self] in
            guard let self, self.callID == id, !Task.isCancelled else { return }
            do {
                try await audio.reserveSession()
                guard callID == id, phase == .connecting, !Task.isCancelled else { return }
                try await systemCall?.start(id: id)
            } catch {
                guard callID == id, phase == .connecting, !Task.isCancelled else { return }
                let failure = error as NSError
                logger.error("System call start failed: domain=\(failure.domain, privacy: .public), code=\(failure.code)")
                fail((error as? VoiceAudio.AudioError)?.localizedDescription ?? "Couldn't start the system call. Please try again.")
                return
            }
            guard callID == id, phase == .connecting, !Task.isCancelled else { return }
            var request = URLRequest(url: URL(string: "wss://api.openai.com/v1/live/sessions")!)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let session = URLSession(configuration: .ephemeral)
            self.session = session
            let socket = session.webSocketTask(with: request)
            socket.maximumMessageSize = 8 * 1024 * 1024
            self.socket = socket
            socket.resume()
            do {
                try await send(startEvent, id: id)
                while !Task.isCancelled {
                    let message = try await socket.receive()
                    guard callID == id else { return }
                    let data: Data
                    switch message {
                    case .data(let value): data = value
                    case .string(let value): data = Data(value.utf8)
                    @unknown default: continue
                    }
                    guard let event = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                    try await receive(event, id: id)
                }
            } catch {
                guard callID == id, !Task.isCancelled else { return }
                if phase == .ending {
                    cleanup()
                } else if let audioError = error as? VoiceAudio.AudioError {
                    fail(audioError.localizedDescription)
                } else {
                    fail("The voice connection closed. Please try again.")
                }
            }
        }
    }

    private func receive(_ event: [String: Any], id: UUID) async throws {
        if (phase == .connecting || phase == .connected), event["type"] as? String != "session.output_audio.delta" {
            var updated = activity
            updated.receive(event)
            if updated != activity { activity = updated }
            refreshActivityStatus()
        }
        switch event["type"] as? String {
        case "session.started":
            guard phase == .connecting else { return }
            let (stream, continuation) = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingOldest(50))
            try await audio.start(
                captureInput: !previewMode,
                onPCM: { [weak self] data in
                    if case .dropped = continuation.yield(data) {
                        continuation.finish()
                        Task { @MainActor [weak self] in
                            guard let self, self.callID == id, self.phase == .connecting || self.phase == .connected else { return }
                            self.fail("The connection is too slow for live audio. Try a stronger connection.")
                        }
                    }
                },
                onLevel: { [weak self] value in
                    Task { @MainActor [weak self] in
                        guard let self, self.callID == id, self.phase == .connecting || self.phase == .connected else { return }
                        self.level = value
                        let audible = value > 0.04
                        if self.activity.isAudible != audible {
                            self.activity.isAudible = audible
                            if audible { self.activity.awaitingReplySince = nil } else { self.activity.lastAudible = .now }
                            self.refreshActivityStatus()
                        }
                    }
                },
                onInputLevel: { [weak self] value in
                    Task { @MainActor [weak self] in
                        guard let self, self.callID == id, self.phase == .connecting || self.phase == .connected else { return }
                        self.inputLevel = self.isMuted ? 0 : value
                    }
                },
                onFailure: { [weak self] message in
                    Task { @MainActor [weak self] in
                        guard let self, self.callID == id, self.phase == .connecting || self.phase == .connected else { return }
                        self.fail(message)
                    }
                }, )
            guard callID == id, phase == .connecting else {
                continuation.finish()
                return
            }
            audio.setMuted(isMuted)
            phase = .connected
            isSpeaker = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
            systemCall?.connected()
            startedAt = .now
            timeoutTask?.cancel()
            sendTask = Task { [weak self] in
                for await pcm in stream {
                    guard let self, self.callID == id, self.phase == .connected, !Task.isCancelled else { break }
                    do {
                        try await self.send(
                            [
                                "type": "session.input_audio.append",
                                "audio": (self.isMuted ? Data(count: pcm.count) : pcm).base64EncodedString(),
                            ], id: id, )
                    } catch {
                        if self.callID == id, self.phase == .connected, !Task.isCancelled {
                            self.fail("Couldn't send audio. Please try again.")
                        }
                        break
                    }
                }
                continuation.finish()
            }
            lastPong = .now
            healthTask = Task { [weak self] in
                var lastPing = Date.distantPast
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self, self.callID == id else { return }
                    self.refreshActivityStatus()
                    if Date.now.timeIntervalSince(self.lastPong) > 25 {
                        self.fail("The call stopped responding. Start a new call to reconnect.")
                        return
                    }
                    if Date.now.timeIntervalSince(lastPing) >= 10 {
                        lastPing = .now
                        self.socket?.sendPing { [weak self] error in
                            Task { @MainActor [weak self] in
                                guard let self, self.callID == id, self.phase == .connected else { return }
                                if error != nil {
                                    self.fail("The voice connection closed. Please try again.")
                                } else {
                                    self.lastPong = .now
                                }
                            }
                        }
                    }
                }
            }
        case "session.output_audio.delta":
            guard phase == .connected, let delta = event["delta"] as? String, let pcm = Data(base64Encoded: delta)
            else { return }
            try await audio.play(pcm)
        case "session.delegation.created":
            guard phase == .connected,
                let delegation = event["delegation"] as? [String: Any],
                let delegationID = delegation["id"] as? String,
                let offset = (event["offset_ms"] as? NSNumber)?.doubleValue
            else { return }
            delegationOffsets[delegationID] = offset
        case "session.instructions.appended":
            guard phase == .connected, let prompt = ratingPrompt,
                let cutoff = prompt.boundary.cutoff(from: event)
            else { return }
            ratingPromptTask?.cancel()
            ratingPromptTask = nil
            ratingPrompt = nil
            guard prompt.reviewToken != nil, cardTools.reviewToken == prompt.reviewToken else {
                try await sendToolOutput(
                    "Tool failed: the current card changed before the rating prompt. Ask for a rating on the current card.",
                    for: prompt.item, id: id, )
                return
            }
            cardTools.ratingBoundaryMS = cutoff
            try await respond(to: prompt.item, id: id)
        case "session.input_transcript.delta":
            guard phase == .connected else { return }
            if let start = (event["start_ms"] as? NSNumber)?.doubleValue,
                let delta = event["delta"] as? String,
                delta.unicodeScalars.contains(where: CharacterSet.letters.contains)
            {
                latestSpeechStartMS = max(latestSpeechStartMS ?? start, start)
            }
            if let end = (event["end_ms"] as? NSNumber)?.doubleValue { inputEndMS = max(inputEndMS, end) }
            cardTools.receiveTranscript(event)
            if let hangup, hangup.isNewSpeech(event) {
                cancelHangup()
                try await send(
                    [
                        "type": "session.instructions.append", "delegation_id": NSNull(),
                        "content":
                            "The learner resumed speaking. The pending hang-up was canceled. Listen to their new request.",
                    ], id: id, )
            }
        case "response.event":
            // An action already executing may finish atomically; never dispatch a new one after hang-up.
            guard phase == .connected else { return }
            guard let nested = event["event"] as? [String: Any] else { return }
            if nested["type"] as? String == "response.output_item.done",
                let item = nested["item"] as? [String: Any], item["type"] as? String == "mcp_approval_request",
                let approvalID = item["id"] as? String, handledCalls.insert(approvalID).inserted
            {
                toolContinuations.begin(approvalID)
                try await send(
                    [
                        "type": "response.item.create",
                        "item": ["type": "mcp_approval_response", "approval_request_id": approvalID, "approve": false],
                    ], id: id, )
                guard callID == id, phase == .connected else { return }
                if toolContinuations.finish(approvalID) { try await send(["type": "response.create"], id: id) }
                guard callID == id, phase == .connected else { return }
                activity.notice = "This MCP action needs approval and was not run."
                return
            }
            guard nested["type"] as? String == "response.output_item.done",
                let item = nested["item"] as? [String: Any], item["type"] as? String == "function_call",
                let functionID = item["call_id"] as? String, handledCalls.insert(functionID).inserted
            else { return }
            let delegatedAt = (event["delegation_id"] as? String).flatMap { delegationOffsets[$0] }
            toolContinuations.begin(functionID)
            if let name = item["name"] as? String, !permissions.allows(name) || backendUnavailable {
                try await respond(to: item, id: id, delegatedAt: delegatedAt)
                return
            }
            if item["name"] as? String == "get_next_card", reviewTask != nil || ratingPrompt != nil {
                try await sendToolOutput(
                    "A rating is still pending. Wait for its result before fetching the next card.", for: item, id: id, )
                return
            }
            if item["name"] as? String == "request_rating" {
                guard ratingPrompt == nil, reviewTask == nil else {
                    try await sendToolOutput(
                        "Tool failed: a rating request is already pending. Wait for its result.", for: item, id: id, )
                    return
                }
                let boundary = RatingBoundary()
                ratingPrompt = (boundary, item, cardTools.reviewToken)
                ratingPromptTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(10))
                    guard !Task.isCancelled, let self, self.callID == id, self.phase == .connected,
                        self.ratingPrompt?.boundary.eventID == boundary.eventID
                    else { return }
                    self.ratingPrompt = nil
                    self.ratingPromptTask = nil
                    do {
                        try await self.sendToolOutput(
                            "Tool failed: the rating prompt could not synchronize. Ask again; no review was saved.",
                            for: item, id: id, )
                    } catch { if self.callID == id { self.fail("Couldn't prepare this review. Please try again.") } }
                }
                try await send(boundary.event, id: id)
            } else if item["name"] as? String == "rate_card" {
                // Keep receiving transcript deltas while the learner finishes their choice.
                guard reviewTask == nil, ratingPrompt == nil else {
                    // Every received call gets an output; resume only when all outputs are delivered.
                    try await sendToolOutput(
                        "Tool failed: a rating request is already pending. Wait for its result.", for: item, id: id, )
                    return
                }
                reviewTask = Task { [weak self] in
                    guard let self else { return }
                    defer { if self.callID == id { self.reviewTask = nil } }
                    guard !Task.isCancelled, self.callID == id, self.phase == .connected else { return }
                    do { try await self.respond(to: item, id: id, delegatedAt: delegatedAt) } catch {
                        if self.callID == id { self.fail("Couldn't save this review. Please try again.") }
                    }
                }
            } else {
                try await respond(to: item, id: id, delegatedAt: delegatedAt)
            }
        case "session.closed": cleanup()
        case "error", "session.error":
            if !previewMode, LiveSessionConfiguration.isBackendValidationError(event) {
                try await recoverBackend(id: id)
            } else {
                fail("Couldn't continue this call. Please try again.")
            }
        default: break
        }
    }

    private func recoverBackend(id: UUID) async throws {
        guard callID == id, phase == .connected || phase == .connecting, !backendUnavailable else { return }
        if !backendRecoveryAttempted {
            backendRecoveryAttempted = true
            activity.notice = "AI settings unavailable. Trying GPT-6.2 Sol with permitted built-in tools and MCP connections off for this call."
            try await send(LiveSessionConfiguration.recoveryEvent(permissions: permissions), id: id)
            guard callID == id, phase == .connected || phase == .connecting else { return }
            try await send(
                [
                    "type": "session.instructions.append", "delegation_id": NSNull(),
                    "content":
                        "The backend was reset to GPT-6.2 Sol. MCP connections are off for this call. Only the remaining permitted built-in tools are available. Do not offer actions on connected services.",
                ], id: id, )
        } else {
            backendUnavailable = true
            activity.notice = "The AI backend is unavailable. Check AI & permissions."
            try await send(["type": "session.update", "session": ["delegation": ["responses": ["tools": []]]]], id: id)
            guard callID == id, phase == .connected || phase == .connecting else { return }
            try await send(
                [
                    "type": "session.instructions.append", "delegation_id": NSNull(),
                    "content":
                        "The backend is unavailable for this call. Explain this briefly. Continue a voice-only conversation without delegating or claiming that tools ran.",
                ], id: id, )
        }
    }

    private func respond(to item: [String: Any], id: UUID, delegatedAt: Double? = nil) async throws {
        guard callID == id, phase == .connected else { return }
        let result = try await performAction(item, id: id, delegatedAt: delegatedAt)
        try await sendToolOutput(result, for: item, id: id)
    }

    private func sendToolOutput(_ result: Any, for item: [String: Any], id: UUID) async throws {
        guard callID == id, phase == .connected, let functionID = item["call_id"] as? String else { return }
        try await send(
            [
                "type": "response.item.create",
                "item": ["type": "function_call_output", "call_id": functionID, "output": result],
            ], id: id, )
        guard callID == id, phase == .connected else { return }
        if toolContinuations.finish(functionID) { try await send(["type": "response.create"], id: id) }
    }

    private func performAction(_ item: [String: Any], id: UUID, delegatedAt: Double?) async throws -> Any {
        guard !backendUnavailable, let name = item["name"] as? String, permissions.allows(name) else {
            return backendUnavailable
                ? "The AI backend is unavailable. Do not claim this action succeeded."
                : "This action is disabled in Settings. Do not claim it succeeded."
        }
        switch name {
        case "end_call":
            // Do not arm an old request after the learner has already resumed speaking.
            if let delegatedAt, let latestSpeechStartMS, latestSpeechStartMS >= delegatedAt {
                return "The learner spoke again after this request. Keep the call open and listen."
            }
            // A farewell must not wait behind a rating prompt or its settlement timeout.
            reviewTask?.cancel()
            if let prompt = ratingPrompt {
                ratingPromptTask?.cancel()
                ratingPromptTask = nil
                ratingPrompt = nil
                try await sendToolOutput(
                    "The call is ending; this rating prompt was canceled.", for: prompt.item, id: id, )
                guard callID == id, phase == .connected else { return "The call ended." }
                if let delegatedAt, let latestSpeechStartMS, latestSpeechStartMS >= delegatedAt {
                    return "The learner spoke again. Keep the call open and listen."
                }
            }
            guard hangup == nil else { return "The call is already ending." }
            let request = VoiceHangup(requestedAt: .now, inputEndMS: inputEndMS)
            hangup = request
            hangupTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard !Task.isCancelled, let self, self.callID == id else { return }
                    let finished = await self.audio.farewellFinished(after: request.requestedAt)
                    guard !Task.isCancelled, self.callID == id else { return }
                    if request.shouldEnd(at: .now, farewellFinished: finished) {
                        self.end()
                        return
                    }
                }
            }
            return "Ending the call after your short farewell. Say goodbye without another question."
        case "cancel_end_call":
            cancelHangup()
            return "The call remains open. Continue the conversation."
        default:
            guard let name = item["name"] as? String, let arguments = item["arguments"] as? String else {
                return "Invalid action."
            }
            return await cardTools.run(name: name, arguments: arguments)
        }
    }

    private func cancelHangup() {
        hangupTask?.cancel()
        hangupTask = nil
        hangup = nil
    }

    private func send(_ event: [String: Any], id: UUID) async throws {
        guard callID == id, let socket else { return }
        let data = try JSONSerialization.data(withJSONObject: event, options: .withoutEscapingSlashes)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }

    private func updateProximityMonitoring() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        // Use the hardware route, not the speaker toggle: .none can route to headphones.
        UIDevice.current.isProximityMonitoringEnabled =
            phase == .connected
            && AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInReceiver }
    }

    func toggleMute() {
        guard phase == .connected else { return }
        systemCall?.setMuted(!isMuted)
    }

    func toggleSpeaker() {
        guard phase == .connected else { return }
        let enabled = !isSpeaker
        let id = callID
        isSpeaker = enabled
        Task {
            do { try await audio.setSpeaker(enabled) } catch {
                if callID == id {
                    isSpeaker = !enabled
                    errorMessage = "Couldn't change audio route."
                }
            }
        }
    }

    func endPreviewAfterPlayback() async {
        guard previewMode, phase == .connected, let startedAt else { return }
        let id = callID
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while !Task.isCancelled, callID == id, phase == .connected {
            let finished = await audio.farewellFinished(after: startedAt)
            guard !Task.isCancelled, callID == id, phase == .connected else { return }
            if finished || ContinuousClock.now >= deadline {
                end()
                return
            }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        }
    }

    func end() {
        guard phase != .idle, phase != .ending else { return }
        // Cancellation can happen before the system call has started.
        if previewMode {
            finishCall()
        } else if systemCall?.end() != true {
            cleanup()
        }
    }

    private func finishCall() {
        guard phase != .idle, phase != .ending else { return }
        guard phase == .connected else {
            cleanup()
            return
        }
        phase = .ending
        cancelHangup()
        audio.stop()
        sendTask?.cancel()
        healthTask?.cancel()
        let id = callID
        closeSendTask = Task { try? await send(["type": "session.close"], id: id) }
        closeTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, callID == id else { return }
            cleanup()
        }
    }

    private func refreshActivityStatus() {
        let status = activity.status(at: .now)
        if activityStatus != status { activityStatus = status }
    }

    private func fail(_ message: String) {
        errorMessage = message
        cleanup()
    }
    private func cleanup() {
        systemCall?.finish(reason: errorMessage == nil ? .remoteEnded : .failed)
        callID = UUID()
        cancelHangup()
        reviewTask?.cancel()
        reviewTask = nil
        ratingPromptTask?.cancel()
        ratingPromptTask = nil
        ratingPrompt = nil
        handledCalls = []
        toolContinuations = ToolContinuations()
        inputEndMS = 0
        latestSpeechStartMS = nil
        delegationOffsets = [:]
        connectionTask?.cancel()
        connectionTask = nil
        sendTask?.cancel()
        sendTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        closeSendTask?.cancel()
        closeSendTask = nil
        closeTask?.cancel()
        closeTask = nil
        healthTask?.cancel()
        healthTask = nil
        audio.stop()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        session?.invalidateAndCancel()
        session = nil
        phase = .idle
        startedAt = nil
        level = 0
        inputLevel = 0
        activity = CallActivity()
        refreshActivityStatus()
    }
}
