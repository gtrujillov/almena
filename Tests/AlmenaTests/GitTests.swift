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
