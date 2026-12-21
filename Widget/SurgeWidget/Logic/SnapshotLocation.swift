import Foundation
import Security

/// The one place the widget finds the snapshot file.
///
/// The app writes to the same rule: the App Group container when a signed build has the shared
/// entitlement, and Application Support for local unsigned development.
public enum SnapshotLocation {
    public static let appGroupIdentifier = "group.com.adityarao.truesight"
    public static let folderName = "True Sight"
    public static let fileName = "snapshot.json"

    public static func fileURL(fileManager: FileManager = .default) -> URL {
        if let container = appGroupDirectory(fileManager: fileManager) {
            return container.appendingPathComponent(fileName, isDirectory: false)
        }
        return applicationSupportDirectory(fileManager: fileManager).appendingPathComponent(fileName)
    }

    public static func applicationSupportDirectory(fileManager: FileManager = .default) -> URL {
        let base =
            fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent(folderName, isDirectory: true)
    }

    private static func appGroupDirectory(fileManager: FileManager) -> URL? {
        guard hasAppGroupEntitlement,
            let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
        else { return nil }
        do {
            try fileManager.createDirectory(at: container, withIntermediateDirectories: true)
            return container
        } catch {
            return nil
        }
    }

    private static var hasAppGroupEntitlement: Bool {
        guard let task = SecTaskCreateFromSelf(nil),
            let value = SecTaskCopyValueForEntitlement(
                task,
                "com.apple.security.application-groups" as CFString,
                nil
            ),
            let groups = value as? [String]
        else { return false }
        return groups.contains(appGroupIdentifier)
    }
}
