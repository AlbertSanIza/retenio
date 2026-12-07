import SwiftUI

/// One set of shapes separates into resting dots, then eases into quiet motion and speech.
struct CallDots: View {
    struct Presentation: Equatable {
        let active: Bool
        let connected: Bool
    }

    let presentation: Presentation
    let tint: Color
    var level: Float = 0
    var isQuiet = false
    var motionDisabled = false
    var glass: Glass? = .clear
    var glassTintStrength = RetenioTheme.waveformTintStrength
    var glassGradientStrength = RetenioTheme.waveformGradientStrength
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var separation = 0.0
    @State private var motionStartedAt: Date?
    @State private var transitionGeneration = 0
    @State private var voiceLevel = Envelope(initialValue: 0, attack: 0.035, release: 0.11)
    @State private var brightness = Envelope(initialValue: 1, attack: 0.07, release: 0.18)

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
                    breathAmount: still ? 0 : 0.3 + 0.7 * speechAmount,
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
        .opacity(presentation.active ? 1 : 0)
        .animation(presentation.active ? .easeIn(duration: 0.25) : .easeOut(duration: 0.25), value: presentation.active)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.connected ? "Voice Conversation" : "Connecting")
        .accessibilityValue(presentation.connected ? (isQuiet ? "Retenio is quiet" : "Retenio is speaking") : "")
        .accessibilityHidden(!presentation.active)
    }

    private func transition(to state: Presentation, animated: Bool) {
        transitionGeneration += 1
        let generation = transitionGeneration
        // Keep the last shape and breathing phase during the fade-out.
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

    struct Envelope {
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

        mutating func update(to newValue: Double, at now: Date = .now) {
            guard newValue != target else { return }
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
    let tint: Color
    var glass: Glass? = nil
    var glassGradientStrength = 0.0

    var animatableData: Double {
        get { separation }
        set { separation = newValue }
    }

    var body: some View {
        GeometryReader { geometry in
            let shapes = rectangles(in: geometry.size)
            if let glass {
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
                .background {
                    // Let the native glass sample the shading underneath.
                    if glassGradientStrength > 0 {
                        shadedShape(shapes, pronounced: true)
                            .opacity(min(1, glassGradientStrength))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            } else {
                shadedShape(shapes)
            }
        }
    }

    func rectangles(in size: CGSize) -> [CGRect] {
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
            let restingBob = sin(Double(index) * 0.82)
            let restingBreath = (restingBob + 1) * breathHeight
            let restingOffset = restingBob * bobHeight
            let voice = level * (30 + (sin(voicePhase) + 1) * 29)
            let width = 38 + softness * (38 + sin(phase) * 4)
            let height = 38 + softness * (42 + cos(phase * 0.8) * 6) + progress * restingBreath + motionAmount * (breath - restingBreath + voice)
            let x = size.width / 2 + offset * (6 + 44 * progress)
            let y = size.height / 2 + sin(phase) * 5 * softness + progress * restingOffset + (sin(dotPhase) * bobHeight - restingOffset) * motionAmount
            return CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
        }
    }

    private func shadedShape(_ shapes: [CGRect], pronounced: Bool = false) -> some View {
        Canvas { context, size in
            let progress = min(1, max(0, separation))
            let shade = tint.mix(with: .black, by: pronounced ? 0.55 : 0.24)
            let gradient = Gradient(
                stops: pronounced
                    ? [
                        .init(color: .white, location: 0),
                        .init(color: .white, location: 0.25),
                        .init(color: tint, location: 0.45),
                        .init(color: shade, location: 0.8),
                        .init(color: shade, location: 1),
                    ]
                    : [
                        .init(color: .white.opacity(0.95), location: 0),
                        .init(color: tint, location: 0.55),
                        .init(color: shade, location: 1),
                    ])
            // Keep the liquid silhouette separate from its lighting so the filter does not flatten the color.
            context.clipToLayer { mask in
                mask.addFilter(.alphaThreshold(min: 0.5, color: .white))
                mask.addFilter(.blur(radius: 8 * (1 - progress)))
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
