import AVFoundation
import Foundation
import Testing

@testable import Retenio

@MainActor struct AppSettingsTests {
    @Test func defaultsAndPersistence() throws {
        let suite = "RetenioTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.voice == .marin)
        #expect(settings.theme == .evergreen)
        #expect(settings.showsRetenioCaptions)
        #expect(settings.showsUserCaptions)
        #expect(settings.startsCallsOnSpeaker)

        settings.voice = .cedar
        settings.theme = .midnight
        settings.showsRetenioCaptions = false
        settings.showsUserCaptions = false
        settings.startsCallsOnSpeaker = false

        let reopened = AppSettings(defaults: defaults)
        #expect(reopened.voice == .cedar)
        #expect(reopened.theme == .midnight)
        #expect(!reopened.showsRetenioCaptions)
        #expect(!reopened.showsUserCaptions)
        #expect(!reopened.startsCallsOnSpeaker)

        defaults.set("unknown", forKey: "conversationVoice")
        defaults.set("unknown", forKey: "appTheme")
        defaults.set("unknown", forKey: "startsCallsOnSpeaker")
        let recovered = AppSettings(defaults: defaults)
        #expect(recovered.voice == .marin)
        #expect(recovered.theme == .evergreen)
        #expect(recovered.startsCallsOnSpeaker)
    }

    @Test(arguments: ConversationVoice.allCases)
    func everyVoiceHasADecodablePreview(_ voice: ConversationVoice) throws {
        let url = try #require(Bundle.main.url(forResource: "voice-preview-\(voice.rawValue)", withExtension: "m4a"))
        let player = try AVAudioPlayer(contentsOf: url)
        #expect(player.duration > 0)
        #expect(player.numberOfChannels > 0)
    }

    @Test func privacyDescriptionsAreBundled() throws {
        for key in ["NSMicrophoneUsageDescription", "NSCameraUsageDescription"] {
            let description = try #require(Bundle.main.object(forInfoDictionaryKey: key) as? String)
            #expect(!description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    @Test func previewSelectionReplacesThePlayingClipAndCanStop() async throws {
        let preview = VoicePreview()
        defer { preview.stop() }

        preview.play(.marin)
        let marin = try await playingClip(in: preview)
        #expect(marin.isPlaying)
        #expect(marin.url?.lastPathComponent == "voice-preview-marin.m4a")

        preview.play(.cedar)
        let cedar = try await playingClip(in: preview)
        #expect(!marin.isPlaying)
        #expect(cedar.isPlaying)
        #expect(cedar.url?.lastPathComponent == "voice-preview-cedar.m4a")

        await preview.stopAndWait()
        #expect(preview.player == nil)
        #expect(!cedar.isPlaying)
        #expect(!preview.failed)
    }

    private func playingClip(in preview: VoicePreview) async throws -> AVAudioPlayer {
        let deadline = ContinuousClock.now + .seconds(3)
        while preview.player == nil, !preview.failed, .now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        return try #require(preview.player)
    }
}
