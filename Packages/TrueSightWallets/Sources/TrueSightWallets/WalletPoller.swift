import Foundation
import TrueSightCore

/// Polls every configured account on the wallet cadence and publishes one update per poll.
///
/// Accounts are polled concurrently, so a provider that fails or times out degrades only
/// its own row and never delays the others. Every poll publishes a full account record, which
/// carries either the amount that was fetched or the reason there is none, so a caller never has
/// to guess why a row is empty.
public struct WalletPoller: WalletPolling {
    private let configuration: WalletConfiguration
    private let keys: any WalletKeyProviding
    private let transport: any WalletTransport
    private let scheduler: any WalletScheduler

    public init(
        configuration: WalletConfiguration = WalletConfiguration(),
        keys: any WalletKeyProviding,
        transport: any WalletTransport = URLSessionWalletTransport(),
        scheduler: any WalletScheduler = SystemWalletScheduler()
    ) {
        self.configuration = configuration
        self.keys = keys
        self.transport = transport
        self.scheduler = scheduler
    }

    public func updates() -> AsyncStream<BalanceUpdate> {
        AsyncStream { continuation in
            let polling = Task {
                await withTaskGroup(of: Void.self) { group in
                    for account in configuration.accounts {
                        group.addTask {
                            await poll(account, publish: { continuation.yield($0) })
                        }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in polling.cancel() }
        }
    }

    private func poll(_ account: WalletAccount, publish: @escaping @Sendable (BalanceUpdate) -> Void) async {
        var failures = 0
        while !Task.isCancelled {
            let outcome = await read(account)
            publish(outcome.update)
            failures = outcome.succeeded ? 0 : failures + 1
            let delay =
                outcome.succeeded
                ? configuration.pollInterval
                : configuration.backoff.delay(afterFailures: failures)
            do {
                try await scheduler.sleep(for: delay)
            } catch {
                return
            }
        }
    }

    private struct Outcome {
        let update: BalanceUpdate
        let succeeded: Bool
    }

    private func read(_ account: WalletAccount) async -> Outcome {
        let polledAt = await scheduler.now()
        let provider = account.provider.rawValue

        // No endpoint means there is nothing to ask for. That is a design fact, not a failure.
        guard let url = account.balanceURL, let parser = Self.parser(for: account.provider) else {
            return Outcome(
                update: .unavailable(provider: provider, lastPolledAt: polledAt),
                succeeded: true
            )
        }

        let key: String
        switch resolveKey(for: account) {
        case .resolved(let resolved):
            key = resolved
        case .unavailable(let reason):
            return report(reason, account: account, polledAt: polledAt, succeeded: true)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = configuration.requestTimeout
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let response: WalletHTTPResponse
        do {
            response = try await transport.get(request)
        } catch {
            return report(.init(.unreachable), account: account, polledAt: polledAt, succeeded: false)
        }

        guard response.isSuccess else {
            let reason = BalanceUnavailableReason(
                Self.category(forStatus: response.statusCode),
                statusCode: response.statusCode
            )
            return report(reason, account: account, polledAt: polledAt, succeeded: false)
        }

        do {
            let balance = try parser.balance(from: response.body)
            return Outcome(
                update: Self.update(account: account, balance: balance, polledAt: polledAt),
                succeeded: true
            )
        } catch {
            let reason = BalanceUnavailableReason(.unexpectedResponse, statusCode: response.statusCode)
            return report(reason, account: account, polledAt: polledAt, succeeded: false)
        }
    }

    private enum KeyResolution {
        case resolved(String)
        case unavailable(BalanceUnavailableReason)
    }

    private func resolveKey(for account: WalletAccount) -> KeyResolution {
        if let credentialAccount = account.credentialAccount {
            switch keys.keyState(forAccount: credentialAccount) {
            case .unavailable:
                return .unavailable(BalanceUnavailableReason(.keyUnavailable))
            case .notConfigured:
                return .unavailable(BalanceUnavailableReason(.notConfigured))
            case .configured:
                guard let stored = keys.key(forAccount: credentialAccount) else {
                    return .unavailable(BalanceUnavailableReason(.notConfigured))
                }
                return .resolved(stored)
            }
        }
        do {
            guard let stored = try keys.apiKey(for: account.provider) else {
                return .unavailable(BalanceUnavailableReason(.notConfigured))
            }
            return .resolved(stored)
        } catch {
            return .unavailable(BalanceUnavailableReason(.keyUnavailable))
        }
    }

    /// A poll that ended without an amount. The record carries the reason so every surface, and
    /// the snapshot the widget reads, can say why instead of only that the balance is missing.
    private func report(
        _ reason: BalanceUnavailableReason,
        account: WalletAccount,
        polledAt: Date,
        succeeded: Bool
    ) -> Outcome {
        Outcome(
            update: .loaded(
                AccountBalance(
                    provider: account.provider.rawValue,
                    amountUSD: nil,
                    lastPolledAt: polledAt,
                    unavailableReason: reason,
                    accountID: account.accountID,
                    displayName: account.displayName
                )
            ),
            succeeded: succeeded
        )
    }

    /// Only a refused key is worth naming on its own; every other answer True Sight cannot use is an
    /// unexpected response, which the status code then identifies in the snapshot.
    private static func category(forStatus statusCode: Int) -> BalanceUnavailableReason.Category {
        statusCode == 401 || statusCode == 403 ? .keyRejected : .unexpectedResponse
    }

    private static func update(account: WalletAccount, balance: WalletBalance, polledAt: Date) -> BalanceUpdate {
        BalanceUpdate.loaded(
            AccountBalance(
                provider: account.provider.rawValue,
                amountUSD: balance.amountUSD,
                lastPolledAt: polledAt,
                kind: balance.kind,
                usageUSD: balance.usageUSD,
                accountID: account.accountID,
                displayName: account.displayName ?? balance.label,
                usageDailyUSD: balance.usageDailyUSD,
                usageWeeklyUSD: balance.usageWeeklyUSD,
                usageMonthlyUSD: balance.usageMonthlyUSD
            )
        )
    }

    private static func parser(for provider: Provider) -> (any BalanceResponseParsing)? {
        switch provider {
        case .deepseek: DeepSeekBalanceParser()
        case .openrouter: OpenRouterBalanceParser()
        case .anthropic, .openai, .google, .other: nil
        }
    }
}

/// Polls the configured accounts and can swap that set while running, so adding or removing a
/// named key changes the polled accounts without a relaunch.
public actor WalletPollerController: WalletPolling {
    nonisolated public let stream: AsyncStream<BalanceUpdate>
    private let continuation: AsyncStream<BalanceUpdate>.Continuation
    private let keys: any WalletKeyProviding
    private let transport: any WalletTransport
    private let scheduler: any WalletScheduler
    private var configuration: WalletConfiguration
    private var pollingTask: Task<Void, Never>?

    public init(
        configuration: WalletConfiguration = WalletConfiguration(),
        keys: any WalletKeyProviding,
        transport: any WalletTransport = URLSessionWalletTransport(),
        scheduler: any WalletScheduler = SystemWalletScheduler()
    ) {
        let (stream, continuation) = AsyncStream<BalanceUpdate>.makeStream()
        self.stream = stream
        self.continuation = continuation
        self.keys = keys
        self.transport = transport
        self.scheduler = scheduler
        self.configuration = configuration
        pollingTask = Self.start(
            configuration: configuration,
            keys: keys,
            transport: transport,
            scheduler: scheduler,
            continuation: continuation
        )
    }

    nonisolated public func updates() -> AsyncStream<BalanceUpdate> {
        stream
    }

    public func update(accounts: [WalletAccount]) {
        guard accounts != configuration.accounts else { return }
        configuration = WalletConfiguration(
            accounts: accounts,
            pollInterval: configuration.pollInterval,
            requestTimeout: configuration.requestTimeout,
            backoff: configuration.backoff
        )
        pollingTask?.cancel()
        pollingTask = Self.start(
            configuration: configuration,
            keys: keys,
            transport: transport,
            scheduler: scheduler,
            continuation: continuation
        )
    }

    public func stop() {
        pollingTask?.cancel()
        pollingTask = nil
        continuation.finish()
    }

    private static func start(
        configuration: WalletConfiguration,
        keys: any WalletKeyProviding,
        transport: any WalletTransport,
        scheduler: any WalletScheduler,
        continuation: AsyncStream<BalanceUpdate>.Continuation
    ) -> Task<Void, Never> {
        let poller = WalletPoller(
            configuration: configuration,
            keys: keys,
            transport: transport,
            scheduler: scheduler
        )
        return Task {
            for await update in poller.updates() {
                if Task.isCancelled { return }
                continuation.yield(update)
            }
        }
    }
}
