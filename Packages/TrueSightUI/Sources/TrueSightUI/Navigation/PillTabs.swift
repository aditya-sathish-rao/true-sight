import SwiftUI
import TrueSightCore

/// Pill tabs over a standard tab group: arrow keys and Command-1 to Command-3 move the selection,
/// and the white pill slides unless Reduce Motion is on.
public struct PillTabs: View {
    @Binding private var selection: TrueSightTab
    @Namespace private var namespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var reduceMotion: Bool { TrueSightAccessibility.reduceMotion(appearance, system: systemReduceMotion) }
    private var contrastLevel: ColorSchemeContrast {
        TrueSightAccessibility.contrast(appearance, system: systemContrast)
    }

    public init(selection: Binding<TrueSightTab>) {
        _selection = selection
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(TrueSightTab.allCases) { tab in
                tabButton(tab)
            }
        }
        .padding(TrueSightUIStyle.tabPadding)
        .background(TrueSightInk.primary(for: colorScheme).opacity(TrueSightUIStyle.controlFillOpacity), in: Capsule())
        .frame(height: TrueSightSize.pillTabHeight)
        .animation(
            reduceMotion
                ? nil
                : .spring(duration: TrueSightUIStyle.tabAnimationDuration, bounce: TrueSightUIStyle.tabAnimationBounce),
            value: selection
        )
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            switch direction {
            case .left: select(offset: -1)
            case .right: select(offset: 1)
            default: break
            }
        }
        // The tab bar trait makes VoiceOver announce the three pills as one tab group. Each pill
        // says "tab, 1 of 3" from its own label plus the selected trait; the macOS 14 SDK has no
        // per-tab role to add.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func tabButton(_ tab: TrueSightTab) -> some View {
        Button {
            selection = tab
        } label: {
            Text(tab.title)
                .font(selection == tab ? TrueSightUIFont.tabLabelSelected : TrueSightUIFont.tabLabel)
                .foregroundStyle(
                    selection == tab
                        ? TrueSightColors.card(for: colorScheme)
                        : TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel)
                )
                .frame(maxWidth: .infinity, minHeight: TrueSightUIStyle.tabContentHeight)
                .background {
                    if selection == tab {
                        Capsule()
                            .fill(TrueSightInk.primary(for: colorScheme))
                            .matchedGeometryEffect(id: "pill", in: namespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(tab.shortcut, modifiers: .command)
        .accessibilityLabel(tab.accessibilityLabel)
        .accessibilityAddTraits(selection == tab ? [.isSelected] : [])
    }

    private func select(offset: Int) {
        let tabs = TrueSightTab.allCases
        guard let index = tabs.firstIndex(of: selection) else { return }
        let next = (index + offset + tabs.count) % tabs.count
        selection = tabs[next]
    }
}
