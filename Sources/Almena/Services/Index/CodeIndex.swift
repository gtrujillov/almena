import CodeFacts
import Darwin
import Foundation

struct CodeMatch: Identifiable, Equatable, Sendable {
    let file: URL
    let path: String
    let symbol: FileFacts.Symbol
    var id: String { "\(path):\(symbol.line):\(symbol.name)" }
    var title: String { symbol.container.isEmpty ? symbol.name : "\(symbol.container).\(symbol.name)" }
}

/// The functions and types of a project. It stays in memory: Almena does not keep another copy of the code.
actor CodeIndex {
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

    private struct Entry {
        let stamp: Stamp
        /// `text` is the container and the name, ready to compare. The name begins at `start`.
        let symbols: [(symbol: FileFacts.Symbol, text: [UInt8], start: Int)]
    }

    private static let maxFiles = 30_000
    private let helper: IndexHelper
    private let git = Git()
    private var root: URL?
    private var entries: [String: Entry] = [:]
    private var last: Task<Void, Error>?

    init(helper: IndexHelper = IndexHelper()) { self.helper = helper }

    /// Reads only what has changed since the last time. Git says which files belong to the project.
    func refresh(_ folder: URL) async throws {
        let previous = last
        let task = Task {
            _ = await previous?.result
            try await update(folder)
        }
        last = task
        try await task.value
    }

    private func update(_ folder: URL) async throws {
        guard let found = await git.root(of: folder) else {
            root = nil
            entries = [:]
            return
        }
        let list = try await git.run(["ls-files", "-z", "--cached", "--others", "--exclude-standard"], in: found, limit: 64_000_000)
        let files = Set(list.split(separator: "\0").lazy.map(String.init).filter { CodeLanguage(path: $0) != nil }).sorted().prefix(Self.maxFiles)
        if root != found { entries = [:] }
        root = found
        var stamps: [String: Stamp] = [:]
        for file in files { stamps[file] = Stamp(found.path + "/" + file) }
        entries = entries.filter { stamps[$0.key] == $0.value.stamp }
        let pending = files.filter { stamps[$0] != nil && entries[$0] == nil }
        for facts in try await helper.read(pending, in: found) {
            guard let stamp = stamps[facts.path] else { continue }
            entries[facts.path] = Entry(stamp: stamp, symbols: facts.symbols.map {
                let container = Self.fold($0.container + ".")
                return ($0, container + Self.fold($0.name), container.count)
            })
        }
    }

    /// Every word must appear in the name. The closest names go first.
    func search(_ query: String, limit: Int = 20) -> [CodeMatch] {
        let words = query.split(whereSeparator: \.isWhitespace).map { Self.fold(String($0)) }
        guard let root, let first = words.first, words.reduce(0, { $0 + $1.count }) > 1 else { return [] }
        var found: [(score: Int, path: String, index: Int)] = []
        for (path, entry) in entries {
            for (index, item) in entry.symbols.enumerated() where words.allSatisfy({ Self.position(of: $0, in: item.text) != nil }) {
                let name = item.text.count - item.start
                let place = Self.position(of: first, in: item.text, from: item.start)
                let score = place == 0 ? (name == first.count ? 0 : 1) : place == nil ? 3 : 2
                found.append((score * 1000 + min(name, 999), path, index))
            }
        }
        return found.sorted { ($0.score, $0.path, $0.index) < ($1.score, $1.path, $1.index) }.prefix(limit).compactMap { item in
            entries[item.path].map { CodeMatch(file: root.appendingPathComponent(item.path), path: item.path, symbol: $0.symbols[item.index].symbol) }
        }
    }

    /// Runs over every name at each key, so it compares bytes.
    private static func position(of word: [UInt8], in text: [UInt8], from start: Int = 0) -> Int? {
        text.withUnsafeBytes { text in
            guard let base = text.baseAddress, let found = memmem(base + start, text.count - start, word, word.count) else { return nil }
            return UnsafeRawPointer(found) - (base + start)
        }
    }

    private static func fold(_ text: String) -> [UInt8] { Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).utf8) }
}
