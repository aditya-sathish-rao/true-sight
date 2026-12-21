import Foundation

/// Which harness ran an agent, and how its records reached True Sight.
///
/// The harness is the program that runs the agent: Claude Code, pi, Codex, opencode, or anything
/// that reaches True Sight through the proxy. It is deliberately separate from the account that pays:
/// Claude Code can be billed by Anthropic, by OpenRouter, or by a subscription.
public struct HarnessIdentity: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable, Equatable, CaseIterable {
        case claudeCode = "claude-code"
        case piAgent = "pi"
        case codex
        case antigravity
        case opencode
        case copilotCLI = "copilot-cli"
        case generic

        public var name: String {
            switch self {
            case .claudeCode: "Claude Code"
            case .piAgent: "pi"
            case .codex: "Codex"
            case .antigravity: "Antigravity"
            case .opencode: "OpenCode"
            case .copilotCLI: "Copilot CLI"
            case .generic: "Unidentified harness"
            }
        }
    }

    public enum Transport: String, Codable, Sendable, Equatable {
        /// Appended JSON lines read from disk.
        case jsonl
        /// A SQLite database read from disk.
        case sqlite
        /// OpenTelemetry records.
        case otlp
        /// Requests forwarded through True Sight's local proxy.
        case proxy
    }

    public let kind: Kind
    public let version: String?
    public let sessionID: String
    public let transport: Transport

    public init(kind: Kind, version: String? = nil, sessionID: String, transport: Transport) {
        self.kind = kind
        self.version = version
        self.sessionID = sessionID
        self.transport = transport
    }
}

/// An account that can pay for a harness's work.
///
/// `credentialRef` names where the credential lives, usually the Keychain account, and is never
/// the credential itself. `authority` is the figure this account can supply, so the cost label and
/// the account stay the same concept everywhere.
///
/// `modelPrefixes` is what an unattributed model is matched against. It is a table, not a guess:
/// when more than one account matches, True Sight stops and reports the harness's own figure instead of
/// picking one.
public struct BillingAccount: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: String
    public let family: Provider
    public let credentialRef: String
    public let authority: CostSource
    public let modelPrefixes: [String]
    /// SHA-256 hex prefix of the API key that identifies this account in proxy requests.
    public let keyFingerprint: String?
    /// The user's label for a named account, when it has one.
    public let displayName: String?

    public init(
        id: String,
        family: Provider,
        credentialRef: String,
        authority: CostSource,
        modelPrefixes: [String] = [],
        keyFingerprint: String? = nil,
        displayName: String? = nil
    ) {
        self.id = id
        self.family = family
        self.credentialRef = credentialRef
        self.authority = authority
        self.modelPrefixes = modelPrefixes
        self.keyFingerprint = keyFingerprint
        self.displayName = displayName
    }

    public var name: String { displayName ?? family.name }

    /// True when this account could pay for the model. Case-insensitive, prefix only.
    public func matches(modelName: String) -> Bool {
        let model = modelName.lowercased()
        return modelPrefixes.contains { prefix in
            let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return trimmed.isEmpty == false && model.hasPrefix(trimmed)
        }
    }

    /// The five provider accounts True Sight knows without any user configuration.
    ///
    /// OpenRouter claims a model only when the id names it or names a vendor it serves. Those
    /// vendor ids are exactly where an account cannot be guessed: `deepseek/deepseek-chat` could be
    /// billed by DeepSeek or by OpenRouter, so it stays ambiguous until the user binds it.
    public static let standard: [BillingAccount] = [
        BillingAccount(
            id: "anthropic",
            family: .anthropic,
            credentialRef: "anthropic",
            authority: .harnessReported,
            modelPrefixes: ["claude"]
        ),
        BillingAccount(
            id: "deepseek",
            family: .deepseek,
            credentialRef: "deepseek",
            authority: .balanceDerived,
            modelPrefixes: ["deepseek"]
        ),
        BillingAccount(
            id: "openrouter",
            family: .openrouter,
            credentialRef: "openrouter",
            authority: .providerReported,
            modelPrefixes: [
                "openrouter/",
                "anthropic/",
                "deepseek/",
                "google/",
                "meta-llama/",
                "mistralai/",
                "openai/",
                "qwen/",
                "x-ai/",
            ]
        ),
        BillingAccount(
            id: "openai",
            family: .openai,
            credentialRef: "openai",
            authority: .harnessReported,
            modelPrefixes: ["gpt", "o1", "o3", "o4", "codex"]
        ),
        BillingAccount(
            id: "google",
            family: .google,
            credentialRef: "google",
            authority: .harnessReported,
            modelPrefixes: ["gemini"]
        ),
    ]
}

/// A user's explicit statement that one harness and model belong to one account.
public struct BillingBinding: Identifiable, Codable, Sendable, Equatable {
    public let harness: HarnessIdentity.Kind
    public let modelPrefix: String
    public let accountID: String

    public init(harness: HarnessIdentity.Kind, modelPrefix: String, accountID: String) {
        self.harness = harness
        self.modelPrefix = modelPrefix
        self.accountID = accountID
    }

    public var id: String { "\(harness.rawValue):\(modelPrefix)" }

