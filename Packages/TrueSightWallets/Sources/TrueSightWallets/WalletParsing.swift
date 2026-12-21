import Foundation
import TrueSightCore

/// What one provider response says about an account.
///
/// `amountUSD` is nil when the provider answered but quotes no remaining balance.
/// `usageUSD` is the provider's own cumulative usage total, when it reports one.
struct WalletBalance: Sendable, Equatable {
    let amountUSD: Double?
    let usageUSD: Double?
    let kind: BalanceKind
    let label: String?
    let usageDailyUSD: Double?
    let usageWeeklyUSD: Double?
    let usageMonthlyUSD: Double?

    init(
        amountUSD: Double?,
        usageUSD: Double? = nil,
        kind: BalanceKind = .wallet,
        label: String? = nil,
        usageDailyUSD: Double? = nil,
        usageWeeklyUSD: Double? = nil,
        usageMonthlyUSD: Double? = nil
    ) {
        self.amountUSD = amountUSD
        self.usageUSD = usageUSD
        self.kind = kind
        self.label = label
        self.usageDailyUSD = usageDailyUSD
        self.usageWeeklyUSD = usageWeeklyUSD
        self.usageMonthlyUSD = usageMonthlyUSD
    }
}

enum WalletResponseError: Error, Sendable, Equatable {
    case malformedBody
}

protocol BalanceResponseParsing: Sendable {
    func balance(from data: Data) throws -> WalletBalance
}

/// Parses `GET https://api.deepseek.com/user/balance`.
///
/// An account the provider reports as not available carries no figure, so it reports no amount
/// rather than a zero the provider never quoted.
struct DeepSeekBalanceParser: BalanceResponseParsing {
    func balance(from data: Data) throws -> WalletBalance {
        guard let response = try? JSONDecoder().decode(DeepSeekBalanceResponse.self, from: data) else {
            throw WalletResponseError.malformedBody
        }
        guard response.isAvailable, let info = response.balanceInfos.first else {
            return WalletBalance(amountUSD: nil, usageUSD: nil, kind: .wallet)
        }
        guard let amount = Double(info.totalBalance) else {
            throw WalletResponseError.malformedBody
        }
        return WalletBalance(amountUSD: amount, usageUSD: nil, kind: .wallet)
    }
}

private struct DeepSeekBalanceResponse: Decodable {
    let isAvailable: Bool
    let balanceInfos: [DeepSeekBalanceInfo]

    enum CodingKeys: String, CodingKey {
        case isAvailable = "is_available"
        case balanceInfos = "balance_infos"
    }
}

private struct DeepSeekBalanceInfo: Decodable {
    let totalBalance: String

    enum CodingKeys: String, CodingKey {
        case totalBalance = "total_balance"
    }
}

/// Parses `GET https://openrouter.ai/api/v1/auth/key`.
///
/// Remaining balance is the key's spend limit minus its usage. That is a per-key cap, not the
/// account wallet, so it is labelled as one. A key without a limit has no remaining amount to
/// report, but its cumulative usage is still shown.
struct OpenRouterBalanceParser: BalanceResponseParsing {
    func balance(from data: Data) throws -> WalletBalance {
        guard let response = try? JSONDecoder().decode(OpenRouterKeyResponse.self, from: data) else {
            throw WalletResponseError.malformedBody
        }
        let amount = response.data.limit.map { max($0 - response.data.usage, 0) }
        return WalletBalance(
            amountUSD: amount,
            usageUSD: response.data.usage,
            kind: .keyLimit,
            label: response.data.label,
            usageDailyUSD: response.data.usageDaily,
            usageWeeklyUSD: response.data.usageWeekly,
            usageMonthlyUSD: response.data.usageMonthly
        )
    }
}

private struct OpenRouterKeyResponse: Decodable {
    let data: OpenRouterKeyPayload
}

private struct OpenRouterKeyPayload: Decodable {
    let label: String?
    let usage: Double
    let usageDaily: Double?
    let usageWeekly: Double?
    let usageMonthly: Double?
    let limit: Double?

    enum CodingKeys: String, CodingKey {
        case label
        case usage
        case usageDaily = "usage_daily"
        case usageWeekly = "usage_weekly"
        case usageMonthly = "usage_monthly"
        case limit
    }
}
