import AppKit
import Foundation
import Observation
import SurgeCore
import SurgeIngestProxy
import SurgeIngestTailer
import SurgeStateStore
import SurgeUI
import SurgeWallets

/// Owns the pipelines, the state store, the snapshot writer, the notifications and the panel.
///
/// The store is the only place the agent tree is mutated; this model observes its published tree
/// and turns it into what the app shows, writes and announces.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    let settings: SurgeSettings
    /// The one place the app reads and writes provider keys. Only the app target touches it.
    let keys: KeychainWalletKeys
    private(set) var storeModel: SurgeStoreModel
    private(set) var now: Date
    private(set) var isPaused = false
    private(set) var ledger: DailySpendLedger
    private(set) var tokenLedger: DailyTokenLedger
    private(set) var throughput = ThroughputTracker()
    /// The latest live Herdr pane list, kept in memory so rows can offer Open Session without
    /// running a process from a view body. A click resolves it again from the machine.
    var herdrPanes: [HerdrAgentPane] = []

    private let clock: @Sendable () -> Date
    private let tailer: TranscriptTailer
    private let proxy: ProxyServer
    private let wallets: WalletPollerController
    private var walletAccounts: [WalletAccount]
    private let store: SurgeStateStore
    private let catalogStore: ModelCatalogStore
    private let writer: SnapshotWriter
    private let notifications = NotificationCenterPoster()
    private let tailerGate: PausablePipeline<TailerEvent>
    private let proxyGate: PausablePipeline<ProxyEvent>
    private let walletGate: PausablePipeline<BalanceUpdate>
    private var planner = NotificationPlanner()
    private var observation: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    var panelControllerInstance: PanelController?

    private init(clock: @escaping @Sendable () -> Date = { Date() }) {
        self.clock = clock
        let startedAt = clock()
        now = startedAt

        let settings = SurgeSettings()
        self.settings = settings

        let keys = KeychainWalletKeys()
        self.keys = keys
        let enabledSources = TranscriptSource.defaults.filter { settings.isSourceEnabled($0.kind) }
        let tailer = TranscriptTailer(sources: enabledSources, clock: clock)
        let proxy = ProxyServer(clock: clock)
        // A subscription has no balance endpoint to poll. Its row comes from its window instead.
        let walletAccounts = Self.configuredWalletAccounts(for: settings)
        let wallets = WalletPollerController(
            configuration: WalletConfiguration(accounts: walletAccounts),
            keys: keys
        )
        let catalogStore = ModelCatalogStore(directory: SnapshotLocation.local().directory)
        let tailerGate = PausablePipeline(upstream: tailer.events())
        let proxyGate = PausablePipeline(upstream: proxy.events())
        let walletGate = PausablePipeline(upstream: wallets.updates())
        let pricing = PricingOverrides.applying(settings.stallOverrides, to: SurgeStateStore.defaultPricing)
        let store = SurgeStateStore(
            tailer: PausableSessionTailer(pipeline: tailerGate),
            proxy: PausableWorkerTraffic(pipeline: proxyGate),
            wallets: PausableWalletPolling(pipeline: walletGate),
            pricing: pricing,
            catalog: catalogStore.load(),
            balanceThresholds: settings.balanceThresholds,
            billing: settings.billingConfiguration(),
            clock: clock
        )

        self.tailer = tailer
        self.proxy = proxy
        self.wallets = wallets
        self.walletAccounts = walletAccounts
        self.tailerGate = tailerGate
        self.proxyGate = proxyGate
        self.walletGate = walletGate
        self.store = store
        self.catalogStore = catalogStore
        storeModel = SurgeStoreModel(store: store)
        writer = SnapshotWriter(clock: clock)
        ledger = DailySpendLedger(
            seed: SnapshotFileStore().read(),
            accounts: settings.billingConfiguration().accounts
        )
        tokenLedger = DailyTokenLedger.load(from: Self.tokenLedgerURL)
    }

    // MARK: - Reading

    var workspaces: [WorkspaceSession] {
        storeModel.workspaces.map(\.workspace)
    }

    var balances: [AccountBalance] {
        Self.visibleBalances(from: storeModel.balances)
    }

    var readout: MenuBarReadout {
        MenuBarReadout(
            orchestrators: storeModel.orchestratorCount,
            workers: storeModel.workerCount,
            spend: todaySpendFigure,
            attentionCount: storeModel.attentionCount
        )
    }

    var todaySpendUSD: Double {
        ledger.todayTotal(at: now)
    }

    /// Today's total with its label. The number is never shown without it.
    var todaySpendFigure: SpendFigure {
        ledger.todayFigure(at: now)
    }

    var todaySpendSource: CostSource {
        ledger.todaySource(at: now)
    }

    var todaySpendPoint: DailySpendPoint {
        ledger.todayPoint(at: now)
    }

    var dailySpend: [DailySpendPoint] {
        ledger.lastDays(DailySpendLedger.retentionDays, at: now)
    }

    var tokenSummary: TokenSummary {
        tokenLedger.summary(at: now)
    }

    var throughputSamples: [ThroughputSample] {
        throughput.samples
    }

    func tokensPerSecond(for agentID: String) -> Double? {
        throughput.rate(for: agentID)
    }

    func isMuted(_ agentID: String) -> Bool {
        settings.mutedAgentIDs.contains(agentID)
    }

    func toggleMute(_ agentID: String) {
        settings.toggleMuted(agentID)
    }

    // MARK: - Lifecycle

    func start() {
        guard observation == nil else { return }
        settings.onShortcutChanged = { [weak self] in
            self?.installShortcut()
        }
        settings.onBillingChanged = { [weak self] in
            self?.applyConfiguration()
        }
        settings.onAPIKeysChanged = { [weak self] in
            self?.applyConfiguration()
        }
        notifications.onOpenAgent = { [weak self] agentID in
            self?.openAgent(id: agentID)
        }
        installShortcut()

        observation = Task { [weak self] in
            guard let self else { return }
            let changes = await self.store.changes()
            for await tree in changes {
                await self.apply(tree)
            }
        }
        Task {
            await self.store.start()
            await self.proxy.start()
            await self.tailer.start()
        }
        startTicker()
        startModelCatalog()
        Task { await self.refreshHerdrPanes() }
        Task { await notifications.requestAuthorization() }
    }

    /// Hands the store, ledger and poller the changed accounts, bindings, windows or named keys so
    /// everything already on screen resolves against them at once instead of waiting for a relaunch.
    private func applyConfiguration() {
        let configuration = settings.billingConfiguration()
        let accounts = Self.configuredWalletAccounts(for: settings)
        let previousAccounts = walletAccounts
        walletAccounts = accounts
        ledger.updateAccounts(configuration.accounts)
        let removedIDs = Set(previousAccounts.map(\.id)).subtracting(Set(accounts.map(\.id)))
        Task { [store, wallets] in
            await store.updateBilling(configuration)
            await wallets.update(accounts: accounts)
            if removedIDs.isEmpty == false {
                await store.removeBalances(accountIDs: removedIDs)
            }
        }
    }

    /// Fetches the providers' own model lists, caches them and hands them to the store. A failed
    /// fetch leaves the cached numbers in place, so an offline launch never falls back to a
    /// frozen table that does not know the model.
    func refreshModelCatalog() async {
        let fetched = await ModelCatalogClient(keys: keys).fetch()
        guard fetched.isEmpty == false else { return }
        let merged = catalogStore.load().merging(fetched)
        catalogStore.save(merged)
        await store.updateCatalog(merged)
    }

    private func startModelCatalog() {
        Task { [weak self] in
            await self?.refreshModelCatalog()
        }
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(21_600))
                await self?.refreshModelCatalog()
            }
        }
    }

    /// Stops the store seeing new pipeline events without finishing any pipeline stream.
    func togglePause() async {
        isPaused.toggle()
        let paused = isPaused
        await tailerGate.setPaused(paused)
        await proxyGate.setPaused(paused)
        await walletGate.setPaused(paused)
        if !paused {
            now = clock()
        }
    }

    func surfaceOpened() {
        let writer = writer
        Task { await writer.noteSurfaceOpened() }
        Task { await self.refreshHerdrPanes() }
    }

    func recordHostStatus(_ status: AgentStatus, for agentID: String, at occurredAt: Date) async {
        await store.record(status, for: agentID, at: occurredAt)
    }

    // MARK: - Store updates

    private func apply(_ tree: StoreTree) async {
        storeModel.apply(tree)
        let now = clock()
        self.now = now
        ledger.record(workspaces: tree.workspaces, balances: tree.balances, at: now)
        recordTokenLedger(workspaces: tree.workspaces, at: now)
        throughput.record(workspaces: tree.workspaces, at: now)
        let alerts = planner.evaluate(
            agents: Self.alertStates(in: tree.workspaces),
            options: settings.notificationOptions,
            now: now
        )
        for alert in alerts {
            notifications.post(alert)
        }
        let snapshot = SurgeSnapshot(
            generatedAt: tree.generatedAt,
            workspaces: tree.workspaces,
            balances: Self.visibleBalances(from: tree.balances),
            dailySpend: ledger.lastDays(7, at: now)
        )
        await writer.submit(snapshot)
    }

    private func startTicker() {
        ticker = Task { [weak self] in
            var herdrTick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                guard !self.isPaused else { continue }
                await self.store.refresh()
                self.now = self.clock()
                self.throughput.record(workspaces: self.workspaces, at: self.now)
                herdrTick += 1
                if herdrTick >= 3 {
                    herdrTick = 0
                    await self.refreshHerdrPanes()
                }
            }
        }
    }

    private func installShortcut() {
        GlobalHotKey.shared.register(settings.shortcut) { [weak self] in
            self?.togglePanel()
        }
    }
}

