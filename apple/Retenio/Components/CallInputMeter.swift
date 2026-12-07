import SwiftUI

/// Keep microphone-level observation out of the captions and surrounding layout.
struct CallInputMeter: View {
    let call: LiveCall
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let muted = call.isMuted
        let level = call.phase == .connected ? call.inputLevel : 0
        let intensity = muted || !level.isFinite ? 0 : Double(max(0, min(1, level)))
        HStack(spacing: 3) {
            ForEach(-4...4, id: \.self) { offset in
                let envelope = 1 - 0.75 * Double(abs(offset)) / 4
                Capsule()
                    .frame(width: 4, height: reduceMotion ? 3 : 3 + 17 * intensity * envelope)
            }
        }
        .frame(height: 22)
        .foregroundStyle(muted ? Color.white.opacity(0.4) : RetenioTheme.inputVoice.opacity(0.45 + 0.55 * intensity))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.055), value: intensity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your microphone")
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityValue(muted ? "Muted" : (intensity > 0.04 ? "Receiving audio" : "Quiet"))
    }
}
