import AppKit
import SwiftUI
import TrueSightCore
import TrueSightUI

/// The popover and the detached panel share this view: the header, the three tabs and their cards.
struct DashboardView: View {
    private let model: AppModel
    private let isPanel: Bool

    @State private var tab: TrueSightTab = .agents
    @State private var filter: WorkspaceFilter
    @State private var expandedAgentID: String?
    @State private var contentHeight: CGFloat = 0
    @State private var hasAppeared = false
    @State private var spendCountProgress: Double
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance
    @Environment(\.openSettings) private var openSettings

    init(model: AppModel, isPanel: Bool = false, initialFilter: WorkspaceFilter = .all) {
        self.model = model
        self.isPanel = isPanel
        _filter = State(initialValue: initialFilter)
        _spendCountProgress = State(initialValue: LaunchReadoutMotion.hasCountedUp ? 1 : 0)
    }

    private var reduceMotion: Bool {
        appearance?.reduceMotion ?? systemReduceMotion
    }

    private var contrastLevel: ColorSchemeContrast {
        appearance?.contrast ?? systemContrast
    }

    var body: some View {
        VStack(spacing: TrueSightSpacing.cardGap) {
            header
            ScrollView {
                tabContent
                    .id(tab)
                    .transition(.opacity)
                    .padding(.top, TrueSightSpacing.cardGap)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
                        }
                    }
            }
            .frame(height: min(max(contentHeight, 1), 560))
            .onPreferenceChange(ContentHeightKey.self) { contentHeight = $0 }
        }
        .padding(TrueSightSpacing.section)
        .frame(width: TrueSightSize.popoverWidth)
        .opacity(hasAppeared ? 1 : 0)
        .offset(y: reduceMotion || hasAppeared ? 0 : TrueSightDashboardMotion.appearRise)
        .modifier(DashboardChrome(appearance: model.settings.dashboardAppearance, isPanel: isPanel))
        .animation(.easeInOut(duration: TrueSightDashboardMotion.tabCrossFade), value: tab)
        .simultaneousGesture(
            TapGesture().onEnded {
                finishCountUp()
            }
        )
        .onChange(of: tab) {
            finishCountUp()
        }
        .onChange(of: expandedAgentID) {
            finishCountUp()
        }
        .onAppear {
            model.surfaceOpened()
            runEntrance()
        }
    }

    private func runEntrance() {
        if reduceMotion {
            withAnimation(.easeInOut(duration: TrueSightDashboardMotion.reduceMotionCrossFade)) {
                hasAppeared = true
            }
        } else {
            withAnimation(.timingCurve(0.2, 0.9, 0.3, 1, duration: TrueSightDashboardMotion.appearDuration)) {
                hasAppeared = true
            }
        }
        guard !reduceMotion, !LaunchReadoutMotion.hasCountedUp else {
            spendCountProgress = 1
            return
        }
        LaunchReadoutMotion.hasCountedUp = true
        spendCountProgress = 0
        withAnimation(.easeOut(duration: TrueSightDashboardMotion.countUpDuration)) {
            spendCountProgress = 1
        }
    }

    private func finishCountUp() {
        guard spendCountProgress < 1 else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            spendCountProgress = 1
        }
    }

    private var header: some View {
        TrueSightCard {
            VStack(alignment: .leading, spacing: TrueSightSpacing.space2) {
                HStack(alignment: .top, spacing: TrueSightSpacing.space2) {
                    spendReadout
                    Spacer(minLength: TrueSightSpacing.space2)
                    controls
                }
                PillTabs(selection: $tab)
            }
        }
    }

    private var spendReadout: some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
            TrueSightSectionLabel("Spent today")
            HStack(alignment: .firstTextBaseline, spacing: TrueSightSpacing.space1) {
                CountUpUSD(progress: spendCountProgress, amountUSD: model.todaySpendUSD)
                    .font(TrueSightTypography.readoutL)
                    .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                    .contentTransition(reduceMotion ? .identity : .numericText())
                Text(model.todaySpendSource.label)
                    .font(TrueSightTypography.meta)
                    .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "\(TrueSightFormatting.spokenUSD(model.todaySpendUSD)) "
                    + "\(model.todaySpendSource.label.lowercased()) spent today"
            )
        }
        .contentShape(Rectangle())
        .gesture(detachGesture)
    }

    private var detachGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onEnded { value in
                guard !isPanel else { return }
                let movedFar = abs(value.translation.height) > 36 || abs(value.translation.width) > 60
                guard movedFar else { return }
                model.detach(filter: filter)
            }
    }

    private var controls: some View {
        VStack(alignment: .trailing, spacing: TrueSightSpacing.space1) {
            statusLine
            HStack(spacing: TrueSightSpacing.space1) {
                if !isPanel {
                    iconButton("macwindow.on.rectangle", label: "Open in a panel") {
                        model.detach(filter: filter)
                    }
                }
                moreMenu
            }
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        if model.isPaused {
            Text("Monitoring paused")
                .font(TrueSightTypography.meta)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
        } else if model.readout.agentCount == 0 {
            Text("No agents running")
                .font(TrueSightTypography.meta)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
        } else if model.storeModel.attentionCount > 0 {
            HStack(spacing: TrueSightSpacing.space1) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(TrueSightTypography.label)
                Text("\(model.storeModel.attentionCount) need you")
                    .font(TrueSightTypography.meta)
                    .monospacedDigit()
            }
            .foregroundStyle(TrueSightColors.caution(for: colorScheme))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(attentionLabel(model.storeModel.attentionCount))
        } else {
            Text("All agents working")
                .font(TrueSightTypography.meta)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
        }
    }

    private func attentionLabel(_ count: Int) -> String {
        count == 1 ? "1 agent needs you" : "\(count) agents need you"
    }

    private var moreMenu: some View {
        Menu {
            Button(model.isPaused ? "Resume Monitoring" : "Pause Monitoring") {
                Task { await model.togglePause() }
            }
            Button("Settings…") {
                openSettings()
            }
            .keyboardShortcut(",", modifiers: .command)
            Divider()
            Button("Quit True Sight") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "ellipsis")
                .font(TrueSightTypography.body)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                .frame(width: TrueSightDashboardMotion.controlHitSize, height: TrueSightDashboardMotion.controlHitSize)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("More")
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(TrueSightTypography.body)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                .frame(width: TrueSightDashboardMotion.controlHitSize, height: TrueSightDashboardMotion.controlHitSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .agents:
            AgentsTab(
                model: model,
                filter: $filter,
                expandedAgentID: $expandedAgentID,
                onInteraction: finishCountUp
            )
        case .usage:
            UsageTab(model: model)
        case .spend:
            SpendTab(model: model)
        }
    }
}

