import Foundation
import Observation

struct FileNode: Identifiable, Equatable, Sendable {
    let url: URL
    let folder: Bool
    /// A link could lead anywhere, so it is shown but not followed.
    let link: Bool
    var id: String { url.path }
    var name: String { url.lastPathComponent }
}

/// The files of a folder. It reads each folder when you open it, and never leaves the project.
@MainActor @Observable
final class ProjectFiles {
    enum Change: Sendable { case new, modified }
    struct Row: Identifiable, Equatable {
        let node: FileNode
        let depth: Int
        var id: String { node.id }
    }

    let root: URL
    private(set) var rows: [Row] = []
    private(set) var open: Set<String> = []
    private(set) var changes: [String: Change] = [:]
    /// Folders with some change inside, at any depth.
    private(set) var stirred: Set<String> = []
    private(set) var loaded = false
    private var children: [String: [FileNode]] = [:]
    private var ignored: Set<String> = []
    private let git = Git()

    init(root: URL) { self.root = root.standardizedFileURL }

    func isOpen(_ node: FileNode) -> Bool { open.contains(node.id) }

    /// What Git ignores, and everything inside it.
    func isIgnored(_ path: String) -> Bool {
        guard !ignored.isEmpty else { return false }
        var path = path
        while path.count > root.path.count {
            if ignored.contains(path) { return true }
            path = (path as NSString).deletingLastPathComponent
        }
        return false
    }

    func toggle(_ node: FileNode) async {
        guard node.folder else { return }
        if open.remove(node.id) == nil {
            open.insert(node.id)
            children[node.id] = await Self.list(node.url)
        }
        arrange()
    }

    func refresh() async {
        let folders = [root] + open.map { URL(fileURLWithPath: $0) }
        var fresh: [String: [FileNode]] = [:]
        for folder in folders {
            if Task.isCancelled { return }
            fresh[folder.path] = await Self.list(folder)
        }
        // Someone could have opened another one meanwhile.
        children = children.filter { open.contains($0.key) }.merging(fresh) { _, new in new }
        arrange()
        loaded = true
        let base = root.path + "/"
        let hidden = try? await git.run(["ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory"], in: root, limit: 16_000_000)
        ignored = Set((hidden ?? "").split(separator: "\0").map { base + ($0.hasSuffix("/") ? String($0.dropLast()) : String($0)) })
        guard let prefix = try? await git.run(["rev-parse", "--show-prefix"], in: root), let text = try? await git.run(["status", "--porcelain=v1", "-z", "--no-renames", "--untracked-files=all", "--", "."], in: root, limit: 16_000_000),
              !Task.isCancelled else { changes = [:]; stirred = []; return }
        let found = Self.changes(text, under: prefix.trimmingCharacters(in: .newlines), in: root.path)
        var above = Set<String>()
        for path in found.keys {
            var folder = (path as NSString).deletingLastPathComponent
            while folder.count > root.path.count, above.insert(folder).inserted { folder = (folder as NSString).deletingLastPathComponent }
        }
        changes = found
        stirred = above
    }

    /// Git tells the paths from the top of the repository, and the project can be a folder inside it.
    nonisolated static func changes(_ status: String, under prefix: String, in root: String) -> [String: Change] {
        var found: [String: Change] = [:]
        for entry in status.split(separator: "\0") where entry.count > 3 {
            let state = entry.prefix(2), path = entry.dropFirst(3)
            guard path.hasPrefix(prefix) else { continue }
            found[root + "/" + path.dropFirst(prefix.count)] = state == "??" || state.contains("A") ? .new : .modified
        }
        return found
    }

    /// Finds by name. In a repository it also looks in the folders that are closed.
    func search(_ query: String, limit: Int = 200) async -> [FileNode] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        let base = root.path + "/", known = children.values.joined().filter { !$0.folder }.map { String($0.id.dropFirst(base.count)) }
        let list = try? await git.run(["ls-files", "-z", "--cached", "--others", "--exclude-standard"], in: root, limit: 64_000_000)
        let paths: [String] = list.map { $0.split(separator: "\0").map(String.init) } ?? known
        return await Task.detached(priority: .userInitiated) { () -> [FileNode] in
            Self.match(query, in: paths).prefix(limit).map { FileNode(url: URL(fileURLWithPath: base + $0), folder: false, link: false) }
        }.value
    }

    /// First the names that start like that, then the ones that contain it, then the folders.
    nonisolated static func match(_ query: String, in paths: [String]) -> [String] {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        var matches: [(rank: Int, path: String)] = []
        for path in Set(paths) {
            let name = (path as NSString).lastPathComponent
            if let range = name.range(of: query, options: options) {
                matches.append((rank: range.lowerBound == name.startIndex ? 0 : 1, path: path))
            } else if path.range(of: query, options: options) != nil { matches.append((rank: 2, path: path)) }
        }
        matches.sort { one, other in
            if one.rank != other.rank { return one.rank < other.rank }
            if one.path.count != other.path.count { return one.path.count < other.path.count }
            return one.path < other.path
        }
        return matches.map(\.path)
    }

    private func arrange() {
        var result: [Row] = []
        func add(_ folder: String, _ depth: Int) {
            for node in children[folder] ?? [] {
                result.append(Row(node: node, depth: depth))
                if node.folder, open.contains(node.id) { add(node.id, depth + 1) }
            }
        }
        add(root.path, 0)
        rows = result
    }

    private nonisolated static let most = 3_000

    private nonisolated static func list(_ folder: URL) async -> [FileNode] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let found = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) else { return [] }
        var nodes: [FileNode] = []
        for url in found where url.lastPathComponent != ".git" && url.lastPathComponent != ".DS_Store" {
            let values = try? url.resourceValues(forKeys: keys)
            let link = values?.isSymbolicLink == true, directory = values?.isDirectory == true
            nodes.append(FileNode(url: folder.appendingPathComponent(url.lastPathComponent), folder: directory && !link, link: link))
        }
        nodes.sort { one, other in
            if one.folder != other.folder { return one.folder }
            return one.name.localizedStandardCompare(other.name) == .orderedAscending
        }
        return Array(nodes.prefix(most))
    }
}
