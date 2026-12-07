import Foundation
import Observation
import Security

enum RetenioBackend {
    #if targetEnvironment(simulator)
        static let apiURL = URL(string: "http://localhost:3000/api")!
    #else
        static let apiURL = URL(string: "https://www.retenio.app/api")!
    #endif
}

enum CompanionDevice {
    static let token: String? = {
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
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        var item = identity
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess ? token : nil
    }()
}

struct CompanionBackend {
    let deviceToken: String

    struct Reply: Decodable {
        let paired: Bool
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    func send(_ message: [String: any Sendable]) async throws -> Data {
        let url = RetenioBackend.apiURL.appending(path: "companion")
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(deviceToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: message)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            struct ErrorReply: Decodable { let error: String }
            let reply = try? JSONDecoder().decode(ErrorReply.self, from: data)
            throw Failure(message: reply?.error ?? "The web companion is unavailable. Try again.")
        }
        return data
    }

    func markCall(_ ticket: String, ended: Bool) async {
        for attempt in 0..<3 {
            do {
                _ = try await send(["type": "call", "ticket": ticket, "ended": ended])
                return
            } catch {
                guard !Task.isCancelled, attempt < 2 else { return }
                try? await Task.sleep(for: .milliseconds(500 * (attempt + 1)))
            }
        }
    }
}

@Observable
final class CompanionConnection {
    private(set) var isPaired = false
    private(set) var isUpdating = false
    private(set) var errorMessage: String?
    private var version = 0
    private var connectionChange = 0

    private var backend: CompanionBackend? {
        CompanionDevice.token.map { CompanionBackend(deviceToken: $0) }
    }

    func syncTheme(_ theme: AppTheme) async {
        #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["RETENIO_TEST_DEFAULTS_SUITE"] != nil { return }
        #endif
        guard let backend else { return }
        let version = nextVersion()
        let change = connectionChange
        for attempt in 0..<3 {
            guard !Task.isCancelled, version == self.version else { return }
            do {
                let data = try await backend.send(["type": "theme", "theme": theme.rawValue, "version": version])
                let reply = try JSONDecoder().decode(CompanionBackend.Reply.self, from: data)
                if !Task.isCancelled, change == connectionChange, version == self.version, !isUpdating {
                    isPaired = reply.paired
                }
                return
            } catch {
                if attempt < 2 { try? await Task.sleep(for: .milliseconds(500 * (attempt + 1))) }
            }
        }
    }

    func pair(_ token: String, theme: AppTheme) async -> Bool {
        await changeConnection(
            ["type": "pair", "pairingToken": token, "theme": theme.rawValue, "version": nextVersion()],
            paired: true,
        )
    }

    func disconnect() async {
        _ = await changeConnection(["type": "disconnect"], paired: false)
    }

    func clearError() { errorMessage = nil }

    private func changeConnection(_ message: [String: any Sendable], paired: Bool) async -> Bool {
        guard !isUpdating else { return false }
        guard let backend else {
            errorMessage = "The web companion is unavailable. Try again."
            return false
        }
        connectionChange += 1
        isUpdating = true
        errorMessage = nil
        defer { isUpdating = false }
        do {
            _ = try await backend.send(message)
            isPaired = paired
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func nextVersion() -> Int {
        version = max(version + 1, Int(Date.now.timeIntervalSince1970 * 1_000))
        return version
    }
}
