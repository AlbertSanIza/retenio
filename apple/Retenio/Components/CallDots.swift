import SwiftUI

/// One set of shapes separates into resting dots, then eases into quiet motion and speech.
struct CallDots: View {
    let active: Bool
    let tint: Color
    var level: Float = 0
    var isQuiet = false
    var motionDisabled = false
    var glass: Glass? = .clear
    var glassTintStrength = RetenioTheme.waveformTintStrength
    var glassGradientStrength = RetenioTheme.waveformGradientStrength
    @Environment(\.callVisualState) private var visualState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var separation = 0.0
    @State private var motionStartedAt: Date?
    @State private var transitionGeneration = 0
    @State private var voiceLevel = Envelope(initialValue: 0, attack: 0.035, release: 0.11)
    @State private var brightness = Envelope(initialValue: 1, attack: 0.07, release: 0.18)

    private var presentation: CallVisualState { visualState ?? CallVisualState(active: active, connected: true) }
    private var still: Bool { reduceMotion || motionDisabled }

    var body: some View {
        let tintedGlass = glass?.tint(tint.opacity(glassTintStrength))
        let opacityTarget: Double? = presentation.active ? (presentation.connected && isQuiet ? 0.5 : 1) : nil
        let levelTarget = isQuiet || !level.isFinite ? 0 : Double(max(0, min(1, level)))
        // Keep the container outside the per-frame and morph updates.
        GlassEffectContainer(spacing: 8) {
            TimelineView(.animation(paused: !presentation.active || still || scenePhase != .active)) { timeline in
                let elapsed = motionStartedAt.map { max(0, timeline.date.timeIntervalSince($0)) } ?? 0
                let ramp = still ? 0 : min(1, elapsed / 0.2)
                let opacity = still ? brightness.target : brightness.value(at: timeline.date)
                let speechAmount = 2 * (opacity - 0.5)
                CallShape(
                    separation: separation,
                    time: still ? 0 : timeline.date.timeIntervalSinceReferenceDate,
                    motionTime: elapsed,
                    motionAmount: ramp * ramp * (3 - 2 * ramp),
                    level: voiceLevel.value(at: timeline.date),
                    breathAmount: 0.3 + 0.7 * speechAmount,
                    motionDisabled: still,
                    tint: tint,
                    glass: tintedGlass,
                    glassGradientStrength: glassGradientStrength,
                )
                .opacity(opacity)
            }
        }
        .onChange(of: presentation, initial: true) { old, new in
            guard old != new || new.active else { return }
            transition(to: new, animated: old.active && new.active && old != new)
        }
        .onChange(of: still) { _, _ in transition(to: presentation, animated: false) }
        .onChange(of: levelTarget, initial: true) { _, target in
            voiceLevel.update(to: target)
        }
        .onChange(of: opacityTarget, initial: true) { _, target in
            if let target { brightness.update(to: target) }
        }
        .onDisappear {
            transitionGeneration += 1
            motionStartedAt = nil
        }
        .accessibilityHidden(true)
    }

    private func transition(to state: CallVisualState, animated: Bool) {
        transitionGeneration += 1
        let generation = transitionGeneration
        // Keep the last shape and breathing phase while CallVisual fades out.
        guard state.active else { return }
        motionStartedAt = nil
        let target = state.connected ? 1.0 : 0.0
        guard animated, !still else {
            // A new call starts with a blob, without reversing the previous call's morph.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                separation = target
                if target == 1 { motionStartedAt = .now }
            }
            return
        }
        withAnimation(.smooth(duration: 0.45), completionCriteria: .logicallyComplete) {
            separation = target
        } completion: {
            guard transitionGeneration == generation, target == 1 else { return }
            motionStartedAt = .now
        }
    }

    private struct Envelope {
        private(set) var target: Double
        private let attack: Double
        private let release: Double
        private var previous: Double
        private var changedAt = Date.now

        init(initialValue: Double, attack: Double, release: Double) {
            target = initialValue
            previous = initialValue
            self.attack = attack
            self.release = release
        }

        mutating func update(to newValue: Double) {
            guard newValue != target else { return }
            let now = Date.now
            previous = value(at: now)
            target = newValue
            changedAt = now
        }

        func value(at date: Date) -> Double {
            let response = target > previous ? attack : release
            let elapsed = max(0, date.timeIntervalSince(changedAt))
            return target + (previous - target) * exp(-elapsed / response)
        }
    }
}

struct CallShape: View, Animatable {
    var separation: Double
    let time: TimeInterval
    var motionTime: TimeInterval = 0
    var motionAmount: Double = 0
    var level: Double = 0
    var breathAmount = 1.0
    var motionDisabled = false
    let tint: Color
    var glass: Glass? = nil
    var glassGradientStrength = 0.0

