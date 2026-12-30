import Foundation

struct SavedSession: Codable, Equatable {
    var id: UUID
    var name: String
    var note: String
    var folder: URL
    var executable: URL?
    var programName: String
    var conversation: String?
    var worktree: Worktree?
    var agreement: Agreement?
    var history: SavedHistory?
    var trail: [Visit]?
}

struct SavedWorkspace: Codable, Equatable {
    var sessions: [SavedSession] = []
    var selected: UUID?
    var layout: PaneLayout?
    var looks: [ProjectLook]?
}

protocol WorkspaceStoring {
    func load() -> SavedWorkspace?
    func save(_ workspace: SavedWorkspace)
}

struct FileWorkspaceStore: WorkspaceStoring {
    var file = URL.applicationSupportDirectory.appendingPathComponent("Almena/workspace.json")

    func load() -> SavedWorkspace? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(SavedWorkspace.self, from: data)
    }

    func save(_ workspace: SavedWorkspace) {
        let folder = file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(workspace) else { return }
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
