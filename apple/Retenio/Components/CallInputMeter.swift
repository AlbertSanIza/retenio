import SwiftUI

/// Keep microphone-level observation out of the captions and surrounding layout.
struct CallInputMeter: View {
    let call: LiveCall

    var body: some View {
        InputVoiceMeter(
            level: call.phase == .connected && !call.isMuted ? call.inputLevel : 0,
            muted: call.isMuted,
        )
    }
}

struct InputVoiceMeter: View {
    let level: Float
    let muted: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let intensity = muted || !level.isFinite ? 0 : Double(max(0, min(1, level)))
        let dotCount = 9
        let center = dotCount / 2
        HStack(spacing: 3) {
            ForEach(0..<dotCount, id: \.self) { index in
                let envelope = 1 - 0.75 * Double(abs(index - center)) / Double(center)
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

#Preview("Your Voice") {
    VStack(spacing: 32) {
        InputVoiceMeter(level: 0, muted: false)
        InputVoiceMeter(level: 0.7, muted: false)
        InputVoiceMeter(level: 0, muted: true)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { CallBackground() }
}
