import AVFoundation
import Combine
import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    let call: LiveCall
    @Environment(\.openURL) private var openURL
    @State private var microphonePermission: AVAudioApplication.recordPermission
    @State private var requestingMicrophone = false
    @State private var showsSettings = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .footnote) private var workStatusHeight = 24.0

    init(
        call: LiveCall,
        microphonePermission: AVAudioApplication.recordPermission = AVAudioApplication.shared.recordPermission,
    ) {
        self.call = call
        _microphonePermission = State(initialValue: microphonePermission)
    }

    var body: some View {
        let isConnected = call.phase == .connected
        let workStatus = isConnected ? call.workStatus : nil
        CallCanvas { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let headerHeight = min(128, height * 0.4)
            let statusHeight = isConnected || call.phase == .ending ? min(workStatusHeight, height * 0.25) : 0
            let visualHeight = min(140, max(0, height - headerHeight - statusHeight))
            let voiceY = min(height - visualHeight / 2 - statusHeight, max(headerHeight + visualHeight / 2, height * 0.43))
            let titleScale = min(1, min(width / 340, headerHeight / 128))
            let visualBottom = voiceY + visualHeight / 2
            let detailsTop = visualBottom + max(16, statusHeight + 8)
            let detailsHeight = max(0, height - detailsTop)
            ZStack {
                RetenioWordmark()
                    .scaleEffect(titleScale * (call.isPresentingCall ? 2.0 / 3 : 1))
                    .position(x: width / 2, y: call.isPresentingCall ? headerHeight * 0.45 : voiceY)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.55), value: call.isPresentingCall)
                (call.startedAt.map { Text($0, style: .timer) } ?? Text("00:00"))
                    .monospacedDigit()
                    .foregroundStyle(RetenioTheme.accent)
                    .position(x: width / 2, y: headerHeight * 0.85)
                    .opacity(isConnected ? 1 : 0)
                    .animation(.easeInOut(duration: 0.2), value: isConnected)
                    .accessibilityHidden(!isConnected)
                CallVisual(active: call.phase == .connecting || isConnected, connected: isConnected) {
                    CallWaveform(call: call)
                }
                .accessibilityValue(isConnected ? (call.isSpeaking ? "Retenio is speaking" : "Retenio is quiet") : "")
                .frame(width: 240, height: 140)
                .scaleEffect(min(width / 280, visualHeight / 140))
                .position(x: width / 2, y: voiceY)
                ZStack {
                    if let workStatus {
                        Text(workStatus.label)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .id(workStatus)
                            .transition(WorkStatusTransition())
                    }
                }
                .frame(width: max(0, width - 32), height: statusHeight)
                .position(x: width / 2, y: visualBottom + statusHeight / 2)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: workStatus)
                if (isConnected || call.phase == .ending) && detailsHeight >= 60 {
                    CallDetails(call: call, height: detailsHeight)
                        .frame(width: max(0, width - 48), height: detailsHeight)
                        .position(x: width / 2, y: detailsTop + detailsHeight / 2)
                }
            }
        } controls: {
            VStack(spacing: 12) {
                CallInputMeter(call: call)
                    .opacity(isConnected ? 1 : 0)
                    .accessibilityHidden(!isConnected)
                CallControlGroup(showOrigin: permissionTitle == nil, connected: isConnected) { namespace in
                    HStack {
                        CallControl(
                            symbol: "speaker.wave.2.fill", title: "Audio",
                            selected: call.isSpeaker, visible: isConnected, namespace: namespace,
                        ) { call.toggleSpeaker() }
                        Spacer(minLength: 8)
                        ZStack {
                            CallControl(
                                symbol: "gearshape", title: "Settings",
                                visible: call.phase == .idle && permissionTitle == nil, namespace: namespace,
                            ) { showsSettings = true }
                            CallControl(
                                symbol: "mic.slash.fill", title: "Mute", selected: call.isMuted,
                                visible: isConnected, namespace: namespace,
                            ) { call.toggleMute() }
                        }
                        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: call.phase)
                    }
                } primary: { width in
                    CallToggleButton(
                        active: call.isPresentingCall, disabled: requestingMicrophone || call.phase == .ending,
                        permissionTitle: permissionTitle, expandedWidth: width, action: performPrimaryAction,
                    )
                    .accessibilityLabel(permissionTitle ?? (call.phase == .connecting ? "Cancel call" : (call.isPresentingCall ? "End call" : "Start call")))
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: microphonePermission)
        .preferredColorScheme(.dark)
        .task(id: requestingMicrophone) {
            guard requestingMicrophone else { return }
            _ = await AVAudioApplication.requestRecordPermission()
            microphonePermission = AVAudioApplication.shared.recordPermission
            requestingMicrophone = false
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            call.refreshAudioRoute()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { microphonePermission = AVAudioApplication.shared.recordPermission }
        }
        .sheet(isPresented: $showsSettings) { SettingsView(voicePreview: call.voicePreview) }
        .alert(
            "Audio unavailable",
            isPresented: Binding(get: { call.errorMessage != nil }, set: { if !$0 { call.errorMessage = nil } }),
        ) {
            Button("OK") {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                call.errorMessage = nil
            }
        } message: {
            Text(call.errorMessage ?? "")
        }
    }
    private var permissionTitle: String? {
        guard !call.isPresentingCall, microphonePermission != .granted else { return nil }
        return microphonePermission == .denied ? "Open Microphone Settings" : "Allow Microphone"
    }

    private func performPrimaryAction() {
        if call.isPresentingCall {
            call.end()
            return
        }
        let permission = AVAudioApplication.shared.recordPermission
        guard permission == microphonePermission else {
            microphonePermission = permission
            return
        }
        switch permission {
        case .granted:
            call.start()
        case .denied:
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        default:
            requestingMicrophone = true
        }
    }
}

private struct WorkStatusTransition: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .mask(alignment: .leading) {
                Rectangle().scaleEffect(x: phase == .willAppear ? 0 : 1, y: 1, anchor: .leading)
            }
            .opacity(phase == .didDisappear ? 0 : 1)
    }
}

private extension CallWork.Status {
    var label: LocalizedStringKey {
        switch self {
        case .working: "Working on it…"
        case .webSearch: "Searching the web…"
        case .openAIDocs: "Checking OpenAI docs…"
        case .waitingForSpeech: "Ready when you are"
        }
    }
}

#Preview("Ready") { ContentView(call: LiveCall(), microphonePermission: .granted) }

#Preview("Allow Microphone") { ContentView(call: LiveCall(), microphonePermission: .undetermined) }

#Preview("Microphone Denied") { ContentView(call: LiveCall(), microphonePermission: .denied) }
