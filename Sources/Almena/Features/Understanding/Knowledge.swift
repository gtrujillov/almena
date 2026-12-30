import CryptoKit
import Foundation
import Observation

/// What a person wrote about a change, in their own words.
struct Explanation: Codable, Equatable, Identifiable {
    var id: UUID
    var text: String
    var files: [String]
    var date = Date.now
}

/// What you know about a project. It stays on this Mac, and no agent receives it.
@MainActor @Observable
final class Book {
    struct Pages: Codable, Equatable {
        /// The content of each file when you reviewed it.
        var reviewed: [String: String] = [:]
        var explanations: [Explanation] = []
        /// The code of each function when you last looked at it. If you never did, as it was before an agent changed it.
        var seen: [String: String] = [:]

        init() {}
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            reviewed = try values.decode([String: String].self, forKey: .reviewed)
            explanations = try values.decode([Explanation].self, forKey: .explanations)
            // It is not in what the first versions saved.
            seen = try values.decodeIfPresent([String: String].self, forKey: .seen) ?? [:]
        }
    }

    nonisolated static let root = URL.applicationSupportDirectory.appendingPathComponent("Almena/Knowledge")
    private(set) var pages: Pages
    private let file: URL
    /// The copies of a repository share the same one.
    private static var open: [URL: Book] = [:]

    static func at(_ file: URL) -> Book {
        if let known = open[file] { return known }
        let fresh = Book(file)
        open[file] = fresh
        return fresh
    }

    init(_ file: URL) {
        self.file = file
        pages = Pages()
        guard let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode(Pages.self, from: data) { pages = saved } else {
            // Something that you wrote is never replaced because it could not be read.
            try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("damaged-\(Int(Date.now.timeIntervalSince1970))"))
        }
    }

    func change(_ action: (inout Pages) -> Void) {
        let before = pages
        action(&pages)
        guard pages != before else { return }
        if pages == Pages() { try? FileManager.default.removeItem(at: file); return }
        guard let data = try? JSONEncoder().encode(pages) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

/// The book of the repository of a folder, compared with the files as they are now.
@MainActor @Observable
final class Knowledge {
    enum State { case reviewed, different }

    let folder: URL
    /// Paths are written from here, so they are the same in every copy of the repository.
    private(set) var root: URL
    private(set) var book: Book?
    /// Only the files that you have reviewed at some moment.
    private(set) var states: [String: State] = [:]
    private var inside = ""
    private let store: URL
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(folder: URL, store: URL = Book.root) {
        self.folder = folder.standardizedFileURL
        self.store = store
        root = self.folder
    }

    func load() async {
        if loading == nil {
            loading = Task {
                let git = Git()
                var home = folder.path
                if let top = await git.root(of: folder), let prefix = try? await git.run(["rev-parse", "--show-prefix"], in: folder),
                   let common = try? await git.run(["rev-parse", "--path-format=absolute", "--git-common-dir"], in: folder) {
                    root = top
                    inside = prefix.trimmingCharacters(in: .newlines)
                    home = common.trimmingCharacters(in: .newlines)
                }
                book = Book.at(store.appendingPathComponent(Self.digest(Data(home.utf8)) + ".json"))
            }
        }
        await loading?.value
    }

    func refresh() async {
        await load()
        guard let known = book?.pages.reviewed else { return }
        let prints = await Self.prints(Array(known.keys), in: root)
        // It could have been marked meanwhile.
        guard !Task.isCancelled, known == book?.pages.reviewed else { return }
        let next = known.reduce(into: [String: State]()) { $0[$1.key] = prints[$1.key] == $1.value ? .reviewed : .different }
        if next != states { states = next }
    }

    /// The path from the top of the repository, or nil if it is outside.
    func place(_ path: String) -> String? {
        for base in [folder.path, folder.resolvingSymlinksInPath().path] where path.hasPrefix(base + "/") { return inside + path.dropFirst(base.count + 1) }
        for base in [root.path, root.resolvingSymlinksInPath().path] where path.hasPrefix(base + "/") { return String(path.dropFirst(base.count + 1)) }
        return nil
    }

    func url(_ place: String) -> URL { root.appendingPathComponent(place) }

    /// `print` is the content that was on screen, not the one of this moment.
    func mark(_ place: String, print: String?) {
        book?.change { $0.reviewed[place] = print }
        states[place] = print.map { _ in .reviewed }
    }

    // MARK: Functions

    /// It is not as you last saw it. In a file that you have reviewed, you have seen everything.
    func waits(_ change: FunctionChange) -> Bool { book?.pages.seen[change.id] != change.after && states[change.path] != .reviewed }

    /// Of the whole project, only what changed with an agent or what you looked at one day: the rest is not known.
    func waits(_ function: Survey.Function) -> Bool {
        guard let last = book?.pages.seen[function.id] else { return false }
        return last != function.print && states[function.path] != .reviewed
    }

    /// Remembers how the functions were before the task, and what you have seen by reviewing its file.
    func meet(_ changes: [FunctionChange]) {
        book?.change { pages in
            for change in changes {
                if states[change.path] == .reviewed { pages.seen[change.id] = change.after } else if pages.seen[change.id] == nil { pages.seen[change.id] = change.before }
            }
        }
    }

    func look(_ id: String, print: String) { book?.change { $0.seen[id] = print } }

    /// Without text, the explanation is deleted.
    func explain(_ id: UUID, _ text: String, files: [String]) {
        let text = String(text.prefix(4_000))
        let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        book?.change { pages in
            guard let index = pages.explanations.firstIndex(where: { $0.id == id }) else {
                if !empty { pages.explanations.append(Explanation(id: id, text: text, files: files)) }
                return
            }
            if empty { pages.explanations.remove(at: index); return }
            if pages.explanations[index].text != text { pages.explanations[index].date = .now }
            pages.explanations[index].text = text
            pages.explanations[index].files = files
        }
    }

    func explanation(_ id: UUID) -> Explanation? { book?.pages.explanations.first { $0.id == id } }

    /// The newest first.
    func explanations(of place: String) -> [Explanation] {
        (book?.pages.explanations ?? []).filter { $0.files.contains(place) }.sorted { $0.date > $1.date }
    }

    // MARK: Content

    nonisolated static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// With `before`, a file that has changed since then is left out: what was read could be older.
    nonisolated static func prints(_ places: [String], in root: URL, before: Date? = nil) async -> [String: String] {
        await Task.detached(priority: .utility) {
            var result: [String: String] = [:]
            for place in places { result[place] = print(root.appendingPathComponent(place), before: before) }
            return result
        }.value
    }

    private nonisolated static func print(_ url: URL, before: Date?) -> String? {
        guard let facts = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return FileManager.default.fileExists(atPath: url.path) ? nil : "deleted"
        }
        if let before, let date = facts[.modificationDate] as? Date, date >= before { return nil }
        switch facts[.type] as? FileAttributeType {
        case .typeSymbolicLink: return (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)).map { "link " + digest(Data($0.utf8)) }
        case .typeRegular:
            guard (facts[.size] as? Int ?? .max) <= 64_000_000 else { return nil }
            return (try? Data(contentsOf: url)).map(digest)
        default: return nil
        }
    }
}
