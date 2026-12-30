import Foundation
import Testing
@testable import Almena

@MainActor private func withProject(_ check: (URL, URL, Git) async throws -> Void) async throws {
    let outer = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let root = outer.appendingPathComponent("app")
    try FileManager.default.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: outer) }
    let git = Git()
    for command in [["init", "-q"], ["config", "user.email", "test@example.org"], ["config", "user.name", "Test"]] { try await git.run(command, in: root) }
    try await check(root, outer.appendingPathComponent("store"), git)
}

@MainActor @Test func goingBackRestoresFilesAndCanBeUndone() async throws {
    try await withProject { root, store, git in
        func write(_ text: String, _ name: String) throws {
            let file = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        func read(_ name: String) -> String? { try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8) }
        try write("secret\nbuild/\n", ".gitignore")
        try write("one\n", "src/a.txt")
        try write("bye\n", "old name.txt")
        try await git.run(["add", "."], in: root)
        try await git.run(["commit", "-qm", "start"], in: root)
        try write("my own edit\n", "src/a.txt")
        try write("keep\n", "secret")

        let history = History(folder: root, root: store)
        await history.mark("Add the feature\nwith details").value
        #expect(history.moments.map(\.label) == ["Add the feature"])
        let head = try await git.run(["rev-parse", "HEAD"], in: root)

        // The agent edits, creates, deletes, turns a file into a folder and even commits.
        try write("agent\n", "src/a.txt")
        try write("new\n", "deep/er/niño.txt")
        try FileManager.default.removeItem(at: root.appendingPathComponent("old name.txt"))
        try write("inside\n", "old name.txt/file.txt")
        let changes = try await history.changes(during: history.moments[0])
        #expect(Set(changes.map(\.path)).isSuperset(of: ["src/a.txt", "deep/er/niño.txt"]))
        try await git.run(["add", "src/a.txt"], in: root)
        let staged = try await git.run(["diff", "--cached", "--name-only"], in: root)

        try await history.goBack(to: history.moments[0])
        #expect(read("src/a.txt") == "my own edit\n" && read("old name.txt") == "bye\n" && read("secret") == "keep\n")
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("deep").path))
        #expect(try await git.run(["rev-parse", "HEAD"], in: root) == head)
        #expect(try await git.run(["diff", "--cached", "--name-only"], in: root) == staged)
        #expect(history.moments.count == 2 && history.moments[1].returned)

        try await history.goBack(to: history.moments[1])
        #expect(read("src/a.txt") == "agent\n" && read("deep/er/niño.txt") == "new\n" && read("old name.txt/file.txt") == "inside\n")
        #expect(try await git.run(["for-each-ref"], in: root).split(separator: "\n").count == 1)

        let again = History(folder: root, saved: try #require(history.saved), root: store)
        #expect(again.moments == history.moments && again.snapshots.store.path == history.snapshots.store.path)
        try await again.goBack(to: again.moments[0])
        #expect(read("src/a.txt") == "my own edit\n")
        again.forget()
        #expect(!FileManager.default.fileExists(atPath: again.snapshots.store.path))
    }
}

@MainActor @Test func messagesThatChangeNothingLeaveNoTrace() async throws {
    try await withProject { root, store, _ in
        let history = History(folder: root, root: store)
        history.mark("What does this do?")
        await history.mark("Now fix it").value
        #expect(history.moments.map(\.label) == ["Now fix it"])
        let lost = Moment(tree: String(repeating: "1", count: 40), label: "gone")
        try "x".write(to: root.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        await #expect(throws: Git.Failure.self) { try await history.goBack(to: lost) }
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("a.txt").path))
        let outside = History(folder: store.deletingLastPathComponent(), root: store)
        await outside.mark("No Git here").value
        #expect(outside.moments.isEmpty)
    }
}
