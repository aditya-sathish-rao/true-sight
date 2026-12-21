import SwiftUI
import TrueSightCore
import TrueSightUI
import TrueSightWallets

/// Manages additional named DeepSeek and OpenRouter API keys stored in the macOS Keychain.
struct APIKeysSettingsSection: View {
    @Bindable private var settings: TrueSightSettings
    @State private var selectedProvider: Provider = .openrouter
    @State private var label = ""
    @State private var rawKey = ""
    @State private var keyStates: [String: ProviderKeyState] = [:]
    @State private var keyError: String?
    @Environment(\.colorScheme) private var colorScheme
    private let model: AppModel

    private static let supportedProviders: [Provider] = [.deepseek, .openrouter]

    init(model: AppModel) {
        self.model = model
        _settings = Bindable(wrappedValue: model.settings)
    }

    private var canAdd: Bool {
        !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !rawKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Section("Additional named API keys") {
            ForEach(settings.namedAPIKeys) { key in
                namedKeyRow(for: key)
            }

            addKeyEditor

            if let keyError {
                Text(keyError)
                    .font(TrueSightTypography.meta)
                    .foregroundStyle(TrueSightColors.alert(for: colorScheme))
                    .fixedSize(horizontal: false, vertical: true)
            }

            caption(
                "Add extra DeepSeek or OpenRouter keys to track separate balances by label. "
                    + "Only a SHA-256 fingerprint is kept in preferences; the secret stays in the Keychain."
            )
        }
        .task { refreshKeyStates() }
        .onChange(of: settings.namedAPIKeys) {
            refreshKeyStates()
        }
    }

    private func namedKeyRow(for key: NamedAPIKey) -> some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
            LabeledContent("\(key.provider.name) - \(key.label)") {
                Button("Remove") { remove(key) }
                    .accessibilityLabel("Remove \(key.label)")
            }
            caption(keyStatusText(for: key))
        }
    }

    private var addKeyEditor: some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.space2) {
            LabeledContent("Add key") {
                HStack(spacing: TrueSightSpacing.space2) {
                    Picker("Provider", selection: $selectedProvider) {
                        ForEach(Self.supportedProviders, id: \.self) { provider in
                            Text(provider.name).tag(provider)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 110)

                    TextField("Label (e.g. Swarm Workers)", text: $label)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 140)
                        .accessibilityLabel("API key label")
                }
            }

            LabeledContent("Secret") {
                HStack(spacing: TrueSightSpacing.space2) {
                    SecureField("Paste a key", text: $rawKey)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 220)
                        .accessibilityLabel("Named API key secret")
                        .onSubmit { addKey() }

                    Button("Add") { addKey() }
                        .disabled(!canAdd)
                }
            }
        }
    }

    private func keyStatusText(for key: NamedAPIKey) -> String {
        switch keyStates[key.id] {
        case .configured: "Configured in the Keychain."
        case .notConfigured: "Not configured."
        case .unavailable: "The Keychain could not be read, so \(key.label) is unavailable."
        case nil: "Checking the Keychain…"
        }
    }

    private func refreshKeyStates() {
        let keys = model.keys
        let accountIDs = settings.namedAPIKeys.map(\.id)
        Task {
            let states = await Task.detached { () -> [String: ProviderKeyState] in
                var states: [String: ProviderKeyState] = [:]
                for accountID in accountIDs {
                    states[accountID] = keys.keyState(forAccount: accountID)
                }
                return states
            }.value
            keyStates = states
        }
    }

    private func addKey() {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLabel.isEmpty, !trimmedKey.isEmpty else { return }

        let provider = selectedProvider
        let accountID = "\(provider.rawValue)-\(UUID().uuidString.lowercased())"
        let fingerprint = KeychainWalletKeys.fingerprint(forKey: trimmedKey)
        let keys = model.keys

        Task {
            let saved = await Task.detached { () -> Bool in
                do {
                    try keys.saveKey(trimmedKey, forAccount: accountID)
                    return true
                } catch {
                    return false
                }
            }.value

            if saved {
                let entry = NamedAPIKey(
                    id: accountID,
                    provider: provider,
                    label: trimmedLabel,
                    keyFingerprint: fingerprint
                )
                settings.addNamedAPIKey(entry)
                label = ""
                rawKey = ""
                keyError = nil
                refreshKeyStates()
                await model.refreshModelCatalog()
            } else {
                keyError = "The Keychain refused the key for \(trimmedLabel). Nothing was saved."
            }
        }
    }

    private func remove(_ key: NamedAPIKey) {
        let keys = model.keys
        let accountID = key.id
        let keyLabel = key.label
        Task {
            let removed = await Task.detached { () -> Bool in
                do {
                    try keys.removeKey(forAccount: accountID)
                    return true
                } catch {
                    return false
                }
            }.value

            if removed {
                settings.removeNamedAPIKey(id: accountID)
                keyError = nil
                refreshKeyStates()
            } else {
                keyError = "The Keychain refused to remove the key for \(keyLabel)."
            }
        }
    }

    /// Settings is a system form, so its captions take the system secondary colour.
    private func caption(_ text: String) -> some View {
        Text(text)
            .font(TrueSightTypography.meta)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
