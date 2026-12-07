import SwiftUI

/// Isolate high-frequency level observation from the surrounding screen layout.
struct CallWaveform: View {
    let call: LiveCall
    var body: some View {
        let connected = call.phase == .connected
        CallDots(
            presentation: .init(active: call.isPresentingCall, connected: connected),
            tint: RetenioTheme.accent,
            level: connected ? call.level : 0,
            isQuiet: !call.isSpeaking,
        )
    }
}
