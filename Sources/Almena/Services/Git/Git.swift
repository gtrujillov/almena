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
    /// Whether the user has allowed the programs that a repository brings.
    var allows: @Sendable (RepositoryPrograms) -> Bool = { GitTrust().allows($0) }
    // Repository configuration must not run programs just because Almena looks at it.
    private static let guards = ["-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "core.quotepath=off"]

    @discardableResult
    func run(_ arguments: [String], in folder: URL, limit: Int = 4_000_000, extra: [String: String] = [:]) async throws -> String {
        if let command = arguments.first(where: { !$0.hasPrefix("-") && !$0.contains("=") }), Self.touching.contains(command) { try await check(folder) }
        return try await withCheckedThrowingContinuation { answer in
            Self.line.addOperation { answer.resume(with: Result { try execute(arguments, in: folder, limit: limit, extra: extra) }) }
        }
    }

    /// Git makes its thread wait. A few of their own leave the shared ones free for the rest of the app.
    private static let line: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 6
        queue.qualityOfService = .userInitiated
        return queue
    }()

    private func execute(_ arguments: [String], in folder: URL, limit: Int, extra: [String: String]) throws -> String {
        let process = Process(), output = Pipe(), errors = Pipe()
        process.executableURL = executable
        process.arguments = Self.guards + arguments
        process.currentDirectoryURL = folder
        process.environment = ProcessInfo.processInfo.environment.merging([
            "GIT_OPTIONAL_LOCKS": "0", "GIT_NO_LAZY_FETCH": "1", "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C"
        ]) { _, new in new }.merging(extra) { _, new in new }
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let done = DispatchSemaphore(value: 0)
        var problem = Data()
        // Not from the shared threads: if all of them were waiting here, none would be left to read this.
        Thread.detachNewThread {
            problem = errors.fileHandleForReading.readDataToEndOfFile()
            done.signal()
        }
        var data = Data()
        var truncated = false
        while let chunk = try output.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            data.append(chunk)
            if data.count > limit { truncated = true; process.terminate(); break }
        }
        done.wait()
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
    func version(of folder: URL) async -> String? {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("almena-version-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: store) }
        return try? await Snapshots(store: store, git: self).take(in: folder)
    }

    /// The commit where this content is, or the one it starts from if part of it is not committed.
    func code(in folder: URL, version: String?) async -> ProofReport.Code? {
        guard let version, let root = await root(of: folder),
              let answer = try? await run(["rev-parse", "--short", "HEAD"], in: root),
              let tree = try? await run(["rev-parse", "HEAD^{tree}"], in: root) else { return nil }
        return ProofReport.Code(commit: answer.trimmingCharacters(in: .whitespacesAndNewlines),
                                complete: tree.trimmingCharacters(in: .whitespacesAndNewlines) == version)
    }

    func isClean(_ folder: URL) async -> Bool {
        (try? await run(["status", "--porcelain"], in: folder))?.isEmpty == true
    }

    /// Without --force, Git itself refuses to remove work that is not committed.
    func remove(_ worktree: Worktree) async throws {
        try await run(["worktree", "remove", worktree.folder.path], in: worktree.repository)
    }

    /// The branch goes too only if it has nothing of its own: -d refuses otherwise.
    func discard(_ worktree: Worktree) async {
        guard (try? await remove(worktree)) != nil else { return }
        _ = try? await run(["branch", "-d", worktree.branch], in: worktree.repository)
    }

    /// Ignored files that the project wants in every copy, such as .env, listed in .worktreeinclude.
    func included(in root: URL) async -> [String] {
        let list = root.appendingPathComponent(".worktreeinclude")
        guard FileManager.default.fileExists(atPath: list.path),
              let text = try? await run(["ls-files", "--others", "--ignored", "--exclude-from=\(list.path)", "--directory", "-z"], in: root) else { return [] }
        var result: [String] = []
        let names = text.split(separator: "\0").map(String.init)
        for start in stride(from: 0, to: names.count, by: 200) {
            // Only what Git ignores: the rest is already in the copy, or it is work in progress.
            let some = Array(names[start..<min(start + 200, names.count)])
            let ignored = Set(((try? await run(["check-ignore", "--"] + some, in: root)) ?? "").split(separator: "\n").map(String.init))
            result += some.filter(ignored.contains)
        }
        return result.filter { name in !result.contains { $0 != name && $0.hasSuffix("/") && name.hasPrefix($0) } }
    }

    func copy(_ names: [String], from root: URL, to target: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            for name in names {
                let origin = root.appendingPathComponent(name), copy = target.appendingPathComponent(name)
                guard !FileManager.default.fileExists(atPath: copy.path) else { continue }
                try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: origin, to: copy)
            }
        }.value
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
