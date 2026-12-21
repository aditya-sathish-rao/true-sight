import CryptoKit
import Foundation
import Testing
import TrueSightCore

@testable import TrueSightWallets

@Suite("Multi-key wallets")
struct WalletMultiKeyTests {
    private static let pollDate = TrueSightFixtures.referenceDate

    private struct AccountKeys: WalletKeyProviding {
        let byAccount: [String: String]

        func apiKey(for provider: Provider) throws -> String? {
            byAccount[provider.rawValue]
        }

        func key(forAccount account: String) -> String? {
            byAccount[account]
        }

        func keyState(forAccount account: String) -> ProviderKeyState {
            byAccount[account] == nil ? .notConfigured : .configured
        }
    }

    private actor AuthRoutingTransport: WalletTransport {
        private let scripts: [String: [StubTransport.Outcome]]
        private var indices: [String: Int] = [:]

        init(byAuthorization scripts: [String: [StubTransport.Outcome]]) {
            self.scripts = scripts
        }

        func get(_ request: URLRequest) async throws -> WalletHTTPResponse {
            let auth = request.value(forHTTPHeaderField: "Authorization") ?? ""
            guard let script = scripts[auth], !script.isEmpty else {
                preconditionFailure("no scripted outcome for \(auth)")
            }
            let index = min(indices[auth, default: 0], script.count - 1)
            indices[auth] = index + 1
            switch script[index] {
            case .response(let statusCode, let body):
                return WalletHTTPResponse(statusCode: statusCode, body: Data(body.utf8))
            case .timeout:
                throw URLError(.timedOut)
            }
        }
    }

    private actor IndependentScheduler: WalletScheduler {
        private let date: Date
        private(set) var recordedDelays: [TimeInterval] = []

        init(date: Date) {
            self.date = date
        }

        func now() async -> Date { date }

        func sleep(for duration: TimeInterval) async throws {
            recordedDelays.append(duration)
            if duration >= 40 {
                throw CancellationError()
            }
            if recordedDelays.contains(20), recordedDelays.filter({ $0 == 10 }).count >= 3 {
                throw CancellationError()
            }
        }
    }

    private actor ParkedScheduler: WalletScheduler {
        private let date: Date

        init(date: Date) {
            self.date = date
        }

        func now() async -> Date { date }

        func sleep(for duration: TimeInterval) async throws {
            try await Task.sleep(for: .seconds(3_600))
        }
    }

    @Test("Updating named accounts makes the live poller add and remove them without relaunch")
    func livePollerReconfiguresAccounts() async throws {
        let transport = StubTransport(byURL: [
            TestEndpoints.deepSeekString: [.response(statusCode: 200, body: WalletFixtures.deepSeekBalance)],
            TestEndpoints.openRouterString: [.response(statusCode: 200, body: WalletFixtures.openRouterKey)],
        ])
        let scheduler = ParkedScheduler(date: Self.pollDate)
        let controller = WalletPollerController(
            configuration: WalletConfiguration(accounts: [TestAccounts.deepSeek], pollInterval: 10),
            keys: StubKeys(),
            transport: transport,
            scheduler: scheduler
        )
        let stream = controller.updates()
        var iterator = stream.makeAsyncIterator()

        let first = await iterator.next()
        #expect(first?.provider == Provider.deepseek.rawValue)

        await controller.update(accounts: [TestAccounts.openRouter])
        let second = await iterator.next()
        #expect(second?.provider == Provider.openrouter.rawValue)

        await controller.update(accounts: [])
        await controller.update(accounts: [TestAccounts.deepSeek])
        let third = await iterator.next()
        #expect(third?.provider == Provider.deepseek.rawValue)

        await controller.stop()
    }

    @Test("WalletAccount.from maps DeepSeek and OpenRouter keys and returns nil for others")
    func walletAccountFromNamedKey() {
        let deepSeek = NamedAPIKey(id: "ds-1", provider: .deepseek, label: "DeepSeek · Prod")
        let openRouter = NamedAPIKey(id: "or-1", provider: .openrouter, label: "OpenRouter · Workers")
        let anthropic = NamedAPIKey(id: "an-1", provider: .anthropic, label: "Anthropic")

        let dsAccount = WalletAccount.from(deepSeek)
        #expect(dsAccount?.provider == .deepseek)
        #expect(dsAccount?.balanceURL == WalletEndpoints.deepSeekBalance)
        #expect(dsAccount?.accountID == "ds-1")
        #expect(dsAccount?.displayName == "DeepSeek · Prod")
        #expect(dsAccount?.credentialAccount == "ds-1")

        let orAccount = WalletAccount.from(openRouter)
        #expect(orAccount?.provider == .openrouter)
        #expect(orAccount?.balanceURL == WalletEndpoints.openRouterKey)
        #expect(orAccount?.accountID == "or-1")
        #expect(orAccount?.displayName == "OpenRouter · Workers")
        #expect(orAccount?.credentialAccount == "or-1")

        #expect(WalletAccount.from(anthropic) == nil)
    }

