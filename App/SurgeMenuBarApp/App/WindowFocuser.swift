import AppKit
import Foundation
import SurgeCore
import SurgeUI

/// Brings the app or project folder behind an agent to the front.
///
/// It never guesses a specific window, tab or pane: it either opens a host app Surge can identify
/// or reveals the working directory. When a running app cannot be activated, the project folder is
/// revealed instead.
@MainActor
enum WindowFocuser {
    static func action(harness: HarnessIdentity.Kind?, projectPath: String) -> AgentNavigationAction {
        let runningApps = NSWorkspace.shared.runningApplications
        let exists = !projectPath.isEmpty && FileManager.default.fileExists(atPath: projectPath)
        return AgentNavigation.action(
            harness: harness,
            projectPath: projectPath,
            projectExists: exists,
            runningApps: runningApps.map(descriptor)
        )
    }

    @discardableResult
    static func focus(harness: HarnessIdentity.Kind?, projectPath: String) async -> Bool {
        let runningApps = NSWorkspace.shared.runningApplications
        let exists = !projectPath.isEmpty && FileManager.default.fileExists(atPath: projectPath)
        let resolved = AgentNavigation.action(
            harness: harness,
            projectPath: projectPath,
            projectExists: exists,
            runningApps: runningApps.map(descriptor)
        )
        switch resolved {
        case .openApp(let target):
            guard let app = runningApps.first(where: { String($0.processIdentifier) == target.identifier })
            else { return reveal(projectPath) }
            if await activate(app) {
                return true
            }
            return reveal(projectPath)
        case .revealDirectory(let path):
            return reveal(path)
        case .unavailable:
            return false
        }
    }

    private static func descriptor(for app: NSRunningApplication) -> RunningApp {
        RunningApp(
            identifier: String(app.processIdentifier),
            name: app.localizedName,
            bundleIdentifier: app.bundleIdentifier,
            isRegular: app.activationPolicy == .regular,
            isTerminated: app.isTerminated
        )
    }

    private static func reveal(_ projectPath: String) -> Bool {
        guard !projectPath.isEmpty, FileManager.default.fileExists(atPath: projectPath) else {
            return false
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: projectPath)])
        return true
    }

    private static func activate(_ app: NSRunningApplication) async -> Bool {
        guard !app.isTerminated else { return false }
        if isActive(app) {
            return true
        }
        NSApplication.shared.yieldActivation(to: app)
        if let url = app.bundleURL {
            _ = await openApplication(at: url)
        }
        if await waitUntilActive(app) {
            return true
        }
        let activated = app.activate(from: NSRunningApplication.current, options: [.activateAllWindows])
        if activated, await waitUntilActive(app) {
            return true
        }
        return await waitUntilActive(app)
    }

    private static func openApplication(at url: URL) async -> Bool {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        configuration.promptsUserIfNeeded = false
        configuration.addsToRecentItems = false
        return await withCheckedContinuation { continuation in
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                continuation.resume(returning: error == nil)
            }
        }
    }

    private static func isActive(_ app: NSRunningApplication) -> Bool {
        app.isActive && NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }

    private static func waitUntilActive(_ app: NSRunningApplication) async -> Bool {
        for attempt in 0..<20 {
            if isActive(app) {
                return true
            }
            if attempt < 19 {
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
        return false
    }
}
