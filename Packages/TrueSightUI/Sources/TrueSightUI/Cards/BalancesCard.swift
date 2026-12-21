import SwiftUI
import TrueSightCore

/// One account row's text. Balances are never summed across providers.
public struct BalancePresentation: Sendable, Equatable {
    public let provider: Provider
    public let providerName: String
    public let amountText: String
    /// Provider usage shown beside the amount, when the provider reports one.
    public let usageText: String?
    public let level: BalanceLevel?
    public let isUnavailable: Bool
    /// Why the balance is missing, in plain English. Nil when having no amount is expected, such
    /// as a provider that exposes no balance endpoint.
    public let reasonText: String?
    /// The burn and reset line a subscription window shows instead of a balance.
    public let quotaText: String?
    /// Daily, weekly, and monthly usage breakdown when reported by the provider.
    public let usageBreakdownText: String?
    /// How much of the window has been used. Nil for a wallet.
    public let quotaFraction: Double?
    public let accessibilityLabel: String

    public init(balance: AccountBalance, now: Date = Date()) {
        provider = balance.providerKind
        if let window = balance.quotaWindow {
            let quota = Self.quota(window, now: now)
            providerName = window.window.title
            amountText = quota.amountText
            quotaText = quota.detail
            quotaFraction = window.fractionUsed
            level = quota.level
            isUnavailable = false
            usageText = nil
            usageBreakdownText = nil
            reasonText = nil
            accessibilityLabel = quota.accessibilityLabel
            return
        }
        providerName = balance.displayName ?? balance.providerKind.name
        isUnavailable = !balance.isAvailable
        usageText = balance.usageUSD.map { "used \(TrueSightFormatting.cost($0))" }
        usageBreakdownText = Self.usageBreakdown(for: balance)
        quotaText = nil
        quotaFraction = nil

        guard let amount = balance.amountUSD else {
            level = nil
            reasonText = balance.unavailableReason?.text
            amountText =
                balance.kind == .keyLimit && balance.unavailableReason == nil
                ? "No key limit"
                : "Balance unavailable"
            accessibilityLabel = Self.unavailableAccessibility(for: balance)
            return
        }

        reasonText = nil
        let level = TrueSightThresholds.balanceLevel(forUSD: amount)
        self.level = level
        amountText =
            balance.kind == .keyLimit ? "\(TrueSightFormatting.cost(amount)) key cap" : TrueSightFormatting.cost(amount)
        accessibilityLabel = Self.amountAccessibility(for: balance, level: level)
    }

    private struct QuotaText {
        let amountText: String
        let detail: String
        let level: BalanceLevel
        let accessibilityLabel: String
    }

    private static func quota(_ window: QuotaWindowState, now: Date) -> QuotaText {
        let remaining = window.remainingSeconds(at: now)
        let reset =
            remaining <= 0
            ? "resets now" : "resets in \(TrueSightFormatting.duration(since: now, now: window.resetsAt))"
        // Headroom is what runs out, so the balance thresholds applied to it keep Low and Empty
        // meaning the same thing as on a wallet.
        let level: BalanceLevel =
            window.isOverWindow ? .empty : (window.percentUsed >= 80 ? .low : .normal)
        let amount =
            "\(TrueSightFormatting.cost(window.usedUSD)) of \(TrueSightFormatting.cost(window.window.limitUSD))"
        let percent = "\(window.percentUsed)% used · \(reset)"
        let spoken =
            "\(window.window.title), quota window, \(amount) used, "
            + "\(window.percentUsed) percent of the window, \(reset)"
        return QuotaText(amountText: amount, detail: percent, level: level, accessibilityLabel: spoken)
    }

