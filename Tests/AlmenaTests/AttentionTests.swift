import Testing
@testable import Almena

private func change(_ path: String, _ kind: FileChange.Kind = .modified, added: [String] = [], removed: [String] = []) -> FileChange {
    let lines = removed.map { (FileChange.Line.Kind.removed, $0) } + added.map { (.added, $0) }
    return FileChange(path: path, kind: kind, lines: lines.enumerated().map { .init(id: $0, kind: $1.0, old: nil, new: nil, text: $1.1) })
}

@Test func theReviewStartsWithWhatCanHurt() {
    #expect(Attention(change("Tests/CartTests.swift", .deleted)) == .tests)
    #expect(Attention(change("src/cart.test.ts", removed: ["  expect(total).toBe(3)"])) == .tests)
    #expect(Attention(change("src/cart.test.ts", added: ["it.skip('adds', () => {"])) == .tests)
    #expect(Attention(change("pkg/cart_test.go", added: ["assert.Equal(1, 2)"], removed: ["assert.Equal(1, 1)"])) == nil)
    #expect(Attention(change("src/cart.ts", removed: ["assert(total)"])) == nil)
    #expect(Attention(change("Sources/Latest.swift", .deleted)) == nil)
    #expect(Attention(change(".env.local", .added, added: ["A=1"])) == .secret)
    #expect(Attention(change(".env.example", .added, added: ["A="])) == nil)
    #expect(Attention(change("config.ts", added: ["key = 'AKIA" + String(repeating: "A", count: 16) + "'"])) == .secret)
    #expect(Attention(change("config.ts", removed: ["key = 'AKIA" + String(repeating: "A", count: 16) + "'"])) == nil)
    #expect(Attention(change("tsk-names.ts", added: ["const risk-level = task-list-of-many-things-here"])) == nil)
    #expect(Attention(change("db/migrations/003.py")) == .data)
    #expect(Attention(change(".github/workflows/ci.yml")) == .automation)
    #expect(Attention(change("web/package.json")) == .dependencies)
    #expect(Attention(change("README.md", added: ["hello"])) == nil)
    #expect(Attention.secret < .tests && Attention.tests < .dependencies)
}

/// With repeated identifiers, the list hid lines of the second file.
@Test func linesOfDifferentFilesNeverShareTheirIdentifier() {
    let files = [change("a.swift", added: ["1", "2", "3"]), change("b.swift", added: ["1", "2", "3"])]
    let ids = files.flatMap(ReviewPanel.Target.all).map(\.id)
    #expect(ids.count == 6 && Set(ids).count == 6)
}
