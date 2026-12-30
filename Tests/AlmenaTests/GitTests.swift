import Foundation
import Testing
@testable import Almena

private func withRepository(_ check: (URL, Git) async throws -> Void) async throws {
    let outer = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let root = outer.appendingPathComponent("app")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: outer) }
    let git = Git()
    try await git.run(["init", "-q", "-b", "main"], in: root)
    try await git.run(["config", "user.email", "test@example.org"], in: root)
    try await git.run(["config", "user.name", "Test"], in: root)
    try "one\ntwo\n--- three\n".write(to: root.appendingPathComponent("a file.txt"), atomically: true, encoding: .utf8)
    try await check(root, git)
}

@Test func changesIncludeEditedNewAndDeletedFiles() async throws {
    try await withRepository { root, git in
        #expect(try await git.changes(in: root, since: nil).map(\.path) == ["a file.txt"])
        try "gone\n".write(to: root.appendingPathComponent("old.txt"), atomically: true, encoding: .utf8)
        try await git.run(["add", "."], in: root)
        try await git.run(["commit", "-qm", "start"], in: root)
        #expect(try await git.changes(in: root, since: nil).isEmpty)
        try "one\n2\n".write(to: root.appendingPathComponent("a file.txt"), atomically: true, encoding: .utf8)
        try "new".write(to: root.appendingPathComponent("niño.txt"), atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: root.appendingPathComponent("old.txt"))
        let changes = try await git.changes(in: root, since: nil)
        #expect(changes.map(\.path) == ["a file.txt", "niño.txt", "old.txt"])
        // A removed line that starts with "--" must not be read as a file header.
        #expect(changes[0].added == 1 && changes[0].removed == 2)
        #expect(changes[0].lines.first { $0.kind == .added }?.new == 2)
        #expect(changes[1].kind == .added && changes[2].kind == .deleted)
    }
}

@Test func worktreesIsolateTasksAndKeepUnsavedWork() async throws {
    try await withRepository { root, git in
        await #expect(throws: Git.Failure.self) { try await git.addWorktree(for: root, name: "x") }
        try await git.run(["add", "."], in: root)
        try await git.run(["commit", "-qm", "start"], in: root)
        let first = try await git.addWorktree(for: root, name: "Añadir botón")
        let second = try await git.addWorktree(for: root, name: "Añadir botón")
        #expect(first.branch == "almena/anadir-boton" && second.branch == "almena/anadir-boton-2")
        try "x".write(to: first.folder.appendingPathComponent("new.txt"), atomically: true, encoding: .utf8)
        try await git.run(["add", "."], in: first.folder)
        try await git.run(["commit", "-qm", "work"], in: first.folder)
        #expect(try await git.changes(in: first.folder, since: first.base).map(\.path) == ["new.txt"])
        #expect(await git.isClean(first.folder))
        try "y".write(to: second.folder.appendingPathComponent("draft.txt"), atomically: true, encoding: .utf8)
        #expect(await !git.isClean(second.folder))
        await #expect(throws: Git.Failure.self) { try await git.remove(second) }
        #expect(FileManager.default.fileExists(atPath: second.folder.path))
        try await git.remove(first)
        #expect(!FileManager.default.fileExists(atPath: first.folder.path))
    }
}

@Test func reviewMessagesPointToTheLine() {
    let text = ReviewComment.message([ReviewComment(path: "a.swift", line: 4, code: "  let x = 1", text: "Rename it")])
    #expect(text.contains("- a.swift:4 `let x = 1`\n  Rename it"))
}

/// Each one needs a thread to wait. Together they took all of them, and nothing could go on.
@Test func manyQuestionsAtOnceDoNotBlockEachOther() async throws {
    try await withRepository { root, git in
        let answers = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<80 { group.addTask { await git.root(of: root) != nil } }
            return await group.reduce(into: 0) { $0 += $1 ? 1 : 0 }
        }
        #expect(answers == 80)
    }
}

@Test func copiesTakeOnlyTheIgnoredFilesThatTheProjectLists() async throws {
    try await withRepository { root, git in
        func write(_ text: String, _ name: String) throws {
            let file = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        try write(".env*\nnode_modules/\nconfig/ñ secret.json\n", ".gitignore")
        try await git.run(["add", "."], in: root)
        try await git.run(["commit", "-qm", "start"], in: root)
        try write("KEY=1", ".env")
        try write("other", ".env.other")
        try write("secret", "config/ñ secret.json")
        try write("module", "app/node_modules/a/index.js")
        try write("draft", "draft.txt")
        #expect(await git.included(in: root).isEmpty)
        try write(".env\nconfig/*.json\nnode_modules/\ndraft.txt\n", ".worktreeinclude")
        let names = await git.included(in: root)
        #expect(Set(names) == [".env", "config/ñ secret.json", "app/node_modules/"])

        let tree = try await git.addWorktree(for: root, name: "x")
        try await git.copy(names, from: root, to: tree.folder)
        func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: tree.folder.appendingPathComponent(name).path) }
        #expect(exists(".env") && exists("config/ñ secret.json") && exists("app/node_modules/a/index.js"))
        #expect(!exists(".env.other") && !exists("draft.txt"))
        #expect(await git.isClean(tree.folder))

        await git.discard(tree)
        #expect(!FileManager.default.fileExists(atPath: tree.folder.path))
        #expect((try? await git.run(["show-ref", "--verify", "refs/heads/\(tree.branch)"], in: root)) == nil)
        #expect(exists(".env") == false && FileManager.default.fileExists(atPath: root.appendingPathComponent(".env").path))
    }
}
