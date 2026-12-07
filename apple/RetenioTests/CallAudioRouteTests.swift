import AVFoundation
import Testing

@testable import Retenio

@MainActor struct CallAudioRouteTests {
    @Test func speakerIsRestoredAfterProximityClearsOnlyWhenPreferred() {
        let receiver = CallAudioRoute(outputs: [.builtInReceiver])
        let speaker = CallAudioRoute(outputs: [.builtInSpeaker])
        #expect(speaker.override(preferredSpeaker: true, nearEar: true, applyPreference: true) == false)
        #expect(receiver.override(preferredSpeaker: true, nearEar: true, applyPreference: true) == nil)
        #expect(receiver.override(preferredSpeaker: true, nearEar: false, applyPreference: true) == true)
        #expect(receiver.override(preferredSpeaker: false, nearEar: false, applyPreference: true) == nil)
        #expect(speaker.override(preferredSpeaker: false, nearEar: false, applyPreference: true) == false)
    }

    @Test func routeChangeFromAnOverrideDoesNotReapplyThePreferenceButStillProtectsTheEar() {
        let receiver = CallAudioRoute(outputs: [.builtInReceiver])
        let speaker = CallAudioRoute(outputs: [.builtInSpeaker])
        #expect(receiver.override(preferredSpeaker: true, nearEar: false, applyPreference: false) == nil)
        #expect(speaker.override(preferredSpeaker: true, nearEar: true, applyPreference: false) == false)
    }

    @Test(arguments: [[AVAudioSession.Port.headphones], [.bluetoothHFP], [.builtInSpeaker, .headphones], []])
    func automaticallySwitchesOnlyHandsetRoutes(_ ports: [AVAudioSession.Port]) {
        let route = CallAudioRoute(outputs: ports)
        #expect(!route.isHandset)
        #expect(route.override(preferredSpeaker: true, nearEar: false, applyPreference: true) == nil)
        #expect(route.override(preferredSpeaker: true, nearEar: true, applyPreference: true) == nil)
    }
}
