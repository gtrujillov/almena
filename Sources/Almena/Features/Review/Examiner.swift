import Foundation
import Observation

/// What changed since the task began, committed or not, and what deserves a look. The review, the list and the report read the same.
@MainActor @Observable
final class Examiner {
    enum State: Equatable {
        case pending
        case done(partial: Bool)
        case failed(String)
    }

    private(set) var state = State.pending
    private(set) var findings: [Finding] = []
    private(set) var changes: [FileChange] = []
    /// The content of the files that it describes.
    private(set) var version: String?
    /// The files as they were when the task began.
    private(set) var origin: String?
    /// Files, not reasons: one file with two reasons is one place to look at.
    var places: Int { Set(findings.map(\.path)).count }

    /// Work without a commit from before the task, which is not in what it compares.
    var skipsEarlierWork: Bool { base == nil && history.start != nil && history.unclean }

    private let history: History
    private let base: String?
    @ObservationIgnored private var seen: (from: String, to: String, commands: [String])?
    @ObservationIgnored private var wanted: [String]?
    @ObservationIgnored private var reader: Task<Void, Never>?

    /// `base` is the commit where a separate copy began.
    init(history: History, base: String? = nil) {
        self.history = history
        self.base = base
    }

    /// Several requests in a row become one more reading, not a queue.
    func refresh(commands: [String]) async {
        wanted = commands
        if reader == nil {
            reader = Task {
                while let commands = wanted { wanted = nil; await read(commands) }
                reader = nil
            }
        }
        await reader?.value
    }

    private func read(_ commands: [String]) async {
        await history.settled()
        let git = Git(), snapshots = history.snapshots, folder = history.folder
        do {
            guard let root = await git.root(of: folder) else { throw Git.Failure(message: L("This folder is not a Git repository.")) }
            let now = try await snapshots.take(in: folder)
            // Without messages yet, the last commit is the only thing to compare with.
            var from = base ?? history.start ?? "HEAD"
            if (try? await git.run(["rev-parse", "--verify", "--quiet", "HEAD"], in: root)) == nil, from == "HEAD" { from = "4b825dc642cb6eb9a060e54bf8d69288fbee4904" }
            if from == "HEAD" { from = try await git.run(["rev-parse", "HEAD"], in: root).trimmingCharacters(in: .whitespacesAndNewlines) }
            if let seen, seen == (from, now, commands), case .done = state { return }
            let inside = try await git.run(["rev-parse", "--show-prefix"], in: folder).trimmingCharacters(in: .newlines)
            let found = try await Findings.find(from: from, to: now, in: root, inside: inside, commands: commands, snapshots: snapshots)
            seen = (from, now, commands)
            version = now
            origin = from
            if changes != found.changes { changes = found.changes }
            findings = found.items
            state = .done(partial: found.partial || history.late && base == nil)
        } catch {
            seen = nil; version = nil; origin = nil; changes = []; findings = []
            state = .failed(error.localizedDescription)
        }
    }
}
