import SwiftUI

/// Isolate high-frequency level observation from the surrounding screen layout.
struct CallWaveform: View {
    let call: LiveCall
    var body: some View {
        CallDots(
            active: call.phase == .connected, tint: RetenioTheme.accent,
            level: call.phase == .connected ? call.level : 0,
        )
        .opacity(call.phase != .connected || call.activityStatus == .speaking ? 1 : 0.5)
        .animation(.easeInOut(duration: 0.2), value: call.activityStatus)
    }
}
