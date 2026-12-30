import CodeFacts
import Darwin
import Foundation
import Observation

/// Draws the flow of what changed since the task began. It reads the code on this Mac and never talks to an agent.
@MainActor @Observable
final class FlowReader {
    enum State: Equatable { case pending, done, failed(String) }

    private(set) var state = State.pending
    private(set) var chart = FlowChart()
    /// Some file could not be understood, so something can be missing.
    private(set) var partial = false
    let folder: URL
    private let library: CodeLibrary
    @ObservationIgnored private var seen: [String] = []
    @ObservationIgnored private var last: Task<Void, Never>?

    init(folder: URL, helper: IndexHelper = IndexHelper()) {
        self.folder = folder
        library = CodeLibrary(helper: helper)
    }

    func refresh(_ examiner: Examiner, _ snapshots: Snapshots) async {
        let previous = last
        let next = Task { await previous?.value; await read(examiner, snapshots) }
        last = next
        await next.value
    }

    private func read(_ examiner: Examiner, _ snapshots: Snapshots) async {
        guard let origin = examiner.origin, let version = examiner.version else {
            if case .failed(let reason) = examiner.state { state = .failed(reason) } else { state = .pending }
            chart = FlowChart()
            seen = []
            return
        }
        guard seen != [origin, version] else { return }
        do {
            let answer = try await library.chart(folder, from: origin, to: version, examiner.changes, snapshots)
            if chart != answer.chart { chart = answer.chart }
            partial = answer.partial
            state = .done
            seen = [origin, version]
        } catch {
            state = .failed((error as? Git.Failure)?.message ?? L("The program that reads the code did not start."))
            chart = FlowChart()
            seen = []
        }
    }
}

/// The facts of each file. They stay in memory, and only what has changed is read again.
actor CodeLibrary {
    private struct Stamp: Equatable {
        let seconds: Int, nanoseconds: Int, size: Int64, node: UInt64
        init?(_ path: String) {
            var info = stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
            size = info.st_size
            node = info.st_ino
        }
    }

    private static let most = 20_000, mostChanged = 400
    private let helper: IndexHelper
    private var entries: [String: (stamp: Stamp, facts: FileFacts)] = [:]

    init(helper: IndexHelper) { self.helper = helper }

    func chart(_ folder: URL, from origin: String, to version: String, _ changes: [FileChange], _ snapshots: Snapshots) async throws -> (chart: FlowChart, partial: Bool) {
        let git = snapshots.git
        guard let root = await git.root(of: folder) else { throw Git.Failure(message: "") }
        let changed = changes.filter { IndexOrder.reads($0.path) || IndexOrder.reads($0.previous ?? "") }.prefix(Self.mostChanged)
        let paths = changes.map(\.path)
        guard !changed.isEmpty else { return (FlowChart(before: [], after: [], changed: paths), false) }

        let list = try await git.run(["ls-files", "-z", "--cached", "--others", "--exclude-standard"], in: root, limit: 64_000_000)
        let files = Set(list.split(separator: "\0").lazy.map(String.init).filter(IndexOrder.reads)).sorted().prefix(Self.most)
        var stamps: [String: Stamp] = [:]
        for file in files { stamps[file] = Stamp(root.path + "/" + file) }
        entries = entries.filter { stamps[$0.key] == $0.value.stamp }
        for facts in try await helper.read(files.filter { stamps[$0] != nil && entries[$0] == nil }, in: root) {
            if let stamp = stamps[facts.path] { entries[facts.path] = (stamp, facts) }
        }

        // The same photographs that the review compares, so both tell the same.
        let extra = try await snapshots.environment(for: root)
        var before: [String: String] = [:], after: [String: String] = [:], missing = changes.count > Self.mostChanged
        for change in changed {
            let was = change.previous ?? change.path
            if change.kind != .added, IndexOrder.reads(was) {
                if let text = try? await snapshots.text(was, at: origin, in: root, extra: extra) { before[was] = text } else { missing = true }
            }
            if change.kind != .deleted, IndexOrder.reads(change.path) {
                if let text = try? await snapshots.text(change.path, at: version, in: root, extra: extra) { after[change.path] = text } else { missing = true }
            }
        }
        let same = entries.values.map(\.facts).filter { facts in !changed.contains { $0.path == facts.path || $0.previous == facts.path } }
        let old = try await helper.read(before.keys.sorted(), in: root, texts: before), new = try await helper.read(after.keys.sorted(), in: root, texts: after)
        let doubtful = missing || (old + new).contains(where: \.partial) || same.contains(where: \.partial)
        return (FlowChart(before: same + old, after: same + new, changed: paths), doubtful)
    }
}
