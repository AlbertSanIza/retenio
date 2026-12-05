import SwiftUI

struct CallDetails: View {
    let call: LiveCall

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let title {
                    Text(title).font(.subheadline.weight(.medium))
                        .foregroundStyle(RetenioTheme.accent)
                }
                if !call.activity.userCaption.isEmpty {
                    Text(call.activity.userCaption).foregroundStyle(RetenioTheme.inputVoice.opacity(0.85))
                }
                if !call.activity.assistantCaption.isEmpty {
                    Text(call.activity.assistantCaption).foregroundStyle(.white)
                }

            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
        }
    }

    private var title: String? {
        if call.phase == .connecting { return "Connecting…" }
        if call.phase == .ending { return "See you next time" }
        return call.isMuted ? "Microphone muted" : nil
    }
}
