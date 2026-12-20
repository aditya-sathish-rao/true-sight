import Foundation
import SurgeCore

/// One app currently running on the machine, described without AppKit so navigation rules can be
/// tested as plain values.
public struct RunningApp: Equatable, Sendable {
    public let identifier: String
    public let name: String?
    public let bundleIdentifier: String?
    public let isRegular: Bool
    public let isTerminated: Bool

    public init(
        identifier: String,
        name: String?,
        bundleIdentifier: String?,
        isRegular: Bool = true,
        isTerminated: Bool = false
    ) {
        self.identifier = identifier
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.isRegular = isRegular
        self.isTerminated = isTerminated
    }
}

/// What Surge can truthfully do with a row's destination.
public enum AgentNavigationAction: Equatable, Sendable {
    case openApp(RunningApp)
    case revealDirectory(String)
    case unavailable

    public var actionLabel: String {
        switch self {
        case .openApp:
            "Open App"
        case .revealDirectory, .unavailable:
            "Reveal Working Directory"
        }
    }

    public var isAvailable: Bool {
        if case .unavailable = self { return false }
        return true
    }
}

/// Decides between opening a host app and revealing the working directory. It never selects a
/// specific tab, pane or window: two sessions in the same project resolve to the same action.
public enum AgentNavigation {
    static let terminalAndIDEPriority = [
        "Ghostty",
        "iTerm2",
        "Warp",
        "WezTerm",
        "kitty",
        "Alacritty",
        "Cursor",
        "Visual Studio Code",
        "Zed",
        "Terminal",
    ]

    public static func action(
        harness: HarnessIdentity.Kind?,
        projectPath: String,
        projectExists: Bool,
        runningApps: [RunningApp]
    ) -> AgentNavigationAction {
        let apps = runningApps.filter { $0.isRegular && !$0.isTerminated }
        if harness == .antigravity {
            guard let app = apps.first(where: { matches($0, query: "antigravity") }) else {
                return reveal(projectPath, exists: projectExists)
            }
            return .openApp(app)
        }
        let terminals = terminalCandidates(in: apps)
        if terminals.count == 1 {
            return .openApp(terminals[0])
        }
        return reveal(projectPath, exists: projectExists)
    }

    private static func reveal(_ projectPath: String, exists: Bool) -> AgentNavigationAction {
        guard !projectPath.isEmpty, exists else { return .unavailable }
        return .revealDirectory(projectPath)
    }

    private static func terminalCandidates(in apps: [RunningApp]) -> [RunningApp] {
        var result: [RunningApp] = []
        var seen: Set<String> = []
        for candidate in terminalAndIDEPriority {
            for app in apps where matches(app, query: candidate) {
                if seen.insert(app.identifier).inserted {
                    result.append(app)
                }
            }
        }
        return result
    }

    private static func matches(_ app: RunningApp, query: String) -> Bool {
        guard app.isRegular, !app.isTerminated else { return false }
        if let name = app.name, name.caseInsensitiveCompare(query) == .orderedSame {
            return true
        }
        if let bundleID = app.bundleIdentifier?.lowercased() {
            let normalized = query.lowercased()
            if bundleID == normalized || bundleID.hasSuffix(".\(normalized)") {
                return true
            }
        }
        return false
    }
}
