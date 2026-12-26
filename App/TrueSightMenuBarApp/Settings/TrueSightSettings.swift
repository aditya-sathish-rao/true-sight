import Foundation
import Observation
import TrueSightCore
import TrueSightIngestTailer
import TrueSightStateStore

enum DashboardAppearance: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    case liquidGlass = "Liquid Glass"

    var isAvailable: Bool {
        if #available(macOS 26, *) { return true }
        return self != .liquidGlass
    }
}

/// The user's settings, stored in `UserDefaults` and read by the app at launch.
///
/// Thresholds and notification opt-ins are read on every notification decision, so toggling one
/// takes effect at once. The stall threshold reaches the state store through its pricing table,
/// which is built once at launch, so a changed stall threshold applies when True Sight next starts.
@MainActor
@Observable
final class TrueSightSettings {
    static let defaultLowBalanceUSD = TrueSightThresholds.lowBalanceUSD
    static let defaultEmptyBalanceUSD = TrueSightThresholds.emptyBalanceUSD
    static let minimumStallSeconds: TimeInterval = 30
    static let maximumStallSeconds: TimeInterval = 3600

    private enum Key {
        static let appearance = "dashboardAppearance"
        static let stallOverrides = "stallThresholdOverrides"
        static let stallTimeSensitive = "notifyStallTimeSensitive"
        static let completionPassive = "notifyCompletionPassive"
        static let lowBalance = "lowBalanceThreshold"
        static let emptyBalance = "emptyBalanceThreshold"
        static let shortcut = "globalShortcut"
        static let mutedAgents = "mutedAgentIDs"
        static let quotaWindows = "billingQuotaWindows"
        static let bindings = "billingBindings"
        static let apiCredentials = "namedAPIKeys"
        static let disabledSources = "disabledSourceIDs"
    }

    private let defaults: UserDefaults
    private var hasLoaded = false

    var dashboardAppearance: DashboardAppearance {
        didSet { defaults.set(dashboardAppearance.rawValue, forKey: Key.appearance) }
    }
    var stallOverrides: [String: TimeInterval] {
        didSet { persist(stallOverrides, forKey: Key.stallOverrides) }
    }
    var notifyStallTimeSensitive: Bool {
        didSet { defaults.set(notifyStallTimeSensitive, forKey: Key.stallTimeSensitive) }
    }
    var notifyCompletionPassive: Bool {
        didSet { defaults.set(notifyCompletionPassive, forKey: Key.completionPassive) }
    }
    var lowBalanceThreshold: Double {
        didSet { defaults.set(lowBalanceThreshold, forKey: Key.lowBalance) }
    }
    var emptyBalanceThreshold: Double {
        didSet { defaults.set(emptyBalanceThreshold, forKey: Key.emptyBalance) }
    }
    var shortcut: GlobalShortcut? {
        didSet {
            persist(shortcut, forKey: Key.shortcut)
            onShortcutChanged?()
        }
    }
    var mutedAgentIDs: Set<String> {
        didSet { defaults.set(Array(mutedAgentIDs).sorted(), forKey: Key.mutedAgents) }
    }
    var disabledSourceIDs: Set<String> {
        didSet { defaults.set(Array(disabledSourceIDs).sorted(), forKey: Key.disabledSources) }
    }
    /// A subscription account and the window it reports instead of a balance, keyed by account id.
    var quotaWindows: [String: QuotaWindow] {
        didSet {
            persist(quotaWindows.isEmpty ? nil : quotaWindows, forKey: Key.quotaWindows)
            onBillingChanged?()
        }
    }
    /// The user's explicit statement that a harness and model belong to one account.
    var bindings: [BillingBinding] {
        didSet {
            persist(bindings.isEmpty ? nil : bindings, forKey: Key.bindings)
            onBillingChanged?()
        }
    }
    /// Named API keys stored in the macOS Keychain, referenced here only by metadata and fingerprint.
    var namedAPIKeys: [NamedAPIKey] {
        didSet {
            persist(namedAPIKeys.isEmpty ? nil : namedAPIKeys, forKey: Key.apiCredentials)
            onAPIKeysChanged?()
        }
    }