extension AppModel {
    private static func configuredWalletAccounts(for settings: SurgeSettings) -> [WalletAccount] {
        let standardAccounts = WalletAccount.standard.filter {
            !settings.quotaAccountIDs.contains($0.provider.rawValue)
        }
        let namedAccounts = settings.namedAPIKeys.compactMap(WalletAccount.from)
        return standardAccounts + namedAccounts
    }

    private static var tokenLedgerURL: URL {
        SnapshotLocation.local().directory.appending(
            path: "token-ledger.json",
            directoryHint: .notDirectory
        )
    }

    private func recordTokenLedger(workspaces: [WorkspaceSession], at now: Date) {
        let previous = tokenLedger
        tokenLedger.record(workspaces: workspaces, at: now)
        if tokenLedger != previous {
            try? tokenLedger.save(to: Self.tokenLedgerURL)
        }
    }

    private static func alertStates(in workspaces: [WorkspaceSession]) -> [AgentAlertState] {
        workspaces.flatMap { workspace in
            ([workspace.orchestrator] + workspace.workers).map { agent in
                AgentAlertState(
                    id: agent.id,
                    modelName: AgentRowPresentation.displayName(forModel: agent.modelName),
                    workspaceName: workspace.name,
                    status: agent.status
                )
            }
        }
    }

    private static func visibleBalances(from balances: [AccountBalance]) -> [AccountBalance] {
        balances.filter { balance in
            if balance.quotaWindow != nil {
                return true
            }
            guard balance.unavailableReason?.category != .notConfigured else {
                return false
            }
            return balance.amountUSD != nil
                || balance.usageUSD != nil
                || balance.unavailableReason != nil
        }
    }
}
