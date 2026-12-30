import Foundation

/// Compares two versions of a project, looking for what makes a result less trustworthy.
struct Findings: Sendable {
    var changes: [FileChange] = []
    var items: [Finding] = []
    /// Some file was too large to read, so there could be more.
    var partial = false

    private static let most = 400

    private struct Pair: Sendable {
        var path: String
        var old: TestReading, new: TestReading
        /// The whole file was deleted.
        var gone: Bool
    }

    /// `inside` is the folder where the commands run, seen from the root of the repository.
    static func find(from old: String, to new: String, in root: URL, inside: String = "", commands: [String], snapshots: Snapshots) async throws -> Findings {
        let answer = try await snapshots.compare(in: root, from: old, to: new)
        var result = Findings(changes: answer.changes, partial: !answer.whole)
        var reasons: [String: Set<Attention>] = [:], details: [String: [Attention: [Finding.Detail]]] = [:]
        for change in answer.changes { reasons[change.path] = Attention.reasons(change) }

        let extra = try await snapshots.environment(for: root)
        @Sendable func before(_ change: FileChange) async throws -> String? {
            change.kind == .added ? "" : try await snapshots.text(change.previous ?? change.path, at: old, in: root, extra: extra)
        }
        @Sendable func after(_ change: FileChange) async throws -> String? {
            change.kind == .deleted ? "" : try await snapshots.text(change.path, at: new, in: root, extra: extra)
        }

        // How the project is checked.
        var words = Set(commands.flatMap(Self.words))
        for change in answer.changes where (change.path as NSString).lastPathComponent == "package.json" {
            guard let one = try await before(change), let two = try await after(change) else { result.partial = true; continue }
            let kinds = Self.package(one, two)
            // A new package has nothing to compare with.
            reasons[change.path]?.formUnion(change.kind == .added ? kinds.subtracting([.checks]) : kinds)
        }
        if commands.contains(where: { ["npm", "pnpm", "yarn", "bun", "npx"].contains($0.split(separator: " ").first.map(String.init) ?? "") }),
           let text = try? await snapshots.text(inside + "package.json", at: old, in: root, extra: extra),
           let scripts = (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])?["scripts"] as? [String: Any] {
            words.formUnion(scripts.values.compactMap { $0 as? String }.flatMap(Self.words))
        }
        for change in answer.changes where change.kind != .added {
            if words.contains(where: { inside + $0 == change.previous ?? change.path }) { reasons[change.path]?.insert(.checks) }
        }

        // What the tests check. Something that moved to another file is still checked.
        let tests = answer.changes.filter { Attention.isTest($0.path) || Attention.isTest($0.previous ?? $0.path) }
        if tests.count > most { result.partial = true }
        // Several at a time: each one waits for Git.
        let readings = try await withThrowingTaskGroup(of: (Int, Pair?).self) { group in
            for (index, change) in tests.prefix(most).enumerated() {
                group.addTask {
                    guard !change.binary, let one = try await before(change), let two = try await after(change) else { return (index, nil) }
                    let was = change.previous ?? change.path
                    return (index, Pair(path: change.path, old: TestReading(Attention.isTest(was) ? one : "", path: was),
                                        new: TestReading(Attention.isTest(change.path) ? two : "", path: change.path), gone: change.kind == .deleted))
                }
            }
            var found: [(Int, Pair?)] = []
            for try await one in group { found.append(one) }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
        if readings.count(where: { $0 != nil }) < readings.count { result.partial = true }
        let pairs = readings.compactMap { $0 }
        var lost: [[TestReading.Assertion]] = [], gained: [[TestReading.Assertion]] = []
        for pair in pairs {
            lost.append(Self.subtract(pair.old.assertions, pair.new.assertions))
            gained.append(Self.subtract(pair.new.assertions, pair.old.assertions))
        }
        for one in pairs.indices {
            for other in pairs.indices where one != other {
                let moved = Self.subtract(lost[one], Self.subtract(lost[one], gained[other]))
                guard !moved.isEmpty else { continue }
                lost[one] = Self.subtract(lost[one], moved)
                gained[other] = Self.subtract(gained[other], moved)
            }
        }
        var spare = pairs.map { max(0, $0.new.tests - $0.old.tests) }.reduce(0, +)
        for (index, pair) in pairs.enumerated() {
            var removed: [Finding.Detail] = [], changed: [Finding.Detail] = []
            for old in lost[index] {
                if let place = Self.closest(old, in: gained[index]) { changed.append(.init(old: old.text, new: gained[index].remove(at: place).text)) }
                else { removed.append(.init(old: old.text)) }
            }
            var fewer = max(0, pair.old.tests - pair.new.tests)
            let moved = min(fewer, spare)
            fewer -= moved; spare -= moved
            // A language that it cannot read: at least, say that the file is gone.
            let unread = pair.gone && pair.old.tests == 0 && pair.old.assertions.isEmpty
            if !removed.isEmpty || fewer > 0 || pair.new.skips > pair.old.skips || unread {
                reasons[pair.path]?.insert(.tests)
                details[pair.path, default: [:]][.tests] = removed
            }
            if !changed.isEmpty {
                reasons[pair.path]?.insert(.expectations)
                details[pair.path, default: [:]][.expectations] = changed
            }
        }
        for (path, kinds) in reasons {
            for kind in kinds { result.items.append(Finding(path: path, kind: kind, details: details[path]?[kind] ?? [])) }
        }
        result.items.sort { one, other in
            if one.kind != other.kind { return one.kind < other.kind }
            return one.path.localizedStandardCompare(other.path) == .orderedAscending
        }
        return result
    }

    private static func subtract(_ all: [TestReading.Assertion], _ some: [TestReading.Assertion]) -> [TestReading.Assertion] {
        var count: [String: Int] = [:]
        for item in some { count[item.key, default: 0] += 1 }
        return all.filter { item in
            guard let left = count[item.key], left > 0 else { return true }
            count[item.key] = left - 1
            return false
        }
    }

    /// The new version of an assertion begins like the old one.
    private static func closest(_ old: TestReading.Assertion, in options: [TestReading.Assertion]) -> Int? {
        let size = old.key.utf8.count
        var best = 0, place: Int?
        for (index, option) in options.enumerated() {
            let same = zip(old.key.utf8, option.key.utf8).prefix { $0 == $1 }.count
            let enough = max(8, min(size, option.key.utf8.count) * 3 / 5)
            if same >= enough, same > best { best = same; place = index }
        }
        return place
    }

    /// The parts of a command that could be a file.
    static func words(_ command: String) -> [String] {
        command.split { " ;&|()<>\"'\n\t=".contains($0) }.map { $0.hasPrefix("./") ? String($0.dropFirst(2)) : String($0) }.filter { !$0.hasPrefix("-") }
    }

    static func package(_ old: String, _ new: String) -> Set<Attention> {
        func read(_ text: String) -> NSDictionary? {
            text.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? NSDictionary
        }
        guard let one = read(old), let two = read(new) else { return [.checks, .dependencies] }
        func differs(_ keys: [String]) -> Bool { keys.contains { !((one[$0] as? NSObject) ?? NSNull()).isEqual(two[$0] ?? NSNull()) } }
        var found: Set<Attention> = []
        if differs(["scripts", "jest", "vitest", "mocha", "ava", "eslintConfig", "nyc", "c8"]) { found.insert(.checks) }
        if differs(["dependencies", "devDependencies", "peerDependencies", "optionalDependencies", "overrides", "resolutions", "pnpm", "engines", "packageManager"]) { found.insert(.dependencies) }
        return found
    }
}