    private static func usageBreakdown(for balance: AccountBalance) -> String? {
        let parts: [String] = [
            balance.usageDailyUSD.map { "\(TrueSightFormatting.cost($0)) today" },
            balance.usageWeeklyUSD.map { "\(TrueSightFormatting.cost($0)) wk" },
            balance.usageMonthlyUSD.map { "\(TrueSightFormatting.cost($0)) mo" },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func usageBreakdownAccessibility(for balance: AccountBalance) -> String? {
        let parts: [String] = [
            balance.usageDailyUSD.map { "\(TrueSightFormatting.cost($0)) today" },
            balance.usageWeeklyUSD.map { "\(TrueSightFormatting.cost($0)) this week" },
            balance.usageMonthlyUSD.map { "\(TrueSightFormatting.cost($0)) this month" },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private static func unavailableAccessibility(for balance: AccountBalance) -> String {
        let name = balance.displayName ?? balance.providerKind.name
        let breakdown = usageBreakdownAccessibility(for: balance)
        if balance.kind == .keyLimit, let reason = balance.unavailableReason {
            return "\(name), balance unavailable. \(reason.text)."
        }
        if balance.kind == .keyLimit, balance.unavailableReason == nil {
            return keyLimitAccessibility(name, usage: balance.usageUSD, breakdown: breakdown)
        }
        guard let reason = balance.unavailableReason else { return "\(name), balance unavailable" }
        return "\(name), balance unavailable. \(reason.text)."
    }

    private static func amountAccessibility(for balance: AccountBalance, level: BalanceLevel) -> String {
        let name = balance.displayName ?? balance.providerKind.name
        let amount = TrueSightFormatting.cost(balance.amountUSD ?? 0)
        let word = balance.kind == .keyLimit ? "key cap" : "balance"
        let usage = balance.usageUSD.map { ", used \(TrueSightFormatting.cost($0))" } ?? ""
        let breakdown = usageBreakdownAccessibility(for: balance).map { ", \($0)" } ?? ""
        switch level {
        case .normal: return "\(name), \(word) \(amount)\(usage)\(breakdown)"
        case .low: return "\(name), \(word) \(amount), low\(usage)\(breakdown)"
        case .empty: return "\(name), \(word) \(amount), empty\(usage)\(breakdown)"
        }
    }

    private static func keyLimitAccessibility(
        _ providerName: String,
        usage: Double?,
        breakdown: String?
    ) -> String {
        let usagePart = usage.map { ", used \(TrueSightFormatting.cost($0))" } ?? ""
        let breakdownPart = breakdown.map { ", \($0)" } ?? ""
        return "\(providerName), no key limit set\(usagePart)\(breakdownPart)"
    }

    /// The word that appears beside a low or empty account, and only then.
    public var qualifier: String? {
        switch level {
        case .low: "Low"
        case .empty: quotaFraction == nil ? "Empty" : "At limit"
        case .normal, nil: nil
        }
    }

    public var qualifierColor: Color? { qualifierColor(for: .dark) }

    public func qualifierColor(for scheme: ColorScheme) -> Color? {
        switch level {
        case .low: TrueSightColors.caution(for: scheme)
        case .empty: TrueSightColors.alert(for: scheme)
        case .normal, nil: nil
        }
    }

    /// Section title for a balances card: "Plans" when every row is a subscription window,
    /// "Plans & balances" when mixed, and "Account balances" when none are.
    public static func sectionTitle(for balances: [AccountBalance]) -> String {
        let hasPlans = balances.contains { $0.quotaWindow != nil }
        let hasAccounts = balances.contains { $0.quotaWindow == nil }
        switch (hasPlans, hasAccounts) {
        case (true, true): return "Plans & balances"
        case (true, false): return "Plans"
        case (false, _): return "Account balances"
        }
    }
}

/// The freshness caption under the balances. Only one clock matters, the wallet poll.
public enum BalanceFreshness {
    public static func caption(lastPolledAt: Date?, now: Date) -> String {
        guard let lastPolledAt else { return "// not polled yet" }
        return "// updated \(TrueSightFormatting.duration(since: lastPolledAt, now: now)) ago"
    }

    public static func lastPolledAt(in balances: [AccountBalance]) -> Date? {
        balances.map(\.lastPolledAt).max()
    }
}

/// One row per provider account or subscription plan, with a monospace caption saying how fresh
/// the data is. Renders nothing when `balances` is empty.
public struct BalancesCard: View {
    private let balances: [AccountBalance]
    private let now: Date
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast {
        TrueSightAccessibility.contrast(appearance, system: systemContrast)
    }

    public init(balances: [AccountBalance], now: Date) {
        self.balances = balances
        self.now = now
    }

    public var body: some View {
        if !balances.isEmpty {
            TrueSightCard {
                VStack(alignment: .leading, spacing: TrueSightSpacing.space2) {
                    TrueSightSectionLabel(BalancePresentation.sectionTitle(for: balances))
                    ForEach(balances) { balance in
                        row(BalancePresentation(balance: balance, now: now))
                    }
                    caption
                }
            }
        }
    }

    private func row(_ presentation: BalancePresentation) -> some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
            HStack(spacing: TrueSightSpacing.space1) {
                BrandIcon(brand: BrandKind.resolve(modelName: "", provider: presentation.provider), size: 12)
                rowDetails(presentation)
                Spacer(minLength: TrueSightSpacing.space2)
                if let usageText = presentation.usageText {
                    Text(usageText)
                        .font(TrueSightUIFont.balanceCaption)
                        .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
                        .monospacedDigit()
                }
                Text(presentation.amountText)
                    .font(TrueSightUIFont.balanceAmount)
                    .foregroundStyle(
                        presentation.isUnavailable
                            ? TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel)
                            : TrueSightInk.primary(for: colorScheme)
                    )
                    .monospacedDigit()
            }
            if let usageBreakdownText = presentation.usageBreakdownText {
                Text(usageBreakdownText)
                    .font(TrueSightUIFont.balanceCaption)
                    .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
                    .monospacedDigit()
                    .padding(.leading, BrandIcon.defaultSize + TrueSightSpacing.space1)
            }
            if let fraction = presentation.quotaFraction {
                quotaBar(fraction: fraction, presentation: presentation)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
    }

    private func rowDetails(_ presentation: BalancePresentation) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: TrueSightSpacing.space1) {
                Text(presentation.providerName)
                    .font(TrueSightUIFont.balanceName)
                    .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                if let qualifier = presentation.qualifier {
                    Text(qualifier)
                        .font(TrueSightUIFont.balanceQualifier)
                        .foregroundStyle(
                            presentation.qualifierColor(for: colorScheme)
                                ?? TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel)
                        )
                }
            }
            if let reasonText = presentation.reasonText {
                Text(reasonText)
                    .font(TrueSightUIFont.balanceReason)
                    .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
            }
            if let quotaText = presentation.quotaText {
                Text(quotaText)
                    .font(TrueSightUIFont.balanceReason)
                    .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                    .monospacedDigit()
            }
        }
    }

    private func quotaBar(fraction: Double, presentation: BalancePresentation) -> some View {
        let clamped = min(max(fraction, 0), 1)
        let fillColor = presentation.qualifierColor(for: colorScheme) ?? presentation.provider.color(for: colorScheme)
        return GeometryReader { proxy in
            let width = max(proxy.size.width, 0)
            ZStack(alignment: .leading) {
                Capsule().fill(TrueSightColors.tile(for: colorScheme))
                Capsule()
                    .fill(fillColor)
                    .frame(width: width * clamped)
            }
        }
        .frame(height: 4)
        .clipShape(Capsule())
        .padding(.leading, BrandIcon.defaultSize + TrueSightSpacing.space1)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var caption: some View {
        if !balances.isEmpty {
            Text(BalanceFreshness.caption(lastPolledAt: BalanceFreshness.lastPolledAt(in: balances), now: now))
                .font(TrueSightUIFont.balanceCaption)
                .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
        }
    }
}
