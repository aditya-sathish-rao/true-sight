import SwiftUI
import TrueSightCore

/// A provider dot never travels alone: the provider name always sits beside it.
public struct ProviderDot: View {
    private let provider: Provider
    private let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public init(provider: Provider) {
        self.init(provider: provider, size: TrueSightUIStyle.providerDotSize)
    }

    public init(provider: Provider, size: CGFloat) {
        self.provider = provider
        self.size = size
    }

    public var body: some View {
        Circle()
            .fill(provider.color(for: colorScheme))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
