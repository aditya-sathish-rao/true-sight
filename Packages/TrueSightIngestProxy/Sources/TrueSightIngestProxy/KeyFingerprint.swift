import CryptoKit
import Foundation

enum KeyFingerprint {
    static func from(_ head: HTTPRequestHead) -> String? {
        if let auth = head.header("authorization"), let token = extractBearerOrRawToken(auth) {
            return digestPrefix(for: token)
        }
        if let apiKey = head.header("x-api-key")?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty {
            return digestPrefix(for: apiKey)
        }
        return nil
    }

    private static func extractBearerOrRawToken(_ headerValue: String) -> String? {
        let trimmed = headerValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "bearer" else { return nil }
        let bearerPrefix = "bearer "
        if trimmed.lowercased().hasPrefix(bearerPrefix) {
            let token = trimmed.dropFirst(bearerPrefix.count)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return token.isEmpty ? nil : token
        }
        return trimmed
    }

    static func digestPrefix(for token: String) -> String {
        let digest = SHA256.hash(data: Data(token.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}