    @Test("Poller populates accountID, displayName, and OpenRouter period usage for named keys")
    func pollerPopulatesMultiKeyFields() async throws {
        let accountA = try #require(
            WalletAccount.from(NamedAPIKey(id: "or-workers", provider: .openrouter, label: "OpenRouter · Workers"))
        )
        let accountB = WalletAccount(
            provider: .openrouter,
            balanceURL: WalletEndpoints.openRouterKey,
            accountID: "or-main",
            displayName: nil,
            credentialAccount: "or-main"
        )
        let bodyA = Self.openRouterBody(
            label: "Ignored",
            usage: 2,
            periods: PeriodUsage(daily: 0.5, weekly: 1, monthly: 2),
            limit: 10
        )
        let bodyB = Self.openRouterBody(
            label: "OpenRouter · Main",
            usage: 3,
            periods: PeriodUsage(daily: 0.25, weekly: 1.5, monthly: 3),
            limit: 20
        )
        let transport = AuthRoutingTransport(byAuthorization: [
            "Bearer sk-workers": [.response(statusCode: 200, body: bodyA)],
            "Bearer sk-main": [.response(statusCode: 200, body: bodyB)],
        ])
        let poller = WalletPoller(
            configuration: WalletConfiguration(accounts: [accountA, accountB], pollInterval: 10),
            keys: AccountKeys(byAccount: ["or-workers": "sk-workers", "or-main": "sk-main"]),
            transport: transport,
            scheduler: ScriptedScheduler(date: Self.pollDate, stopAfterSleeps: 1)
        )

        var balancesByID: [String: AccountBalance] = [:]
        for await update in poller.updates() {
            if case .loaded(let balance) = update { balancesByID[balance.id] = balance }
        }

        let rowA = try #require(balancesByID["or-workers"])
        #expect(rowA.displayName == "OpenRouter · Workers")
        #expect(rowA.amountUSD == 8.0)
        #expect(rowA.usageDailyUSD == 0.5)
        #expect(rowA.usageWeeklyUSD == 1.0)
        #expect(rowA.usageMonthlyUSD == 2.0)

        let rowB = try #require(balancesByID["or-main"])
        #expect(rowB.displayName == "OpenRouter · Main")
        #expect(rowB.amountUSD == 17.0)
        #expect(rowB.usageDailyUSD == 0.25)
    }

    @Test("Two keys for the same provider track backoff independently")
    func twoKeysForSameProviderTrackBackoffIndependently() async {
        let failingAccount = WalletAccount(
            provider: .openrouter,
            balanceURL: WalletEndpoints.openRouterKey,
            accountID: "or-failing",
            displayName: "Failing",
            credentialAccount: "or-failing"
        )
        let healthyAccount = WalletAccount(
            provider: .openrouter,
            balanceURL: WalletEndpoints.openRouterKey,
            accountID: "or-healthy",
            displayName: "Healthy",
            credentialAccount: "or-healthy"
        )

        let transport = AuthRoutingTransport(byAuthorization: [
            "Bearer sk-bad": [.response(statusCode: 500, body: WalletFixtures.unauthorized)],
            "Bearer sk-good": [.response(statusCode: 200, body: WalletFixtures.openRouterKey)],
        ])
        let keys = AccountKeys(byAccount: ["or-failing": "sk-bad", "or-healthy": "sk-good"])
        let scheduler = IndependentScheduler(date: Self.pollDate)
        let poller = WalletPoller(
            configuration: WalletConfiguration(accounts: [failingAccount, healthyAccount], pollInterval: 10),
            keys: keys,
            transport: transport,
            scheduler: scheduler
        )

        var failuresSeen = 0
        var successesSeen = 0
        for await update in poller.updates() {
            if case .loaded(let balance) = update {
                if balance.accountID == "or-failing" {
                    failuresSeen += 1
                    #expect(balance.unavailableReason != nil)
                } else if balance.accountID == "or-healthy" {
                    successesSeen += 1
                    #expect(balance.amountUSD == 8.50)
                }
            }
        }

        let delays = await scheduler.recordedDelays
        #expect(failuresSeen >= 2)
        #expect(successesSeen >= 2)
        #expect(delays.contains(20))
        #expect(delays.filter { $0 == 10 }.count >= 2)
    }

    @Test("SHA-256 fingerprint is deterministic, 16 hex chars, and never exposes the raw key")
    func sha256FingerprintIsDeterministic() {
        let rawKey = "sk-or-v1-super-secret-value-12345"
        let first = KeychainWalletKeys.fingerprint(forKey: rawKey)
        let second = KeychainWalletKeys.fingerprint(forKey: rawKey)
        let other = KeychainWalletKeys.fingerprint(forKey: "sk-or-v1-different-value-67890")

        let expected = SHA256.hash(data: Data(rawKey.utf8)).prefix(8)
            .map { String(format: "%02x", $0) }.joined()
        let expectedOther = SHA256.hash(data: Data("sk-or-v1-different-value-67890".utf8)).prefix(8)
            .map { String(format: "%02x", $0) }.joined()

        #expect(first == expected)
        #expect(other == expectedOther)
        #expect(first == second)
        #expect(first.count == 16)
        #expect(first != other)
        #expect(first.allSatisfy { $0.isHexDigit })
        #expect(!first.contains("sk-or"))
    }

    private struct PeriodUsage {
        let daily: Double
        let weekly: Double
        let monthly: Double
    }

    private static func openRouterBody(
        label: String,
        usage: Double,
        periods: PeriodUsage,
        limit: Double
    ) -> String {
        """
        {"data":{"label":"\(label)","usage":\(usage),\
        "usage_daily":\(periods.daily),"usage_weekly":\(periods.weekly),\
        "usage_monthly":\(periods.monthly),"limit":\(limit)}}
        """
    }
}