    var animatableData: Double {
        get { separation }
        set { separation = newValue }
    }

    var body: some View {
        if let glass {
            GeometryReader { geometry in
                let shapes = rectangles(in: geometry.size)
                ZStack {
                    ForEach(shapes.indices, id: \.self) { index in
                        let rect = shapes[index]
                        Color.clear
                            .frame(width: rect.width, height: rect.height)
                            .glassEffect(glass, in: .rect(cornerRadius: rect.width / 2))
                            .position(x: rect.midX, y: rect.midY)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .background {
                // Let the native glass sample the color beneath it and keep its highlights on top.
                if glassGradientStrength > 0 {
                    shadedShape(pronounced: true)
                        .opacity(min(1, glassGradientStrength))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        } else {
            shadedShape()
        }
    }

    private func rectangles(in size: CGSize) -> [CGRect] {
        let progress = min(1, max(0, separation))
        let softness = 1 - progress
        let breathHeight = 3 * breathAmount
        let bobHeight = 2 * breathAmount
        return (0..<4).map { index in
            let offset = Double(index) - 1.5
            let phase = time * 1.6 + Double(index) * 1.4
            let dotPhase = motionTime * 1.5 + Double(index) * 0.82
            let voicePhase = motionTime * 3.2 + Double(index) * 0.82
            let breath = (sin(dotPhase) + 1) * breathHeight
            // Land in the first breathing pose; ramp only the movement away from it.
            let restingBreath = motionDisabled ? 0 : (sin(Double(index) * 0.82) + 1) * breathHeight
            let restingOffset = motionDisabled ? 0 : sin(Double(index) * 0.82) * bobHeight
            let voice = level * (30 + (sin(voicePhase) + 1) * 29)
            let width = 38 + softness * (38 + sin(phase) * 4)
            let height = 38 + softness * (42 + cos(phase * 0.8) * 6) + progress * restingBreath + motionAmount * (breath - restingBreath + voice)
            let x = size.width / 2 + offset * (6 + 44 * progress)
            let y = size.height / 2 + sin(phase) * 5 * softness + progress * restingOffset + (sin(dotPhase) * bobHeight - restingOffset) * motionAmount
            return CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
        }
    }

    private func shadedShape(pronounced: Bool = false) -> some View {
        Canvas { context, size in
            let progress = min(1, max(0, separation))
            let softness = 1 - progress
            let gradient = Gradient(
                stops: pronounced
                    ? [
                        .init(color: .white, location: 0),
                        .init(color: .white, location: 0.25),
                        .init(color: tint, location: 0.45),
                        .init(color: tint.mix(with: .black, by: 0.55), location: 0.8),
                        .init(color: tint.mix(with: .black, by: 0.55), location: 1),
                    ]
                    : [
                        .init(color: .white.opacity(0.95), location: 0),
                        .init(color: tint, location: 0.55),
                        .init(color: tint.mix(with: .black, by: 0.24), location: 1),
                    ])
            let shapes = rectangles(in: size)
            // Keep the liquid silhouette separate from its lighting so the filter does not flatten the color.
            context.clipToLayer { mask in
                mask.addFilter(.alphaThreshold(min: 0.5, color: .white))
                mask.addFilter(.blur(radius: 8 * softness))
                mask.drawLayer { layer in
                    for rect in shapes {
                        layer.fill(Path(roundedRect: rect, cornerRadius: rect.width / 2), with: .color(.white))
                    }
                }
            }
            let bounds = shapes.reduce(CGRect.null) { $0.union($1) }
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(gradient, startPoint: bounds.origin, endPoint: CGPoint(x: bounds.maxX, y: bounds.maxY)),
            )
            // As the blob separates, each dot gradually gets its own highlight and shaded underside.
            context.opacity = progress
            for rect in shapes {
                let path = Path(roundedRect: rect, cornerRadius: rect.width / 2)
                context.fill(
                    path,
                    with: .linearGradient(gradient, startPoint: rect.origin, endPoint: CGPoint(x: rect.maxX, y: rect.maxY)),
                )
                context.stroke(path, with: .color(.white.opacity(0.16)), lineWidth: 0.5)
            }
        }
    }
}

#Preview("Quiet Call") {
    CallDots(active: true, tint: RetenioTheme.accent, isQuiet: true)
        .frame(width: 240, height: 140)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { CallBackground() }
}

#Preview("Blob Shape") {
    @Previewable @State var separation = 0.0
    VStack(spacing: 32) {
        CallShape(separation: separation, time: 0, tint: RetenioTheme.accent)
            .frame(width: 240, height: 140)
        Slider(value: $separation, in: 0...1) {
            Text("Separation")
        }
        .frame(width: 240)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { CallBackground() }
    .preferredColorScheme(.dark)
}
