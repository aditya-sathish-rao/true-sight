import SwiftUI
import TrueSightCore
import TrueSightUI

/// The Billing section of Settings: which vendor plans report a window, and the explicit bindings
/// that settle a model two accounts could pay for.
struct BillingSettingsSection: View {
    @Bindable var settings: TrueSightSettings

    @State private var newHarness: HarnessIdentity.Kind = .claudeCode
    @State private var newPrefix = ""
    @State private var newAccountID = "anthropic"

    var body: some View {
        Section("Accounts and billing") {
            ForEach(SubscriptionVendor.all) { vendor in
                vendorBillingRows(vendor)
            }
            if !settings.quotaWindows.isEmpty {
                caption(
                    "A plan reports no dollar balance. True Sight shows burn and headroom against this "
                        + "budget for one window, so the row never reads as an unavailable balance."
                )
            }
            ForEach(settings.bindings) { binding in
                LabeledContent("\(binding.harness.name) · \(binding.modelPrefix)") {
                    HStack(spacing: TrueSightSpacing.space2) {
                        Text(accountName(for: binding.accountID))
                            .font(TrueSightTypography.meta)
                            .foregroundStyle(.secondary)
                        Button("Remove") { settings.removeBinding(id: binding.id) }
                    }
                }
            }
            bindingEditor
            caption(
                "A binding wins over the model match. Otherwise exactly one account must match the "
                    + "model id; when two do, True Sight shows the harness's own figure and names no account."
            )
        }
    }

    @ViewBuilder
    private func vendorBillingRows(_ vendor: SubscriptionVendor) -> some View {
        LabeledContent(vendor.label) {
            Picker(vendor.label, selection: planBinding(for: vendor.accountID)) {
                Text("API account").tag("")
                ForEach(presets(for: vendor.provider), id: \.self) { preset in
                    Text(preset.name).tag(preset.rawValue)
                }
            }
            .labelsHidden()
            .frame(minWidth: 180)
        }
        if settings.quotaWindow(forAccount: vendor.accountID) != nil {
            LabeledContent("Window length") {
                HStack(spacing: TrueSightSpacing.space2) {
                    TextField("Hours", value: windowHours(for: vendor.accountID), format: .number)
                        .labelsHidden()
                        .frame(width: 64)
                        .multilineTextAlignment(.trailing)
                    Text("hours")
                        .font(TrueSightTypography.meta)
                        .foregroundStyle(.secondary)
                }
            }
            LabeledContent("Window budget") {
                TextField("Amount", value: windowBudget(for: vendor.accountID), format: .currency(code: "USD"))
                    .labelsHidden()
                    .frame(width: 96)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private func presets(for provider: Provider) -> [QuotaWindow.Preset] {
        QuotaWindow.Preset.allCases.filter { $0.provider == provider || $0.provider == nil }
    }

    private var bindingEditor: some View {
        LabeledContent("Bind a model") {
            HStack(spacing: TrueSightSpacing.space1) {
                Picker("Harness", selection: $newHarness) {
                    ForEach(HarnessIdentity.Kind.allCases, id: \.self) { kind in
                        Text(kind.name).tag(kind)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
                TextField("Model prefix", text: $newPrefix)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                Picker("Account", selection: $newAccountID) {
                    ForEach(billingAccounts) { account in
                        Text(accountLabel(account)).tag(account.id)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
                Button("Add") {
                    settings.addBinding(
                        harness: newHarness,
                        modelPrefix: newPrefix,
                        accountID: newAccountID
                    )
                    newPrefix = ""
                }
                .disabled(newPrefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var billingAccounts: [BillingAccount] {
        settings.billingConfiguration().accounts
    }

    private func accountLabel(_ account: BillingAccount) -> String {
        account.id.hasSuffix("-api") ? "\(account.name) API" : account.name
    }

    private func accountName(for id: String) -> String {
        billingAccounts.first { $0.id == id }.map(accountLabel) ?? id
    }

    private func planBinding(for accountID: String) -> Binding<String> {
        Binding(
            get: { settings.quotaWindow(forAccount: accountID)?.preset.rawValue ?? "" },
            set: { raw in
                guard let preset = QuotaWindow.Preset(rawValue: raw) else {
                    settings.setQuotaWindow(nil, forAccount: accountID)
                    return
                }
                let existing = settings.quotaWindow(forAccount: accountID)
                let keepExistingDimensions = existing?.preset == preset
                settings.setQuotaWindow(
                    QuotaWindow(
                        preset: preset,
                        style: existing?.style ?? .rolling,
                        interval: keepExistingDimensions ? existing?.interval : nil,
                        limitUSD: keepExistingDimensions ? existing?.limitUSD : nil
                    ),
                    forAccount: accountID
                )
            }
        )
    }

    private func windowHours(for accountID: String) -> Binding<Double> {
        Binding(
            get: { (settings.quotaWindow(forAccount: accountID)?.interval ?? 18_000) / 3600 },
            set: { hours in
                guard let window = settings.quotaWindow(forAccount: accountID) else { return }
                settings.setQuotaWindow(
                    QuotaWindow(
                        preset: window.preset,
                        style: window.style,
                        interval: max(hours, 0.02) * 3600,
                        limitUSD: window.limitUSD
                    ),
                    forAccount: accountID
                )
            }
        )
    }

    private func windowBudget(for accountID: String) -> Binding<Double> {
        Binding(
            get: { settings.quotaWindow(forAccount: accountID)?.limitUSD ?? 20 },
            set: { budget in
                guard let window = settings.quotaWindow(forAccount: accountID) else { return }
                settings.setQuotaWindow(
                    QuotaWindow(
                        preset: window.preset,
                        style: window.style,
                        interval: window.interval,
                        limitUSD: max(budget, 0)
                    ),
                    forAccount: accountID
                )
            }
        )
    }

    /// Settings is a system form, so its captions take the system secondary colour.
    private func caption(_ text: String) -> some View {
        Text(text)
            .font(TrueSightTypography.meta)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct SubscriptionVendor: Identifiable {
    let accountID: String
    let label: String
    let provider: Provider

    var id: String { accountID }

    static let all: [SubscriptionVendor] = [
        SubscriptionVendor(accountID: "anthropic", label: "Claude", provider: .anthropic),
        SubscriptionVendor(accountID: "openai", label: "Codex (OpenAI)", provider: .openai),
        SubscriptionVendor(accountID: "google", label: "Antigravity (Google)", provider: .google),
    ]
}
