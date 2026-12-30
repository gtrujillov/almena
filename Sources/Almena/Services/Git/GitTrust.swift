import CryptoKit
import Foundation

extension Git {
    /// A setting of the repository itself that makes Git run a program.
    struct RepositoryProgram: Equatable, Sendable {
        var name: String
        var command: String
    }

    struct RepositoryPrograms: Equatable, Sendable {
        var repository: String
        var programs: [RepositoryProgram]
    }

    struct Untrusted: LocalizedError {
        var errorDescription: String? {
            L("This repository brings programs that Git would run. Almena does not look at its changes until you allow them.")
        }
    }

    /// Only these read or write the content of the files, which is when Git runs those programs.
    static let touching: Set = ["add", "checkout-index", "diff", "status", "worktree"]

    /// The settings that come inside the repository. The ones of the user are theirs, so they do not count.
    func programs(in folder: URL) async throws -> [RepositoryProgram] {
        let text: String
        do { text = try await run(["config", "--show-scope", "--null", "--list"], in: folder) }
        catch let failure as Failure {
            // Outside a repository there is nothing to run.
            guard await root(of: folder) != nil else { return [] }
            throw failure
        }
        let fields = text.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        var found: [RepositoryProgram] = []
        for index in stride(from: 0, to: fields.count - 1, by: 2) where ["local", "worktree"].contains(fields[index]) {
            let parts = fields[index + 1].split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let program = RepositoryProgram(name: parts[0], command: parts.count > 1 ? parts[1] : "")
            if Self.runs(program) { found.append(program) }
        }
        return found
    }

    private static let largeFiles = ["clean": "git-lfs clean -- %f", "smudge": "git-lfs smudge -- %f", "process": "git-lfs filter-process"]

    static func runs(_ setting: RepositoryProgram) -> Bool {
        // Git writes sections and keys in lowercase. What is between them keeps its case.
        let name = setting.name, key = name.split(separator: ".").last.map(String.init) ?? ""
        guard !setting.command.isEmpty else { return false }
        if name.hasPrefix("filter.") {
            guard largeFiles[key] != nil else { return false }
            return !(name == "filter.lfs.\(key)" && setting.command == largeFiles[key])
        }
        return name.hasPrefix("lfs.customtransfer.") && ["path", "args"].contains(key) || name.hasPrefix("lfs.extension.") && ["clean", "smudge"].contains(key)
    }

    func check(_ folder: URL) async throws {
        let found = try await programs(in: folder)
        guard !found.isEmpty else { return }
        guard allows(await identify(found, in: folder)) else { throw Untrusted() }
    }

    /// The copies of a repository share its settings, so they share the permission.
    func identify(_ found: [RepositoryProgram], in folder: URL) async -> RepositoryPrograms {
        let path = try? await run(["rev-parse", "--path-format=absolute", "--git-common-dir"], in: folder)
        return RepositoryPrograms(repository: path?.trimmingCharacters(in: .newlines) ?? folder.path, programs: found)
    }
}

/// What the user has allowed. If a program changes, the permission no longer counts.
struct GitTrust: Sendable {
    var suite: String?
    private var defaults: UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }
    private static let key = "repositoryPrograms"

    private func mark(_ found: Git.RepositoryPrograms) -> String {
        let text = found.programs.map { "\($0.name)\n\($0.command)" }.joined(separator: "\0")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func allows(_ found: Git.RepositoryPrograms) -> Bool {
        (defaults.dictionary(forKey: Self.key) as? [String: String])?[found.repository] == mark(found)
    }

    func allow(_ found: Git.RepositoryPrograms) {
        var all = defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
        all[found.repository] = mark(found)
        defaults.set(all, forKey: Self.key)
    }
}
