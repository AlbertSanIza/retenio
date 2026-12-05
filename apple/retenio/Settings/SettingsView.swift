import SwiftUI

struct SettingsView: View {
    @Bindable var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var featureRequestInvite = AppSettings.shared.featureRequestInvite
    @State private var inviteSaveFailed = false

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

                Section {
                    SecureField("Invite code", text: $featureRequestInvite)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Feature requests")
                } footer: {
                    Text("Enter an invite to send feature requests during calls.")
                }
            }
            .navigationTitle("Settings")
            .preferredColorScheme(.dark)
            .tint(settings.theme.accent)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        guard featureRequestInvite == settings.featureRequestInvite || settings.saveFeatureRequestInvite(featureRequestInvite) else {
                            inviteSaveFailed = true
                            return
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    }
                }
            }
            .alert("Could not save the invite", isPresented: $inviteSaveFailed) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}
