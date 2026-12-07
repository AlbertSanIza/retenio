import Foundation
import Observation

nonisolated enum ConversationVoice: String, CaseIterable, Identifiable {
    case alloy, ash, ballad, cedar, coral, echo, marin, sage, shimmer, verse
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

nonisolated enum AppTheme: String, CaseIterable, Identifiable {
    case evergreen, midnight, plum
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

@MainActor @Observable
final class AppSettings {
    static let shared: AppSettings = {
        #if DEBUG && targetEnvironment(simulator)
            let environment = ProcessInfo.processInfo.environment
            if let suite = environment["RETENIO_TEST_DEFAULTS_SUITE"], let defaults = UserDefaults(suiteName: suite) {
                if environment["RETENIO_TEST_RESET_PREFERENCES"] == "1" { defaults.removePersistentDomain(forName: suite) }
                return AppSettings(defaults: defaults)
            }
        #endif
        return AppSettings()
    }()
    private let defaults: UserDefaults
    var voice: ConversationVoice {
        didSet { defaults.set(voice.rawValue, forKey: "conversationVoice") }
    }

    var theme: AppTheme {
        didSet { defaults.set(theme.rawValue, forKey: "appTheme") }
    }

    var showsUserCaptions: Bool {
        didSet { defaults.set(showsUserCaptions, forKey: "showsUserCaptions") }
    }

    var showsRetenioCaptions: Bool {
        didSet { defaults.set(showsRetenioCaptions, forKey: "showsRetenioCaptions") }
    }

    var startsCallsOnSpeaker: Bool {
        didSet { defaults.set(startsCallsOnSpeaker, forKey: "startsCallsOnSpeaker") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = AppTheme(rawValue: defaults.string(forKey: "appTheme") ?? "") ?? .evergreen
        voice = ConversationVoice(rawValue: defaults.string(forKey: "conversationVoice") ?? "") ?? .marin
        showsUserCaptions = defaults.object(forKey: "showsUserCaptions") as? Bool ?? true
        showsRetenioCaptions = defaults.object(forKey: "showsRetenioCaptions") as? Bool ?? true
        startsCallsOnSpeaker = defaults.object(forKey: "startsCallsOnSpeaker") as? Bool ?? true
    }
}
