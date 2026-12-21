import Foundation
import TrueSightCore

/// One provider account True Sight can poll for a prepaid balance.
///
/// A nil `balanceURL` means the provider exposes no balance endpoint. The poller
/// reports such an account as unavailable and makes no request for it.
public struct WalletAccount: Sendable, Equatable {
    public let provider: Provider
    public let balanceURL: URL?
    public let accountID: String?
    public let displayName: String?
    public let credentialAccount: String?

    public var id: String { accountID ?? provider.rawValue }

    public init(
        provider: Provider,
        balanceURL: URL?,
        accountID: String? = nil,
        displayName: String? = nil,
        credentialAccount: String? = nil
    ) {
        self.provider = provider
        self.balanceURL = balanceURL
        self.accountID = accountID
        self.displayName = displayName
        self.credentialAccount = credentialAccount
    }

    /// Maps a named API key to a pollable wallet account when its provider exposes a balance
    /// endpoint; returns nil for providers without one.
    public static func from(_ key: NamedAPIKey) -> WalletAccount? {
        let url: URL?
        switch key.provider {
        case .deepseek:
            url = WalletEndpoints.deepSeekBalance
        case .openrouter:
            url = WalletEndpoints.openRouterKey
        case .anthropic, .openai, .google, .other:
            return nil
        }
        return WalletAccount(
            provider: key.provider,
            balanceURL: url,
            accountID: key.id,
            displayName: key.label,
            credentialAccount: key.id
        )
    }

    /// The three account rows True Sight shows. Anthropic currently exposes no balance endpoint.
    public static let standard: [WalletAccount] = [
        WalletAccount(provider: .anthropic, balanceURL: nil),
        WalletAccount(provider: .deepseek, balanceURL: WalletEndpoints.deepSeekBalance),
        WalletAccount(provider: .openrouter, balanceURL: WalletEndpoints.openRouterKey),
    ]
}

public enum WalletEndpoints {
    public static let deepSeekBalance = URL(string: "https://api.deepseek.com/user/balance")
    public static let deepSeekModels = URL(string: "https://api.deepseek.com/models")
    public static let openRouterKey = URL(string: "https://openrouter.ai/api/v1/auth/key")
    public static let openRouterModels = URL(string: "https://openrouter.ai/api/v1/models")
}

public struct WalletConfiguration: Sendable, Equatable {
    public static let defaultPollInterval: TimeInterval = 60
    public static let defaultRequestTimeout: TimeInterval = 15

    public let accounts: [WalletAccount]
    public let pollInterval: TimeInterval
    public let requestTimeout: TimeInterval
    public let backoff: BackoffPolicy

    /// `pollInterval` and `requestTimeout` are injected so tests never wait on a real clock.
    public init(
        accounts: [WalletAccount] = WalletAccount.standard,
        pollInterval: TimeInterval = WalletConfiguration.defaultPollInterval,
        requestTimeout: TimeInterval = WalletConfiguration.defaultRequestTimeout,
        backoff: BackoffPolicy? = nil
    ) {
        self.accounts = accounts
        self.pollInterval = pollInterval
        self.requestTimeout = requestTimeout
        self.backoff = backoff ?? .standard(pollInterval: pollInterval)
    }
}

/// Capped exponential backoff for a repeatedly failing poll.
public struct BackoffPolicy: Sendable, Equatable {
    public let initialDelay: TimeInterval
    public let multiplier: Double
    public let maximumDelay: TimeInterval

    public init(initialDelay: TimeInterval, multiplier: Double = 2, maximumDelay: TimeInterval) {
        self.initialDelay = initialDelay
        self.multiplier = multiplier
        self.maximumDelay = maximumDelay
    }

    /// A provider that keeps failing is retried after the poll interval, then at doubling
    /// delays up to eight intervals.
    public static func standard(pollInterval: TimeInterval) -> BackoffPolicy {
        BackoffPolicy(initialDelay: pollInterval, maximumDelay: pollInterval * 8)
    }

    /// Delay before the next attempt. `failures` is the number of consecutive failed polls.
    public func delay(afterFailures failures: Int) -> TimeInterval {
        guard failures > 1 else { return capped(initialDelay) }
        let exponent = min(failures - 1, 16)
        return capped(initialDelay * pow(multiplier, Double(exponent)))
    }

    private func capped(_ value: TimeInterval) -> TimeInterval {
        min(value, maximumDelay)
    }
}
