import SwiftUI

struct CallBackground: View {
    var body: some View {
        CallBackgroundMesh(palette: .init(theme: AppSettings.shared.theme))
            .ignoresSafeArea()
    }
}

struct CallBackgroundMesh: View {
    struct Palette {
        var shadow: Color
        var base: Color
        var ribbon: Color
        var highlight: Color

        init(theme: AppTheme) {
            shadow = theme.backgroundBottom
            base = theme.backgroundTop
            (ribbon, highlight) = theme.backgroundFlow
        }
    }

    struct Motion {
        var duration = 14.0
        var amount = 1.0
    }

    let palette: Palette
    var motion = Motion()
    var stillPosition: Double? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var motionStart = Date(timeIntervalSinceReferenceDate: 0)

    var body: some View {
        let fixedPosition = stillPosition ?? (reduceMotion ? 0 : nil)
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: fixedPosition != nil || scenePhase != .active)) { context in
            let elapsed = context.date.timeIntervalSince(motionStart).truncatingRemainder(dividingBy: motion.duration)
            let phase = 2 * Float.pi * Float(fixedPosition ?? elapsed / motion.duration)
            let horizontal = Float(motion.amount) * sin(phase)
            let vertical = Float(motion.amount) * cos(phase)
            MeshGradient(
                width: 4, height: 4,
                // The boundary points slide along their edges so the mesh always fills the screen.
                points: [
                    .init(0, 0), .init(0.27 + 0.13 * horizontal, 0), .init(0.74 + 0.09 * vertical, 0), .init(1, 0),

                    .init(0, 0.29 + 0.10 * vertical), .init(0.28 + 0.12 * vertical, 0.29 + 0.12 * horizontal),
                    .init(0.68 + 0.13 * horizontal, 0.28 - 0.10 * vertical), .init(1, 0.27 + 0.12 * horizontal),

                    .init(0, 0.66 - 0.12 * horizontal), .init(0.32 - 0.14 * horizontal, 0.66 + 0.10 * vertical),
                    .init(0.71 + 0.10 * vertical, 0.65 - 0.11 * horizontal), .init(1, 0.68 - 0.10 * vertical),

                    .init(0, 1), .init(0.28 + 0.10 * vertical, 1), .init(0.74 + 0.10 * horizontal, 1), .init(1, 1),
                ],
                colors: [
                    palette.base, palette.ribbon, palette.shadow, palette.base,
                    palette.shadow, palette.base, palette.ribbon, palette.highlight,
                    palette.highlight, palette.ribbon, palette.shadow, palette.base,
                    palette.shadow, palette.shadow, palette.base, palette.shadow,
                ],
                background: palette.shadow,
            )
        }
        .onChange(of: motion.duration) { previousDuration, duration in
            let now = Date.now
            let elapsed = now.timeIntervalSince(motionStart).truncatingRemainder(dividingBy: previousDuration)
            // Keep the current position on the loop when changing its speed.
            motionStart = now - elapsed / previousDuration * duration
        }
    }
}

#Preview("Background") {
    CallBackground()
}
