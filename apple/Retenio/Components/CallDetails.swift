import SwiftUI

struct CallDetails: View {
    let call: LiveCall
    let height: CGFloat
    private let settings = AppSettings.shared
    @ScaledMetric(relativeTo: .body) private var userCaptionHeight = 68.0

    var body: some View {
        let showsRetenioCaption = settings.showsRetenioCaptions && !call.activity.assistantCaption.isEmpty
        VStack(spacing: 8) {
            if showsRetenioCaption || title != nil {
                ScrollView {
                    VStack(spacing: 14) {
                        if let title {
                            Text(title).font(.subheadline.weight(.medium))
                                .foregroundStyle(RetenioTheme.accent)
                        }
                        if showsRetenioCaption {
                            Text(call.activity.assistantCaption).foregroundStyle(.white)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                Spacer(minLength: 0)
            }
            if settings.showsUserCaptions && !call.activity.userCaption.isEmpty {
                ScrollView {
                    Text(call.activity.userCaption)
                        .foregroundStyle(RetenioTheme.inputVoice.opacity(0.85))
                        .frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(.bottom)
                .frame(height: min(userCaptionHeight, height * 0.45))
            }
        }
        .multilineTextAlignment(.center)
    }

    private var title: String? {
        if call.phase == .connecting { return "Connecting…" }
        if call.phase == .ending { return "See you next time" }
        return call.isMuted ? "Microphone muted" : nil
    }
}
