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

    /// How much bigger or smaller the drawing is. Without a value it takes what can be read well.
    var zoom: Double?
    /// What is on the screen now, and what would show all of it.
    @ObservationIgnored var shown = 1.0
    @ObservationIgnored var whole = 1.0
    static let zooms = 0.25...3.0

    func zoom(by factor: Double) { zoom = min(Self.zooms.upperBound, max(min(Self.zooms.lowerBound, whole), (zoom ?? shown) * factor)) }
    func zoomToFit() { zoom = min(1.5, whole) }

    /// The code of a function, with what has changed in its place.
    func code(of node: Flow.Node, _ examiner: Examiner, _ snapshots: Snapshots) async -> [CodeRow] {
        guard let origin = examiner.origin, let version = examiner.version, let root = await snapshots.git.root(of: folder),
              let extra = try? await snapshots.environment(for: root),
              let text = try? await snapshots.text(node.path, at: node.role == .removed ? origin : version, in: root, extra: extra) else { return [] }
        return Self.rows(text, node, examiner.changes.first { $0.path == node.path || $0.previous == node.path })
    }

    nonisolated static func rows(_ text: String, _ node: Flow.Node, _ change: FileChange?) -> [CodeRow] {
        let lines = text.components(separatedBy: "\n")
        guard node.line >= 1, node.line <= lines.count, node.end >= node.line else { return [] }
        let numbers = node.line...min(node.end, lines.count)
        if node.role == .removed { return numbers.map { CodeRow(number: $0, kind: .removed, text: lines[$0 - 1]) } }
        var gone: [Int: [CodeRow]] = [:], new: Set<Int> = [], waiting: [CodeRow] = [], last = 0
        for line in change?.lines ?? [] {
            if line.kind == .removed { waiting.append(CodeRow(line)); continue }
            // What was removed goes before the line that follows it.
            if !waiting.isEmpty { gone[line.new ?? last + 1, default: []] += waiting; waiting = [] }
            if let number = line.new { last = number; if line.kind == .added { new.insert(number) } }
        }
        if !waiting.isEmpty { gone[last + 1, default: []] += waiting }
        return numbers.flatMap { number in
            // Before the first line there is another function.
            (number == numbers.lowerBound && !new.contains(number) ? [] : gone[number] ?? []) + [CodeRow(number: number, kind: new.contains(number) ? .added : .same, text: lines[number - 1])]
        }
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
        guard !changes.isEmpty else { return (FlowChart(), false) }

        let list = try await git.run(["ls-files", "-z", "--cached", "--others", "--exclude-standard"], in: root, limit: 64_000_000)
        let names = Set(list.split(separator: "\0").lazy.map(String.init))
        guard !changed.isEmpty else {
            return (FlowChart(before: [], after: [], changed: paths, architecture: Architecture(paths: names.union(paths))), false)
        }
        let files = names.filter(IndexOrder.reads).sorted().prefix(Self.most)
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
        // What is gone also had its part.
        let architecture = Architecture(paths: names.union(paths).union(before.keys), facts: old + same + new)
        let chart = FlowChart(before: same + old, after: same + new, changed: paths, architecture: architecture,
                          moved: Dictionary(changed.compactMap { change in change.previous.map { ($0, change.path) } }) { one, _ in one })
        // A file far from the change that cannot be understood says nothing about this drawing.
        let drawn = Set(chart.flows.flatMap { $0.nodes.map(\.path) })
        return (chart, missing || (old + new).contains(where: \.partial) || same.contains { $0.partial && drawn.contains($0.path) })
    }
}
