import CryptoKit
import Foundation
import Security
import TrueSightCore

/// The boundary the poller reads API keys through, so tests never touch the real Keychain.
public protocol WalletKeyProviding: Sendable {
    /// The provider's API key, or nil when the user has not stored one.
    func apiKey(for provider: Provider) throws -> String?
    /// The API key for a named Keychain account, or nil when missing or unreadable.
    func key(forAccount account: String) -> String?
    /// Whether the named Keychain account is configured, missing, or unavailable.
    func keyState(forAccount account: String) -> ProviderKeyState
}

public enum WalletKeyError: Error, Sendable, Equatable {
    case keychainUnavailable(status: Int32)
}

/// What the Settings screen needs to show for one provider.
public enum ProviderKeyState: Sendable, Equatable {
    case configured
    case notConfigured
    /// The Keychain refused the read, so the provider has to be treated as unavailable.
    case unavailable
}

extension WalletKeyProviding {
    /// Reads one provider's key and turns any Keychain failure into a plain state, so a caller
    /// never has to stop on it. `errSecItemNotFound` is simply "not configured".
    public func keyState(for provider: Provider) -> ProviderKeyState {
        do {
            return try apiKey(for: provider) == nil ? .notConfigured : .configured
        } catch {
            return .unavailable
        }
    }

    public func key(forAccount account: String) -> String? {
        guard let provider = Provider(providerID: account) else { return nil }
        return try? apiKey(for: provider)
    }

    public func keyState(forAccount account: String) -> ProviderKeyState {
        guard let provider = Provider(providerID: account) else { return .notConfigured }
        return keyState(for: provider)
    }
}

/// A key store the Settings screen can write to and remove from.
public protocol WalletKeyStoring: WalletKeyProviding {
    func saveKey(_ key: String, for provider: Provider) throws
    func removeKey(for provider: Provider) throws
}

/// Reads provider keys from generic-password items in the user's login Keychain.
///
/// True Sight never stores a key anywhere else, and the poller never logs one.
public struct KeychainWalletKeys: WalletKeyStoring {
    public static let defaultService = "com.adityarao.truesight.apikeys"

    private let service: String

    public init(service: String = KeychainWalletKeys.defaultService) {
        self.service = service
    }

    public static func account(for provider: Provider) -> String {
        provider.rawValue
    }

    /// Returns a 16-character lowercase hex prefix of the key's SHA-256 digest without exposing
    /// or logging the raw secret.
    public static func fingerprint(forKey key: String) -> String {
        let digest = SHA256.hash(data: Data(key.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    public func apiKey(for provider: Provider) throws -> String? {
        try readKey(forAccount: Self.account(for: provider))
    }

    public func key(forAccount account: String) -> String? {
        try? readKey(forAccount: account)
    }

    public func keyState(forAccount account: String) -> ProviderKeyState {
        do {
            return try readKey(forAccount: account) == nil ? .notConfigured : .configured
        } catch {
            return .unavailable
        }
    }

    /// Writes the key as a generic-password item in the login Keychain. An empty key removes it.
    public func saveKey(_ key: String, for provider: Provider) throws {
        try saveKey(key, forAccount: Self.account(for: provider))
    }

    /// Writes the key for a named Keychain account. An empty key removes it.
    public func saveKey(_ key: String, forAccount account: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            try removeKey(forAccount: account)
            return
        }
        guard let data = trimmed.data(using: .utf8) else { return }
        let query = Self.baseQuery(forAccount: account, service: service)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw WalletKeyError.keychainUnavailable(status: addStatus)
            }
        default:
            throw WalletKeyError.keychainUnavailable(status: status)
        }
    }

    public func removeKey(for provider: Provider) throws {
        try removeKey(forAccount: Self.account(for: provider))
    }

    public func removeKey(forAccount account: String) throws {
        let status = SecItemDelete(Self.baseQuery(forAccount: account, service: service) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw WalletKeyError.keychainUnavailable(status: status)
        }
    }

    private func readKey(forAccount account: String) throws -> String? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(Self.query(forAccount: account, service: service) as CFDictionary, &result)
        switch status {
        case errSecItemNotFound:
            return nil
        case errSecSuccess:
            guard let data = result as? Data,
                let stored = String(data: data, encoding: .utf8)
            else { return nil }
            let key = stored.trimmingCharacters(in: .whitespacesAndNewlines)
            return key.isEmpty ? nil : key
        default:
            throw WalletKeyError.keychainUnavailable(status: status)
        }
    }

    private static func baseQuery(forAccount account: String, service: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func query(forAccount account: String, service: String) -> [String: Any] {
        var query = baseQuery(forAccount: account, service: service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return query
    }
}