    /// Set by the app model so recording a shortcut re-registers it immediately.
    var onShortcutChanged: (() -> Void)?
    /// Set by the app model so a billing change re-resolves the sessions already on screen.
    var onBillingChanged: (() -> Void)?
    /// Set by callers that observe changes to named API key metadata.
    var onAPIKeysChanged: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedAppearance = defaults.string(forKey: Key.appearance).flatMap(DashboardAppearance.init(rawValue:))
        dashboardAppearance = savedAppearance ?? .system
        stallOverrides = Self.decode([String: TimeInterval].self, from: defaults, key: Key.stallOverrides) ?? [:]
        notifyStallTimeSensitive = defaults.bool(forKey: Key.stallTimeSensitive)
        notifyCompletionPassive = defaults.bool(forKey: Key.completionPassive)
        lowBalanceThreshold = defaults.object(forKey: Key.lowBalance) as? Double ?? Self.defaultLowBalanceUSD
        emptyBalanceThreshold = defaults.object(forKey: Key.emptyBalance) as? Double ?? Self.defaultEmptyBalanceUSD
        shortcut = Self.decode(GlobalShortcut.self, from: defaults, key: Key.shortcut)
        mutedAgentIDs = Set(defaults.stringArray(forKey: Key.mutedAgents) ?? [])
        disabledSourceIDs = Set(defaults.stringArray(forKey: Key.disabledSources) ?? [])
        quotaWindows = Self.decode([String: QuotaWindow].self, from: defaults, key: Key.quotaWindows) ?? [:]
        bindings = Self.decode([BillingBinding].self, from: defaults, key: Key.bindings) ?? []
        namedAPIKeys = Self.decode([NamedAPIKey].self, from: defaults, key: Key.apiCredentials) ?? []
        hasLoaded = true
    }

    var balanceThresholds: BalanceThresholds {
        BalanceThresholds(
            lowUSD: max(lowBalanceThreshold, 0),
            emptyUSD: max(emptyBalanceThreshold, 0)
        )
    }

    var notificationOptions: NotificationOptions {
        NotificationOptions(
            mutedAgentIDs: mutedAgentIDs,
            stallTimeSensitive: notifyStallTimeSensitive,
            completionPassive: notifyCompletionPassive
        )
    }

    /// The accounts whose row comes from a window instead of a polled balance.
    var quotaAccountIDs: Set<String> { Set(quotaWindows.keys) }

    func quotaWindow(forAccount id: String) -> QuotaWindow? { quotaWindows[id] }

    func setQuotaWindow(_ window: QuotaWindow?, forAccount id: String) {
        if let window {
            quotaWindows[id] = window
        } else {
            quotaWindows[id] = nil
        }
    }

    func addBinding(harness: HarnessIdentity.Kind, modelPrefix: String, accountID: String) {
        let trimmed = modelPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return }
        let binding = BillingBinding(harness: harness, modelPrefix: trimmed, accountID: accountID)
        bindings.removeAll { $0.id == binding.id }
        bindings.append(binding)
    }

    func removeBinding(id: String) {
        bindings.removeAll { $0.id == id }
    }

    func addNamedAPIKey(_ key: NamedAPIKey) {
        namedAPIKeys.removeAll { $0.id == key.id }
        namedAPIKeys.append(key)
    }

    func removeNamedAPIKey(id: String) {
        namedAPIKeys.removeAll { $0.id == id }
    }

    /// The accounts, bindings and windows the state store resolves against.
    ///
    /// When a vendor subscription is configured it takes over that vendor's account, and the API
    /// account stays available as `<id>-api`. Both match the vendor's model prefixes, which is
    /// the case the user settles with a binding rather than have True Sight guess.
    func billingConfiguration() -> BillingConfiguration {
        var accounts = BillingAccount.standard
        var windows: [String: QuotaWindow] = [:]
        for accountID in Self.subscriptionAccountIDs {
            guard let window = quotaWindows[accountID],
                let baseAccount = BillingAccount.standard.first(where: { $0.id == accountID })
            else { continue }
            accounts.removeAll { $0.id == accountID }
            accounts.append(
                BillingAccount(
                    id: baseAccount.id,
                    family: baseAccount.family,
                    credentialRef: baseAccount.credentialRef,
                    authority: .quotaWindow,
                    modelPrefixes: baseAccount.modelPrefixes
                )
            )
            accounts.append(
                BillingAccount(
                    id: "\(baseAccount.id)-api",
                    family: baseAccount.family,
                    credentialRef: baseAccount.credentialRef,
                    authority: .harnessReported,
                    modelPrefixes: baseAccount.modelPrefixes
                )
            )
            windows[accountID] = window
        }
        for key in namedAPIKeys {
            let authority: CostSource = key.provider == .deepseek ? .balanceDerived : .providerReported
            accounts.append(
                BillingAccount(
                    id: key.id,
                    family: key.provider,
                    credentialRef: key.id,
                    authority: authority,
                    keyFingerprint: key.keyFingerprint,
                    displayName: key.label
                )
            )
        }
        let knownIDs = Set(accounts.map(\.id))
        return BillingConfiguration(
            accounts: accounts,
            bindings: bindings.filter { knownIDs.contains($0.accountID) },
            quotaWindows: windows
        )
    }

    private static let subscriptionAccountIDs = ["anthropic", "openai", "google"]

    func stallThreshold(for modelName: String) -> TimeInterval {
        if let override = stallOverrides[modelName] {
            return override
        }
        return TrueSightStateStore.defaultPricing.stallThresholdSeconds(forModel: modelName)
    }

    func setStallThreshold(_ seconds: TimeInterval?, for modelName: String) {
        guard let seconds else {
            stallOverrides[modelName] = nil
            return
        }
        let clamped = min(max(seconds, Self.minimumStallSeconds), Self.maximumStallSeconds)
        stallOverrides[modelName] = clamped
    }

    func toggleMuted(_ agentID: String) {
        if mutedAgentIDs.contains(agentID) {
            mutedAgentIDs.remove(agentID)
        } else {
            mutedAgentIDs.insert(agentID)
        }
    }

    func isSourceEnabled(_ kind: TranscriptSourceKind) -> Bool {
        !disabledSourceIDs.contains(kind.rawValue)
    }

    func setSourceEnabled(_ enabled: Bool, for kind: TranscriptSourceKind) {
        if enabled {
            disabledSourceIDs.remove(kind.rawValue)
        } else {
            disabledSourceIDs.insert(kind.rawValue)
        }
    }

    func detectedSources(fileManager: FileManager = .default) -> [DetectedSource] {
        let home = fileManager.homeDirectoryForCurrentUser.path
        return TranscriptSource.defaults.map { source in
            DetectedSource(
                kind: source.kind,
                displayName: source.kind.displayName,
                rootPath: Self.abbreviateHome(source.root.path, home: home),
                isDetected: fileManager.fileExists(atPath: source.root.path),
                isEnabled: isSourceEnabled(source.kind)
            )
        }
    }

    private static func abbreviateHome(_ path: String, home: String) -> String {
        guard path.hasPrefix(home) else { return path }
        let suffix = path.dropFirst(home.count)
        if suffix.isEmpty { return "~" }
        if suffix.hasPrefix("/") { return "~" + suffix }
        return path
    }

    private func persist<T: Encodable>(_ value: T?, forKey key: String) {
        guard hasLoaded else { return }
        guard let value else {
            defaults.removeObject(forKey: key)
            return
        }
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private static func decode<T: Decodable>(_ type: T.Type, from defaults: UserDefaults, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// Detection and preference state for one built-in transcript source.
struct DetectedSource: Identifiable, Sendable, Equatable {
    let kind: TranscriptSourceKind
    let displayName: String
    let rootPath: String
    let isDetected: Bool
    let isEnabled: Bool

    var id: String { kind.rawValue }
}

extension TranscriptSourceKind {
    var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .piAgent: "pi"
        case .opencode: "OpenCode"
        case .copilotCLI: "Copilot CLI"
        }
    }
}
