import Combine
import ConvexMobile
import Foundation
import OSLog
import Observation
import Security

enum CompanionDevice {
    static let id: String? = {
        #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["RETENIO_TEST_DEFAULTS_SUITE"] != nil {
                return nil
            }
        #endif
        let identity: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.albertsaniza.retenio.companion",
            kSecAttrAccount as String: "device",
        ]
        var result: CFTypeRef?
        var lookup = identity
        lookup[kSecReturnData as String] = true
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data {
            return String(decoding: data, as: UTF8.self)
        }
        guard status == errSecItemNotFound else { return nil }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        let id = bytes.map { String(format: "%02x", $0) }.joined()
        var item = identity
        item[kSecValueData as String] = Data(id.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess ? id : nil
    }()
}

@Observable
final class CompanionConnection {
    private static let convex = ConvexClient(
        deploymentUrl: Bundle.main.object(forInfoDictionaryKey: "ConvexDeploymentURL") as! String
    )
    private static let logger = Logger(subsystem: "com.albertsaniza.retenio", category: "CompanionConnection")

    private(set) var screenID: String?
    private(set) var isUpdating = false
    private(set) var errorMessage: String?

    func watchScreen() async {
        guard let deviceId = CompanionDevice.id else { return }
        do {
            let pairs = Self.convex.subscribe(to: "get:pair", with: ["deviceId": deviceId], yielding: Pair?.self)
            for try await pair in pairs.values {
                screenID = pair?.screenId
            }
        } catch {
            Self.logger.error("Could not observe the companion screen: \(error.localizedDescription)")
        }
    }

    func syncTheme(_ theme: AppTheme) async {
        guard let deviceId = CompanionDevice.id else { return }
        do {
            try await Self.convex.mutation("update:theme", with: ["deviceId": deviceId, "theme": theme.title])
        } catch {
            // The next theme change or foreground session will sync again.
        }
    }

    func pair(_ screenId: String, theme: AppTheme) async -> Bool {
        await changeConnection(
            "session:pair",
            with: ["screenId": screenId, "theme": theme.title],
        )
    }

    func disconnect() async {
        _ = await changeConnection("session:unpair")
    }

    func clearError() { errorMessage = nil }

    private func changeConnection(_ mutation: String, with arguments: [String: String] = [:]) async -> Bool {
        guard !isUpdating else { return false }
        guard let deviceId = CompanionDevice.id else {
            errorMessage = "The web companion is unavailable. Try again."
            return false
        }
        isUpdating = true
        errorMessage = nil
        defer { isUpdating = false }
        do {
            var args = arguments
            args["deviceId"] = deviceId
            try await Self.convex.mutation(mutation, with: args)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private nonisolated struct Pair: Decodable {
        let screenId: String
    }
}
