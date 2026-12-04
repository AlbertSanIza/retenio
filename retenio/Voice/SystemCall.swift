import AVFoundation
import CallKit

/// One provider for the app-owned conversation; iOS owns call audio activation.
@MainActor
final class SystemCall: NSObject, @preconcurrency CXProviderDelegate {
    var onEnd: (() -> Void)?
    var onMute: ((Bool) -> Void)?
    private let provider: CXProvider
    private let controller = CXCallController()
    private var id: UUID?
    private var activation: CheckedContinuation<Void, Error>?
    private var ending = false

    override init() {
        let configuration = CXProviderConfiguration()
        configuration.supportedHandleTypes = [.generic]
        configuration.maximumCallGroups = 1
        configuration.maximumCallsPerCallGroup = 1
        configuration.supportsVideo = false
        configuration.includesCallsInRecents = false
        provider = CXProvider(configuration: configuration)
        super.init()
        provider.setDelegate(self, queue: .main)
    }

    func start(id: UUID) async throws {
        precondition(self.id == nil)
        self.id = id
        ending = false
        try await withCheckedThrowingContinuation { continuation in
            activation = continuation
            let action = CXStartCallAction(call: id, handle: CXHandle(type: .generic, value: "Retenio AI"))
            controller.request(CXTransaction(action: action)) { [weak self] error in
                Task { @MainActor [weak self] in
                    guard let self, self.id == id, let error else { return }
                    self.activation?.resume(throwing: error)
                    self.activation = nil
                    self.finish(reason: .failed)
                }
            }
        }
    }

    func connected() {
        guard let id else { return }
        provider.reportOutgoingCall(with: id, connectedAt: .now)
    }

    func end() -> Bool {
        guard let id else { return false }
        guard !ending else { return true }
        ending = true
        controller.request(CXTransaction(action: CXEndCallAction(call: id))) { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self, self.id == id, error != nil else { return }
                self.finish(reason: .failed)
                self.onEnd?()
            }
        }
        return true
    }

    func setMuted(_ muted: Bool) {
        guard let id, !ending else { return }
        // Apply the change only when CallKit accepts it, including changes from its UI.
        controller.request(CXTransaction(action: CXSetMutedCallAction(call: id, muted: muted))) { _ in }
    }

    func finish(reason: CXCallEndedReason) {
        guard let id else { return }
        self.id = nil
        activation?.resume(throwing: CancellationError())
        activation = nil
        provider.reportCall(with: id, endedAt: .now, reason: reason)
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        guard action.callUUID == id, !ending else {
            action.fail()
            return
        }
        let update = CXCallUpdate()
        update.localizedCallerName = "Retenio AI"
        update.remoteHandle = CXHandle(type: .generic, value: "Retenio AI")
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
        provider.reportCall(with: action.callUUID, updated: update)
        provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: .now)
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        guard action.callUUID == id else {
            action.fail()
            return
        }
        id = nil
        activation?.resume(throwing: CancellationError())
        activation = nil
        onEnd?()
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        guard action.callUUID == id, !ending else {
            action.fail()
            return
        }
        onMute?(action.isMuted)
        action.fulfill()
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        guard id != nil, !ending else { return }
        activation?.resume()
        activation = nil
    }

    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        guard id != nil else { return }
        finish(reason: .failed)
        onEnd?()
    }

    func providerDidReset(_ provider: CXProvider) {
        finish(reason: .failed)
        onEnd?()
    }

    func provider(_ provider: CXProvider, timedOutPerforming action: CXAction) {
        guard let action = action as? CXCallAction, action.callUUID == id else { return }
        finish(reason: .failed)
        onEnd?()
    }
}
