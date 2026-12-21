import Foundation
import Security
import TrueSightCore

/// Where the app writes and the widget reads the snapshot.
///
/// A signed build with the shared App Group entitlement uses the group container. Local unsigned
/// builds cannot write there, so both processes fall back to Application Support. Both sides use
/// this same rule, so they never read and write different files.
struct SnapshotLocation: Equatable, Sendable {
    /// The kind the widget registers with WidgetKit. Task 08 reads the same constant.
    static let widgetKind = "TrueSightWidget"
    static let appGroupIdentifier = "group.com.adityarao.truesight"
    static let folderName = "True Sight"
    static let fileName = "snapshot.json"

    let directory: URL

    var fileURL: URL {
        directory.appending(path: Self.fileName, directoryHint: .notDirectory)
    }

    /// The snapshot location shared with the widget: the App Group container when this process
    /// has the entitlement and can use it, Application Support otherwise.
    static func shared(fileManager: FileManager = .default) -> SnapshotLocation {
        if let directory = appGroupDirectory(fileManager: fileManager) {
            return SnapshotLocation(directory: directory)
        }
        return local(fileManager: fileManager)
    }

    /// The app's own Application Support folder, for non-shared state and local development.
    static func local(fileManager: FileManager = .default) -> SnapshotLocation {
        let support =
            fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appending(
                path: "Library/Application Support",
                directoryHint: .isDirectory
            )
        return SnapshotLocation(directory: support.appending(path: folderName, directoryHint: .isDirectory))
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

/// Reads and writes the one snapshot file, atomically.
///
/// Dates use `JSONEncoder`'s default strategy (seconds since the reference date) so the widget
/// extension needs no custom configuration to decode the file.
struct SnapshotFileStore: Sendable {
    let location: SnapshotLocation

    init(location: SnapshotLocation = .shared()) {
        self.location = location
    }

    func write(_ snapshot: TrueSightSnapshot) throws {
        let data = try JSONEncoder().encode(snapshot)
        try write(data)
    }

    func write(_ data: Data) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: location.directory, withIntermediateDirectories: true)
        let temporary = location.directory.appending(
            path: ".snapshot-\(UUID().uuidString).json",
            directoryHint: .notDirectory
        )
        try data.write(to: temporary, options: .atomic)
        // `rename` replaces the destination in one step, so a reader sees either the old snapshot
        // or the new one and never a half-written file.
        guard rename(temporary.path, location.fileURL.path) == 0 else {
            try? fileManager.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    func read() -> TrueSightSnapshot? {
        guard let data = try? Data(contentsOf: location.fileURL) else { return nil }
        return try? JSONDecoder().decode(TrueSightSnapshot.self, from: data)
    }
}
