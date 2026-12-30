import Testing
@testable import Almena

private func change(_ path: String, _ kind: FileChange.Kind = .modified, added: [String] = [], removed: [String] = []) -> FileChange {
    let lines = removed.map { (FileChange.Line.Kind.removed, $0) } + added.map { (.added, $0) }
    return FileChange(path: path, kind: kind, lines: lines.enumerated().map { .init(id: $0, kind: $1.0, old: nil, new: nil, text: $1.1) })
}

@Test func theReviewStartsWithWhatCanHurt() {
    #expect(Attention.reasons(change(".env.local", .added, added: ["A=1"])) == [.secret])
    #expect(Attention.reasons(change(".env.example", .added, added: ["A="])).isEmpty)
    #expect(Attention.reasons(change("config.ts", added: ["key = 'AKIA" + String(repeating: "A", count: 16) + "'"])) == [.secret])
    #expect(Attention.reasons(change("config.ts", removed: ["key = 'AKIA" + String(repeating: "A", count: 16) + "'"])).isEmpty)
    #expect(Attention.reasons(change("tsk-names.ts", added: ["const risk-level = task-list-of-many-things-here"])).isEmpty)
    #expect(Attention.reasons(change("db/migrations/003.py")) == [.data])
    #expect(Attention.reasons(change(".github/workflows/ci.yml")) == [.automation])
    #expect(Attention.reasons(change("web/Cargo.toml")) == [.dependencies])
    #expect(Attention.reasons(change("README.md", added: ["hello"])).isEmpty)
    #expect(Attention.reasons(change(".github/workflows/ci.yml", added: ["AKIA" + String(repeating: "A", count: 16)])) == [.secret, .automation])
    #expect(Attention.isTest("app/src/testDemo/CartTest.kt") && !Attention.isTest("app/latest.kt") && !Attention.isTest("app/Contest.java"))
    #expect(!Attention.isTest("Sources/Latest.swift") && Attention.isTest("pkg/cart_test.go") && !Attention.isTest("src/cart.ts"))
    #expect(Attention.secret < .tests && Attention.tests < .dependencies)
}

/// With repeated identifiers, the list hid lines of the second file.
@Test func linesOfDifferentFilesNeverShareTheirIdentifier() {
    let files = [change("a.swift", added: ["1", "2", "3"]), change("b.swift", added: ["1", "2", "3"])]
    let ids = files.flatMap(ReviewPanel.Target.all).map(\.id)
    #expect(ids.count == 6 && Set(ids).count == 6)
}
