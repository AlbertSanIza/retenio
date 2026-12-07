import SwiftUI

struct SettingsView: View {
    @Bindable var settings = AppSettings.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsVoiceOptions = false
    let voicePreview: VoicePreview
    let canPlayVoicePreview: () -> Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $settings.theme) {
                        ForEach(AppTheme.allCases) { theme in
                            HStack {
                                Circle().fill(
                                    LinearGradient(
                                        colors: [theme.accent, theme.backgroundTop], startPoint: .topLeading,
                                        endPoint: .bottomTrailing, )
                                ).frame(width: 26, height: 26).accessibilityHidden(true)
                                Text(theme.title)
                            }
                            .tag(theme)
                            .accessibilityIdentifier("theme-\(theme.rawValue)")
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                .listRowBackground(Rectangle().fill(.fill.quaternary))

                Section("Voice") {
                    voiceOptions
                    if voicePreview.failed {
                        Text("Couldn’t play the voice preview.")
                            .foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(Rectangle().fill(.fill.quaternary))

                Section("Captions") {
                    Toggle("Your Speech", isOn: $settings.showsUserCaptions)
                    Toggle("Retenio’s Speech", isOn: $settings.showsRetenioCaptions)
                }
                .listRowBackground(Rectangle().fill(.fill.quaternary))

                Section("Calls") {
                    Toggle("Start on Speaker", isOn: $settings.startsCallsOnSpeaker)
                }
                .listRowBackground(Rectangle().fill(.fill.quaternary))
            }
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .preferredColorScheme(.dark)
            .tint(settings.theme.accent)
        }
        .retenioSheet()
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { voicePreview.stop() }
        }
        .onDisappear { voicePreview.stop() }
    }

    private var voiceOptions: some View {
        Button {
            showsVoiceOptions = true
        } label: {
            LabeledContent("Options") {
                HStack(spacing: 5) {
                    Text(settings.voice.title)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(settings.theme.accent)
            }
            .foregroundStyle(.primary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(settings.voice.title)
        .accessibilityIdentifier("voice-options")
        .popover(isPresented: $showsVoiceOptions) {
            List {
                Picker(
                    "Options",
                    selection: Binding(
                        get: { settings.voice },
                        set: { voice in
                            settings.voice = voice
                            showsVoiceOptions = false
                        },
                    ),
                ) {
                    ForEach(ConversationVoice.allCases) { voice in Text(voice.title).tag(voice) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(idealWidth: 240, idealHeight: 520)
            .presentationCompactAdaptation(.popover)
        }
        .onChange(of: settings.voice) { _, voice in
            if canPlayVoicePreview() { voicePreview.play(voice) }
        }
    }
}

extension View {
    func retenioSheet(_ detent: PresentationDetent = .fraction(0.9)) -> some View {
        presentationDetents([detent])
            .presentationBackground {
                Color.clear.glassEffect(.regular, in: .containerRelative)
            }
            .presentationDragIndicator(.visible)
            .background { RetenioSheetGlass() }
    }
}

private struct RetenioSheetGlass: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            var host = parent
            while let controller = host {
                if controller.presentingViewController != nil, let sheet = controller.sheetPresentationController {
                    // Keep the sheet's native glass backdrop tinted by the call screen.
                    let glass = UIGlassEffect(style: .regular)
                    let detents = sheet.detents
                    for detent in detents { detent.backgroundEffect = glass }
                    sheet.detents = detents
                    return
                }
                host = controller.parent
            }
        }
    }
}
