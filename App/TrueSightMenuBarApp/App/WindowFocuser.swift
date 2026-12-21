import AppKit
import Foundation
import TrueSightCore
import TrueSightUI

/// Resolves and performs the most precise verified destination for an agent row.
///
/// Codex Desktop threads open by URL, Herdr panes focus by the pane id whose native session
/// reference matched, and anything else opens the host app or reveals the project folder. Each
/// click resolves again against the current machine state so a closed pane or missing handler
/// falls back instead of focusing a guess.
@MainActor
enum WindowFocuser {
    struct ProcessOutput: Sendable {
        let status: Int32
        let data: Data
    }

    static func action(
        identity: AgentNavigationIdentity,
        parentAction: AgentNavigationAction? = nil,
        herdrPanes: [HerdrAgentPane]
    ) -> AgentNavigationAction? {
        let runningApps = NSWorkspace.shared.runningApplications
        let exists = !identity.projectPath.isEmpty && FileManager.default.fileExists(atPath: identity.projectPath)
        return AgentNavigation.action(
            identity: identity,
            projectExists: exists,
            runningApps: runningApps.map(descriptor),
            herdrPanes: herdrPanes,
            codexHandlerInstalled: codexHandlerInstalled,
            parentAction: parentAction
        )
    }

    static var codexHandlerInstalled: Bool {
        guard let probe = AgentNavigation.codexURL(threadID: "00000000-0000-0000-0000-000000000000") else {
            return false
        }
        return NSWorkspace.shared.urlForApplication(toOpen: probe) != nil
    }

    static func herdrPanes() async -> [HerdrAgentPane]? {
        guard let executable = herdrExecutable(),
            let output = await run(executable, arguments: ["agent", "list"]),
            output.status == 0
        else { return nil }
        return HerdrAgentListParser.snapshot(data: output.data)
    }

    @discardableResult
    static func perform(_ action: AgentNavigationAction) async -> Bool {
        switch action.target {
        case .codexThread(let threadID):
            guard let url = AgentNavigation.codexURL(threadID: threadID),
                NSWorkspace.shared.urlForApplication(toOpen: url) != nil
            else { return false }
            return NSWorkspace.shared.open(url)
        case .herdrPane(let paneID):
            guard let executable = herdrExecutable(),
                let output = await run(executable, arguments: ["agent", "focus", paneID])
            else { return false }
            return output.status == 0
        case .app(let target):
            return await focusApp(target)
        case .directory(let path):
            return reveal(path)
        }
    }

    private static func focusApp(_ target: RunningApp) async -> Bool {
        let running = NSWorkspace.shared.runningApplications
        let match =
            running.first { String($0.processIdentifier) == target.identifier }
            ?? running.first { $0.bundleIdentifier == target.bundleIdentifier }
        if let app = match {
            return await activate(app)
        }
        guard let bundleID = target.bundleIdentifier,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return false }
        return await openApplication(at: url)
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

    private static func herdrExecutable() -> String? {
        var directories: [String] = []
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            directories.append(contentsOf: path.split(separator: ":").map(String.init))
        }
        directories.append(contentsOf: ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"])
        for directory in directories {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent("herdr").path
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private static func run(_ executable: String, arguments: [String]) async -> ProcessOutput? {
        guard FileManager.default.isExecutableFile(atPath: executable) else { return nil }
        return await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let output = Pipe()
            process.standardOutput = output
            process.standardInput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                return nil
            }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return ProcessOutput(status: process.terminationStatus, data: data)
        }.value
    }
}
