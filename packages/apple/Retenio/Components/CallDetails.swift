import SwiftUI

struct CallDetails: View {
    let call: LiveCall
    let height: CGFloat
    private let settings = AppSettings.shared
    @ScaledMetric(relativeTo: .body) private var userCaptionHeight = 68.0

    var body: some View {
        let showsRetenioCaption = settings.showsRetenioCaptions && !call.captions.assistant.text.isEmpty
        VStack(spacing: 0) {
            if showsRetenioCaption || call.isMuted {
                ScrollView {
                    VStack(spacing: 14) {
                        if call.isMuted {
                            Text("Microphone muted").font(.subheadline.weight(.medium))
                                .foregroundStyle(RetenioTheme.accent)
                        }
                        if showsRetenioCaption {
                            ExpiringCaption(caption: call.captions.assistant) { caption in
                                Text(caption).foregroundStyle(.white)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                Spacer(minLength: 0)
            }
            if settings.showsUserCaptions {
                ExpiringCaption(caption: call.captions.user) { caption in
                    ScrollView {
                        Text(caption)
                            .foregroundStyle(RetenioTheme.inputVoice.opacity(0.85))
                            .frame(maxWidth: .infinity)
                    }
                    .defaultScrollAnchor(.bottom)
                    .frame(height: min(userCaptionHeight, height * 0.45))
                    .padding(.top, 8)
                }
            }
        }
        .multilineTextAlignment(.center)
    }
}

private struct ExpiringCaption<Content: View>: View {
    let caption: CallCaptions.Caption
    @ViewBuilder var content: (String) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expiredAt: ContinuousClock.Instant?

    private var visibleTurn: Int? {
        guard let expiresAt = caption.expiresAt, expiresAt != expiredAt, expiresAt > .now else { return nil }
        return caption.turn
    }

    var body: some View {
        let turn = visibleTurn
        ZStack {
            if let turn {
                content(caption.text)
                    .id(turn)
                    .transition(TextRevealTransition())
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: turn)
        .allowsHitTesting(turn != nil)
        .accessibilityHidden(turn == nil)
        .task(id: caption.expiresAt) { [expiresAt = caption.expiresAt] in
            guard let expiresAt else { return }
            try? await ContinuousClock().sleep(until: expiresAt)
            guard !Task.isCancelled else { return }
            expiredAt = expiresAt
        }
    }
}
