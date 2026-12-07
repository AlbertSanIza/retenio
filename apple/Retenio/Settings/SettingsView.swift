import SwiftUI

struct SettingsView: View {
    @Bindable var settings = AppSettings.shared
    @Environment(\.scenePhase) private var scenePhase
    let voicePreview: VoicePreview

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

                Section("Voice") {
                    Picker("Options", selection: $settings.voice) {
                        ForEach(ConversationVoice.allCases) { voice in Text(voice.title).tag(voice) }
                    }
                    .onChange(of: settings.voice) { _, voice in voicePreview.play(voice) }
                    if voicePreview.failed {
                        Text("Couldn’t play the voice preview.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .listSectionSpacing(.compact)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .preferredColorScheme(.dark)
            .tint(settings.theme.accent)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { voicePreview.stop() }
        }
        .onDisappear { voicePreview.stop() }
    }
}