    public func matches(harness kind: HarnessIdentity.Kind, modelName: String) -> Bool {
        guard harness == kind else { return false }
        let prefix = modelPrefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard prefix.isEmpty == false else { return false }
        return modelName.lowercased().hasPrefix(prefix)
    }
}

/// Which account, if any, pays for a session tree, and why.
public enum BillingAttribution: Sendable, Equatable {
    public enum Basis: String, Sendable, Equatable {
        /// The user bound this harness and model to the account.
        case binding
        /// Exactly one account matched the model.
        case modelPrefix
        /// The request carried the key fingerprint this account owns.
        case keyFingerprint
    }

    case account(BillingAccount, basis: Basis)
    /// Several accounts could pay for this model. None of them is guessed.
    case ambiguous(accountIDs: [String])
    /// No account matched.
    case none

    public var account: BillingAccount? {
        guard case .account(let account, _) = self else { return nil }
        return account
    }

    public var isAmbiguous: Bool {
        if case .ambiguous = self { return true }
        return false
    }
}

/// Where accounts, bindings and quota windows come from. The app builds it from Settings; the
/// state store only resolves against it.
public struct BillingConfiguration: Sendable, Equatable {
    public let accounts: [BillingAccount]
    public let bindings: [BillingBinding]
    /// Account id to the window it reports instead of a balance.
    public let quotaWindows: [String: QuotaWindow]

    public init(
        accounts: [BillingAccount] = BillingAccount.standard,
        bindings: [BillingBinding] = [],
        quotaWindows: [String: QuotaWindow] = [:]
    ) {
        self.accounts = accounts
        self.bindings = bindings
        self.quotaWindows = quotaWindows
    }

    public static let standard = BillingConfiguration()

    public func account(withID id: String) -> BillingAccount? {
        accounts.first { $0.id == id }
    }

    public func accounts(forKeyFingerprint fingerprint: String) -> [BillingAccount] {
        let normalized = fingerprint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.isEmpty == false else { return [] }
        return accounts.filter { $0.keyFingerprint?.lowercased() == normalized }
    }

    /// The window an account reports, or nil when none is configured. A missing window is never
    /// filled in with a default, because a budget True Sight invented would look like a real one.
    public func quotaWindow(forAccount id: String) -> QuotaWindow? {
        guard let account = account(withID: id), account.authority == .quotaWindow else { return nil }
        return quotaWindows[id]
    }

    /// Every account that reports a window instead of a balance.
    public var quotaAccounts: [BillingAccount] {
        accounts.filter { $0.authority == .quotaWindow }
    }
}

/// Decides which account pays, and which figure is booked, in one place.
public enum BillingResolver {
    /// The user's binding first, then exactly one account matching the model, then nothing.
    ///
    /// Two matching accounts is never resolved by picking one of them. The caller books the
    /// harness's own figure instead, or a local estimate, and says so on screen.
    public static func attribution(
        keyFingerprint: String?,
        configuration: BillingConfiguration
    ) -> BillingAttribution? {
        guard let keyFingerprint else { return nil }
        let matches = configuration.accounts(forKeyFingerprint: keyFingerprint)
        switch matches.count {
        case 0: return nil
        case 1: return .account(matches[0], basis: .keyFingerprint)
        default: return .ambiguous(accountIDs: matches.map(\.id).sorted())
        }
    }

    public static func attribution(
        harness: HarnessIdentity.Kind,
        modelName: String,
        configuration: BillingConfiguration
    ) -> BillingAttribution {
        let bindings = configuration.bindings
            .filter { $0.matches(harness: harness, modelName: modelName) }
            .sorted { $0.modelPrefix.count > $1.modelPrefix.count }
        for binding in bindings {
            if let account = configuration.account(withID: binding.accountID) {
                return .account(account, basis: .binding)
            }
        }

        let matches = configuration.accounts.filter { $0.matches(modelName: modelName) }
        switch matches.count {
        case 0: return .none
        case 1: return .account(matches[0], basis: .modelPrefix)
        default: return .ambiguous(accountIDs: matches.map(\.id).sorted())
        }
    }

    /// The strongest figure a turn can be booked from.
    ///
    /// A provider's own bill outranks everything, including the harness figure. That matters on a
    /// router binding: Claude Code's `totalCostUSD` is computed at Anthropic list prices, so when
    /// the session is explicitly bound to OpenRouter the provider-reported cost is the real one.
    ///
    /// A subscription account has no per-token bill, so its figures are window bookkeeping and are
    /// labelled with the window rather than as a provider charge.
    public static func book(_ figures: TurnFigures, attribution: BillingAttribution) -> SpendFigure? {
        if let provider = figures.providerReportedUSD {
            return SpendFigure(amountUSD: provider, source: .providerReported)
        }
        if let account = attribution.account, account.authority == .quotaWindow {
            if let harness = figures.harnessReportedUSD {
                return SpendFigure(amountUSD: harness, source: .quotaWindow)
            }
            if let estimate = figures.estimateUSD {
                return SpendFigure(amountUSD: estimate, source: .quotaWindow)
            }
            return nil
        }
        if let harness = figures.harnessReportedUSD {
            return SpendFigure(amountUSD: harness, source: .harnessReported)
        }
        if let estimate = figures.estimateUSD {
            return SpendFigure(amountUSD: estimate, source: .estimated)
        }
        return nil
    }
}
