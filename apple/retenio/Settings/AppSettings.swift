import Foundation
import Observation
import Security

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
    static let shared = AppSettings()
    private let defaults: UserDefaults
    var voice: ConversationVoice {
        didSet { defaults.set(voice.rawValue, forKey: "conversationVoice") }
    }

    var theme: AppTheme {
        didSet { defaults.set(theme.rawValue, forKey: "appTheme") }
    }

    private static let inviteQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.albertsaniza.retenio",
        kSecAttrAccount as String: "featureRequestInvite",
    ]

    var featureRequestInvite: String {
        var query = Self.inviteQuery
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
            let data = item as? Data
        else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    func saveFeatureRequestInvite(_ invite: String) -> Bool {
        let invite = invite.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = Self.inviteQuery
        if invite.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let value = [kSecValueData as String: Data(invite.utf8)]
        let status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var item = query.merging(value) { _, value in value }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = AppTheme(rawValue: defaults.string(forKey: "appTheme") ?? "") ?? .evergreen
        voice = ConversationVoice(rawValue: defaults.string(forKey: "conversationVoice") ?? "") ?? .marin
    }
}
