import Foundation
import Observation

/// How the files were just before a message to the agent.
struct Moment: Codable, Hashable, Identifiable {
    var id = UUID()
    var tree: String
    var label: String
    var date = Date.now
    /// Taken before going back, so that going back can also be undone.
    var returned = false
}

struct SavedHistory: Codable, Equatable {
    var id: UUID
    /// The files before the first message. Unlike the moments, it is never replaced.
    var start: String?
    /// There was work without a commit already.
    var unclean: Bool?
    var moments: [Moment]
}

/// The time machine of one session. It works the same with any agent and never calls one.
@MainActor @Observable
final class History {
    static let limit = 60
    nonisolated static let root = URL.applicationSupportDirectory.appendingPathComponent("Almena/Snapshots")

    let id: UUID
    let folder: URL
    private(set) var moments: [Moment]
    private(set) var start: String?
    private(set) var unclean: Bool
    /// The first photograph could not be taken, so what happened before the next one is unknown.
    private(set) var late = false
    private(set) var returning = false
    @ObservationIgnored let snapshots: Snapshots
    @ObservationIgnored var changed: (() -> Void)?
    @ObservationIgnored private var last: Task<Void, Never>?

    init(folder: URL, saved: SavedHistory? = nil, root: URL = History.root) {
        self.folder = folder
        id = saved?.id ?? UUID()
        moments = saved?.moments ?? []
        start = saved?.start ?? saved?.moments.first { !$0.returned }?.tree
        unclean = saved?.unclean ?? false
        snapshots = Snapshots(store: root.appendingPathComponent(id.uuidString))
    }

    var saved: SavedHistory? { moments.isEmpty ? nil : SavedHistory(id: id, start: start, unclean: unclean, moments: moments) }

    /// In order, one at a time.
    @discardableResult
    func mark(_ text: String) -> Task<Void, Never> {
        let previous = last
        let line = text.split(whereSeparator: \.isNewline).first.map { String($0.prefix(140)) } ?? L("Message in the terminal")
        let date = Date.now
        let next = Task {
            await previous?.value
            guard let tree = try? await snapshots.take(in: folder) else { late = late || start == nil; return }
            if start == nil {
                let commit = try? await snapshots.git.run(["rev-parse", "HEAD^{tree}"], in: folder)
                unclean = commit.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) != tree } ?? false
                start = tree
            }
            add(Moment(tree: tree, label: line, date: date))
        }
        last = next
        return next
    }

    /// Once the photographs that were asked for are taken.
    func settled() async { await last?.value }

    private func add(_ moment: Moment) {
        // The previous message did not change any file: there is nothing there to go back to.
        if let latest = moments.last, latest.tree == moment.tree, !latest.returned { moments.removeLast() }
        moments.append(moment)
        if moments.count > Self.limit { moments.removeFirst(moments.count - Self.limit) }
        changed?()
    }

    /// What happened between this message and the next one, or until now.
    func changes(during moment: Moment) async throws -> [FileChange] {
        guard let index = moments.firstIndex(where: { $0.id == moment.id }) else { return [] }
        let end = index + 1 < moments.count ? moments[index + 1].tree : try await snapshots.take(in: folder)
        return try await snapshots.changes(in: folder, from: moment.tree, to: end)
    }

    func goBack(to moment: Moment) async throws {
        guard !returning else { return }
        returning = true
        defer { returning = false }
        await last?.value
        let now = try await snapshots.take(in: folder)
        guard now != moment.tree else { return }
        add(Moment(tree: now, label: L("Before going back"), returned: true))
        try await snapshots.restore(moment.tree, over: now, in: folder)
    }

    func forget() {
        last?.cancel()
        try? FileManager.default.removeItem(at: snapshots.store)
    }
}