private struct DashboardChrome: ViewModifier {
    let appearance: DashboardAppearance
    let isPanel: Bool

    private var preferredScheme: ColorScheme? {
        switch appearance {
        case .light: .light
        case .dark: .dark
        case .system, .liquidGlass: nil
        }
    }

    func body(content: Content) -> some View {
        surface(content)
            .preferredColorScheme(preferredScheme)
    }

    @ViewBuilder
    private func surface(_ content: Content) -> some View {
        if #available(macOS 26, *), appearance == .liquidGlass {
            GlassEffectContainer(spacing: .zero) {
                content.environment(\.trueSightGlassCards, true)
            }
            .glassEffect(.clear, in: .rect(cornerRadius: TrueSightRadius.popover))
        } else if isPanel {
            content.background(Color(nsColor: .windowBackgroundColor))
        } else {
            content
        }
    }
}

/// The popover's motion values from the design system. The count-up and rise are skipped under
/// Reduce Motion, and the entrance becomes a short cross-fade.
private enum TrueSightDashboardMotion {
    static let appearDuration: TimeInterval = 0.45
    static let appearRise: CGFloat = 6
    static let reduceMotionCrossFade: TimeInterval = 0.2
    static let tabCrossFade: TimeInterval = 0.2
    static let countUpDuration: TimeInterval = 0.6
    /// The 28 pt default macOS pointer target from the design system.
    static let controlHitSize = TrueSightSize.pillTabHeight
}

/// Measures the tab content so the popover grows with it and scrolls only past the maximum.
private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
