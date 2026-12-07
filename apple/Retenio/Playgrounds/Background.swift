#if DEBUG
    import SwiftUI

    struct CallBackgroundPlayground: View {
        @Environment(\.self) private var environment
        @State private var preset = AppTheme.evergreen
        @State private var palette = CallBackgroundMesh.Palette(theme: .evergreen)
        @State private var motion = CallBackgroundMesh.Motion()
        @State private var still = false
        @State private var position = 0.0

        var body: some View {
            NavigationStack {
                GeometryReader { geometry in
                    VStack(spacing: 0) {
                        sample.frame(height: geometry.size.height * 0.45)
                        controls
                    }
                }
                .navigationTitle("Background Playground")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Button("Reset") {
                        palette = .init(theme: preset)
                        motion = .init()
                        still = false
                        position = 0
                    }
                }
            }
            .preferredColorScheme(.dark)
        }

        private var sample: some View {
            GeometryReader { geometry in
                let scale = geometry.size.width / 402
                ZStack {
                    CallBackgroundMesh(palette: palette, motion: motion, stillPosition: still ? position : nil)
                    RetenioWordmark(size: 72 * scale)
                        .position(x: geometry.size.width / 2, y: geometry.size.height * 0.39)
                }
                .overlay(alignment: .bottom) {
                    CallToggleButton(active: false, disabled: false) {}
                        .scaleEffect(scale)
                        .frame(height: 90 * scale)
                        .padding(.bottom, 38 * scale)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .aspectRatio(402.0 / 874.0, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 16))
            .padding(.vertical, 12)
            .accessibilityHidden(true)
        }

        private var controls: some View {
            Form {
                Section("Palette") {
                    Picker("Theme", selection: $preset) {
                        ForEach(AppTheme.allCases) { theme in
                            Text(theme.title).tag(theme)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: preset) { _, theme in palette = .init(theme: theme) }

                    colorPicker("Shadow", selection: $palette.shadow)
                    colorPicker("Base", selection: $palette.base)
                    colorPicker("Ribbon", selection: $palette.ribbon)
                    colorPicker("Highlight", selection: $palette.highlight)
                }

                Section("Motion") {
                    Toggle("Still Preview", isOn: $still)
                    if still {
                        adjustment("Loop Position", value: $position, range: 0...1, step: 0.01, format: .percent.precision(.fractionLength(0)))
                    }
                    adjustment("Movement", value: $motion.amount, range: 0...1, step: 0.01, format: .percent.precision(.fractionLength(0)))
                    adjustment("Cycle Duration", value: $motion.duration, range: 4...30, step: 0.5, format: .number.precision(.fractionLength(1)), unit: "s")
                        .disabled(still)
                }
            }
            .listSectionSpacing(.compact)
        }

        private func colorPicker(_ title: String, selection: Binding<Color>) -> some View {
            let color = selection.wrappedValue.resolve(in: environment)
            let channels = [color.red, color.green, color.blue].map { Int((min(1, max(0, $0)) * 255).rounded()) }
            let hex = String(format: "#%02X%02X%02X", channels[0], channels[1], channels[2])
            return ColorPicker(selection: selection, supportsOpacity: false) {
                LabeledContent(title) {
                    Text(hex).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .accessibilityLabel(title)
            .accessibilityValue(hex)
        }

        private func adjustment<Format: FormatStyle>(
            _ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: Format, unit: String = "",
        ) -> some View where Format.FormatInput == Double, Format.FormatOutput == String {
            let number = format.format(value.wrappedValue)
            let reading = unit.isEmpty ? number : "\(number) \(unit)"
            return VStack(alignment: .leading, spacing: 8) {
                LabeledContent(title) {
                    Text(reading).monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityHidden(true)
                Slider(value: value, in: range, step: step) { Text(title) }
                    .accessibilityValue(reading)
            }
        }
    }

    #Preview("Background Playground — iPhone") {
        CallBackgroundPlayground()
    }
#endif
