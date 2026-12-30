import Foundation

/// Photographs of the files of a repository. They live outside it, in a folder of the app: the repository
/// keeps its index, its objects and its history exactly as they were.
struct Snapshots: Sendable {
    let store: URL
    var git = Git()

    private func environment(for root: URL) async throws -> [String: String] {
        let path = try await git.run(["rev-parse", "--path-format=absolute", "--git-path", "objects"], in: root)
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return ["GIT_OBJECT_DIRECTORY": store.path, "GIT_ALTERNATE_OBJECT_DIRECTORIES": path.trimmingCharacters(in: .newlines)]
    }

    private func withIndex<T>(_ extra: [String: String], _ action: ([String: String]) async throws -> T) async throws -> T {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("almena-index-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        return try await action(extra.merging(["GIT_INDEX_FILE": file.path]) { _, new in new })
    }

    /// The identifier depends only on the content of the files that Git does not ignore.
    func take(in folder: URL) async throws -> String {
        guard let root = await git.root(of: folder) else { throw Git.Failure(message: L("This folder is not a Git repository.")) }
        let index = try await git.run(["rev-parse", "--path-format=absolute", "--git-path", "index"], in: root).trimmingCharacters(in: .newlines)
        return try await withIndex(try await environment(for: root)) { extra in
            // Starting from the real index avoids reading again the files that have not changed.
            if FileManager.default.fileExists(atPath: index) { try FileManager.default.copyItem(atPath: index, toPath: extra["GIT_INDEX_FILE"]!) }
            try await git.run(["-c", "advice.addEmbeddedRepo=false", "add", "-A", "--", "."], in: root, extra: extra)
            return try await git.run(["write-tree"], in: root, extra: extra).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    func changes(in folder: URL, from old: String, to new: String) async throws -> [FileChange] {
        guard let root = await git.root(of: folder) else { return [] }
        let text = try await git.run(["diff", "--no-color", "--no-ext-diff", "--no-textconv", "-M", "--src-prefix=a/", "--dst-prefix=b/", old, new, "--"],
                                     in: root, extra: try await environment(for: root))
        return FileChange.parse(text).sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Leaves the files as they were. `current` must be a photograph of this very moment: everything that is
    /// about to be replaced is in it. Ignored files, the index and the commits do not change.
    func restore(_ tree: String, over current: String, in folder: URL) async throws {
        guard let root = await git.root(of: folder) else { throw Git.Failure(message: L("This folder is not a Git repository.")) }
        let base = try await environment(for: root)
        let raw = try await git.run(["diff-tree", "-r", "-z", "--no-renames", "--raw", current, tree], in: root, limit: 64_000_000, extra: base)
        let fields = raw.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        var removed: [String] = [], written: [String] = []
        for index in stride(from: 0, to: fields.count - 1, by: 2) {
            let entry = fields[index].dropFirst().split(separator: " "), path = fields[index + 1]
            // Submodules have their own history.
            guard entry.count == 5, entry[0] != "160000", entry[1] != "160000" else { continue }
            if entry[4] == "D" { removed.append(path) } else {
                // Before touching anything, make sure that what must come back still exists.
                try await git.run(["cat-file", "-e", String(entry[3])], in: root, extra: base)
                written.append(path)
            }
        }
        guard try await take(in: folder) == current else {
            throw Git.Failure(message: L("The files changed while going back. Nothing was touched. Try again."))
        }
        try await withIndex(base) { extra in
            try await git.run(["read-tree", tree], in: root, extra: extra)
            for path in removed {
                var place = root.appendingPathComponent(path)
                try FileManager.default.removeItem(at: place)
                // Only empty folders can be removed this way.
                while place.deletingLastPathComponent().path != root.path {
                    place.deleteLastPathComponent()
                    guard rmdir(place.path) == 0 else { break }
                }
            }
            for start in stride(from: 0, to: written.count, by: 200) {
                try await git.run(["checkout-index", "-f", "--"] + written[start..<min(start + 200, written.count)], in: root, extra: extra)
            }
        }
    }
}
