import SwiftUI

struct SettingsView: View {
    @Bindable var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss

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

                Section {
                    Picker("Conversation voice", selection: $settings.voice) {
                        ForEach(ConversationVoice.allCases) { voice in Text(voice.title).tag(voice) }
                    }
                } header: {
                    Text("Voice")
                } footer: {
                    Text(
                        "Your choice applies to new calls."
                    )
                }
            }
            .navigationTitle("Settings")
            .preferredColorScheme(.dark)
            .tint(settings.theme.accent)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    }
                }
            }
        }
    }
}
