import Foundation

/// The last cards seen for each project, so the app opens with something on screen, even offline.
nonisolated struct SnapshotCache: Sendable {
    var folder: URL

    static let standard = SnapshotCache(folder: .applicationSupportDirectory.appending(path: "BoardApp/Projects"))

    private func file(_ projectID: String) -> URL { folder.appending(path: "\(projectID).json") }

    func load(_ projectID: String) -> Snapshot? {
        guard let data = try? Data(contentsOf: file(projectID)) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    func save(_ snapshot: Snapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if os(iOS)
        try? data.write(to: file(snapshot.project.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: file(snapshot.project.id), options: .atomic)
        #endif
    }

    func deleteAll() { try? FileManager.default.removeItem(at: folder) }
}
