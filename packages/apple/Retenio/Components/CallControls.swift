import SwiftUI

/// Morphs side controls behind an anchored call button without sharing its tint.
struct CallControlGroup<Content: View, Primary: View>: View {
    var showOrigin = true
    let connected: Bool
    @ViewBuilder var content: (Namespace.ID) -> Content
    @ViewBuilder var primary: (CGFloat) -> Primary
    @Environment(\.controlSize) private var controlSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassNamespace

    var body: some View {
        GeometryReader { geometry in
            let buttonWidths = controlSize == .small ? 160.0 : 230.0
            let rowWidth = min(geometry.size.width, buttonWidths + 52)
            let gap = max(8, (rowWidth - buttonWidths) / 2)
            ZStack {
                GlassEffectContainer(spacing: gap) {
                    ZStack {
                        // Neutral morph source, covered by the real call button in its own glass container.
                        if showOrigin {
                            Color.clear
                                .frame(width: controlSize == .small ? 64 : 90, height: controlSize == .small ? 64 : 90)
                                .glassEffect(.clear, in: .circle)
                                .glassEffectID("origin", in: glassNamespace)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                        content(glassNamespace)
                    }
                }
                GlassEffectContainer {
                    primary(rowWidth)
                }
            }
            .frame(width: rowWidth)
            .frame(maxWidth: .infinity)
            .animation(reduceMotion ? nil : .smooth(duration: connected ? 0.45 : 0.24), value: connected)
        }
        .frame(height: controlSize == .small ? 64 : 90)
    }
}

struct CallToggleButton: View {
    let active: Bool
    let disabled: Bool
    var permissionTitle: String? = nil
    var expandedWidth: CGFloat = 282
    var title = "Start call"
    let action: () -> Void
    @Environment(\.controlSize) private var controlSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let diameter: CGFloat = controlSize == .small ? 64 : 90
        let needsPermission = permissionTitle != nil
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Color.clear.overlay {
                if let permissionTitle {
                    Text(permissionTitle)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.3)
                        .frame(width: max(0, expandedWidth - 40), height: diameter - 16)
                        .transition(.opacity)
                } else {
                    Image(systemName: "phone.fill")
                        .font(.system(size: controlSize == .small ? 26 : 31, weight: .semibold))
                        .rotationEffect(.degrees(active ? 135 : 0))
                        .transition(.opacity)
                }
            }
            .foregroundStyle(.white)
            .clipped()
            .contentShape(.capsule)
            .accessibilityHidden(true)
        }
        .buttonStyle(
            .glass(.clear.tint((active ? RetenioTheme.hangup : RetenioTheme.call).opacity(needsPermission ? 0 : RetenioTheme.callTintStrength)))
        )
        // A capsule becomes a circle when its width reaches its height; the button keeps its identity.
        .buttonBorderShape(.capsule)
        .frame(width: needsPermission ? expandedWidth : diameter, height: diameter)
        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: needsPermission)
        .animation(reduceMotion ? nil : .smooth(duration: active ? 0.4 : 0.24), value: active)
        .disabled(disabled)
        .accessibilityLabel(permissionTitle ?? title)
        .accessibilityIdentifier("call-toggle")
    }
}

struct CallControl: View {
    enum Kind: String {
        case audio = "Audio"
        case companion = "Companion"
        case mute = "Mute"
        case settings = "Settings"
    }

    let kind: Kind
    var selected = false
    var visible = true
    let namespace: Namespace.ID
    let action: () -> Void
    @Environment(\.controlSize) private var controlSize

    private var symbol: String {
        switch kind {
        case .audio: "speaker.wave.2.fill"
        case .companion: "qrcode"
        case .mute: selected ? "mic.slash.fill" : "mic.fill"
        case .settings: "gearshape"
        }
    }

    private var accessibilityValue: String {
        switch kind {
        case .audio: selected ? "Speaker" : "Default route"
        case .mute: selected ? "Muted" : "Microphone on"
        case .companion, .settings: ""
        }
    }

    var body: some View {
        let selectedColor: Color = kind == .mute ? RetenioTheme.muted : .black
        let size: CGFloat = controlSize == .small ? 48 : 70
        ZStack {
            if visible {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    action()
                } label: {
                    Image(systemName: symbol)
                        .font(.system(size: controlSize == .small ? 22 : 26, weight: .medium))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .foregroundStyle(selected ? selectedColor : .white)
                        .contentShape(.circle)
                }
                .buttonStyle(.glass(.clear.tint(selected ? RetenioTheme.selectedControl.opacity(RetenioTheme.selectedControlOpacity) : nil)))
                .buttonBorderShape(.circle)
                .frame(width: size, height: size)
                .accessibilityLabel(kind.rawValue)
                .accessibilityValue(accessibilityValue)
                .accessibilityIdentifier("call-\(kind.rawValue.lowercased())")
                .accessibilityActivationPoint(.center)
                .glassEffectID(kind, in: namespace)
                .glassEffectTransition(.matchedGeometry)
            }
        }
        // Reserve the slot so the call button stays anchored as the glass appears and disappears.
        .frame(width: size, height: size)
        .allowsHitTesting(visible)
        .accessibilityHidden(!visible)
    }
}
