import Foundation

struct Worktree: Codable, Hashable {
    let repository: URL
    let folder: URL
    let branch: String
    /// Commit where the task began. Changes are compared with it, even after the agent commits.
    let base: String
}

struct Git: Sendable {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    var executable = URL(fileURLWithPath: "/usr/bin/git")
    // Repository configuration must not run programs just because Almena looks at it.
    private static let guards = ["-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "core.quotepath=off"]

    @discardableResult
    func run(_ arguments: [String], in folder: URL, limit: Int = 4_000_000, extra: [String: String] = [:]) async throws -> String {
        try await Task.detached(priority: .userInitiated) { try execute(arguments, in: folder, limit: limit, extra: extra) }.value
    }

    private func execute(_ arguments: [String], in folder: URL, limit: Int, extra: [String: String]) throws -> String {
        let process = Process(), output = Pipe(), errors = Pipe()
        process.executableURL = executable
        process.arguments = Self.guards + arguments
        process.currentDirectoryURL = folder
        process.environment = ProcessInfo.processInfo.environment.merging([
            "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C"
        ]) { _, new in new }.merging(extra) { _, new in new }
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let group = DispatchGroup()
        var problem = Data()
        group.enter()
        DispatchQueue.global().async {
            problem = errors.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        var data = Data()
        var truncated = false
        while let chunk = try output.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            data.append(chunk)
            if data.count > limit { truncated = true; process.terminate(); break }
        }
        group.wait()
        process.waitUntilExit()
        guard truncated || process.terminationStatus == 0 else {
            let text = String(decoding: problem, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure(message: text.isEmpty ? L("Git could not complete the operation.") : text)
        }
        return String(decoding: data, as: UTF8.self)
    }

    func root(of folder: URL) async -> URL? {
        guard let path = try? await run(["rev-parse", "--show-toplevel"], in: folder) else { return nil }
        return URL(fileURLWithPath: path.trimmingCharacters(in: .newlines))
    }

    static func slug(_ text: String) -> String {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
        let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        var result = ""
        for word in words.prefix(6) where result.count + word.count < 40 {
            result += (result.isEmpty ? "" : "-") + word
        }
        return result.isEmpty ? "task" : result
    }

    func addWorktree(for folder: URL, name: String) async throws -> Worktree {
        guard let root = await root(of: folder) else {
            throw Failure(message: L("This folder is not a Git repository."))
        }
        guard let head = try? await run(["rev-parse", "HEAD"], in: root) else {
            throw Failure(message: L("Create a first commit before using a separate worktree."))
        }
        let parent = root.deletingLastPathComponent().appendingPathComponent("\(root.lastPathComponent)-worktrees")
        let slug = Self.slug(name)
        for number in 1...99 {
            let label = number == 1 ? slug : "\(slug)-\(number)"
            let target = parent.appendingPathComponent(label)
            let branch = "almena/\(label)"
            let taken = (try? await run(["show-ref", "--verify", "--quiet", "refs/heads/\(branch)"], in: root)) != nil
            guard !taken, !FileManager.default.fileExists(atPath: target.path) else { continue }
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            try await run(["worktree", "add", "-b", branch, target.path, "HEAD"], in: root)
            return Worktree(repository: root, folder: target, branch: branch,
                            base: head.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        throw Failure(message: L("Choose another name for the task."))
    }

    /// Identifies the content of the files, committed or not: a commit does not change it, one edited line does.
    /// It works on copies, so neither the index nor the objects of the repository change.
    func version(of folder: URL) async -> String? {
        guard let root = await root(of: folder),
              let paths = try? await run(["rev-parse", "--path-format=absolute", "--git-path", "index", "--git-path", "objects"], in: root)
        else { return nil }
        let lines = paths.split(separator: "\n").map(String.init)
        guard lines.count == 2 else { return nil }
        let files = FileManager.default
        let copy = files.temporaryDirectory.appendingPathComponent("almena-version-\(UUID().uuidString)")
        defer { try? files.removeItem(at: copy) }
        do {
            try files.createDirectory(at: copy.appendingPathComponent("objects"), withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
            let index = copy.appendingPathComponent("index").path
            // Starting from the real index avoids reading again the files that have not changed.
            if files.fileExists(atPath: lines[0]) { try files.copyItem(atPath: lines[0], toPath: index) }
            let extra = ["GIT_INDEX_FILE": index, "GIT_OBJECT_DIRECTORY": copy.appendingPathComponent("objects").path,
                         "GIT_ALTERNATE_OBJECT_DIRECTORIES": lines[1]]
            try await run(["-c", "advice.addEmbeddedRepo=false", "add", "-A", "--", "."], in: root, extra: extra)
            return try await run(["write-tree"], in: root, extra: extra).trimmingCharacters(in: .whitespacesAndNewlines)
        } catch { return nil }
    }

    func isClean(_ folder: URL) async -> Bool {
        (try? await run(["status", "--porcelain"], in: folder))?.isEmpty == true
    }

    /// Without --force, Git itself refuses to remove work that is not committed.
    func remove(_ worktree: Worktree) async throws {
        try await run(["worktree", "remove", worktree.folder.path], in: worktree.repository)
    }

    func changes(in folder: URL, since base: String?) async throws -> [FileChange] {
        guard let root = await root(of: folder) else {
            throw Failure(message: L("This folder is not a Git repository."))
        }
        var start = base ?? "HEAD"
        if (try? await run(["rev-parse", "--verify", "--quiet", "\(start)^{commit}"], in: root)) == nil {
            start = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
        }
        let text = try await run(["diff", "--no-color", "--no-ext-diff", "--no-textconv", "-M",
                                  "--src-prefix=a/", "--dst-prefix=b/", start, "--"], in: root)
        var changes = FileChange.parse(text)
        let fresh = try await run(["ls-files", "--others", "--exclude-standard", "-z"], in: root)
        for path in fresh.split(separator: "\0").prefix(200) {
            changes.append(.untracked(String(path), in: root))
        }
        return changes.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}
