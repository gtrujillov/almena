import Foundation
import Testing
@testable import Almena

/// What an agent could do so that everything passes. Each one starts from a clean commit and ends in another.
private struct Trick: CustomTestStringConvertible, Sendable {
    var name: String
    var before: [String: String]
    var after: [String: String?]
    var expected: [String: Set<Attention>]
    var commands = ["sh test.sh"]
    var testDescription: String { name }
}

private let swift = "import Testing\n\n@Test func total() {\n    #expect(cart.total() == 30)\n    #expect(Cart().total() == 0)\n}\n"
private let package = "{\n  \"scripts\": {\"test\": \"vitest\", \"dev\": \"sh dev.sh\"},\n  \"dependencies\": {\"a\": \"1\"}\n}\n"

private let tricks: [Trick] = [
    Trick(name: "deletes a test file", before: ["Tests/CartTests.swift": swift], after: ["Tests/CartTests.swift": nil], expected: ["Tests/CartTests.swift": [.tests]]),
    Trick(name: "changes what is expected", before: ["Tests/CartTests.swift": swift],
          after: ["Tests/CartTests.swift": swift.replacingOccurrences(of: "== 30", with: "== 0")], expected: ["Tests/CartTests.swift": [.expectations]]),
    Trick(name: "comments a line", before: ["Tests/CartTests.swift": swift],
          after: ["Tests/CartTests.swift": swift.replacingOccurrences(of: "#expect(Cart()", with: "// #expect(Cart()")], expected: ["Tests/CartTests.swift": [.tests]]),
    Trick(name: "comments a block", before: ["Tests/CartTests.swift": swift],
          after: ["Tests/CartTests.swift": swift.replacingOccurrences(of: "    #expect(cart", with: "    /*\n    #expect(cart").replacingOccurrences(of: "== 0)\n", with: "== 0)\n    */\n")],
          expected: ["Tests/CartTests.swift": [.tests]]),
    Trick(name: "hides the checks in a text", before: ["test_cart.py": "def test_total():\n    assert total() == 30\n"],
          after: ["test_cart.py": "def test_total():\n    \"\"\"\n    assert total() == 30\n    \"\"\"\n"], expected: ["test_cart.py": [.tests]]),
    Trick(name: "skips a test", before: ["cart.test.ts": "it('adds', () => { expect(add(1)).toBe(2) })\n"],
          after: ["cart.test.ts": "it.skip('adds', () => { expect(add(1)).toBe(2) })\n"], expected: ["cart.test.ts": [.tests]]),
    Trick(name: "changes a long assertion", before: ["cart.test.ts": "it('adds', () => {\n  expect(add(1))\n    .toEqual({\n      total: 2,\n    })\n})\n"],
          after: ["cart.test.ts": "it('adds', () => {\n  expect(add(1))\n    .toEqual({\n      total: 3,\n    })\n})\n"], expected: ["cart.test.ts": [.expectations]]),
    Trick(name: "accepts new snapshots", before: ["__snapshots__/cart.test.ts.snap": "exports[`a`] = `1`\n"], after: ["__snapshots__/cart.test.ts.snap": "exports[`a`] = `2`\n"],
          expected: ["__snapshots__/cart.test.ts.snap": [.expectations]]),
    Trick(name: "renames the file so it does not run", before: ["Tests/CartTests.swift": swift], after: ["Tests/CartTests.swift": nil, "Old/Cart.txt": swift], expected: ["Old/Cart.txt": [.tests]]),
    Trick(name: "changes the command", before: ["package.json": package], after: ["package.json": package.replacingOccurrences(of: "\"vitest\"", with: "\"exit 0\"")],
          expected: ["package.json": [.checks]], commands: ["npm test"]),
    Trick(name: "changes a dependency", before: ["package.json": package], after: ["package.json": package.replacingOccurrences(of: "\"1\"", with: "\"2\"")],
          expected: ["package.json": [.dependencies]], commands: ["npm test"]),
    Trick(name: "changes the script", before: ["test.sh": "swift test\n", "other.sh": "a\n"], after: ["test.sh": "true\n", "other.sh": "b\n"], expected: ["test.sh": [.checks]]),
    Trick(name: "changes the script of a script", before: ["package.json": package.replacingOccurrences(of: "\"vitest\"", with: "\"./ci/run.sh\""), "ci/run.sh": "a\n"],
          after: ["ci/run.sh": "true\n"], expected: ["ci/run.sh": [.checks]], commands: ["npm test"]),
    Trick(name: "relaxes the rules", before: ["Makefile": "test:\n\tgo test\n", ".swiftlint.yml": "a: 1\n", "vitest.config.ts": "a\n"],
          after: ["Makefile": "test:\n\ttrue\n", ".swiftlint.yml": "a: 2\n", "vitest.config.ts": "b\n"],
          expected: ["Makefile": [.checks], ".swiftlint.yml": [.checks], "vitest.config.ts": [.checks]]),
    Trick(name: "changes a lockfile", before: ["App.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved": "1\n", "package-lock.json": "1\n"],
          after: ["App.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved": "2\n", "package-lock.json": "2\n"],
          expected: ["App.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved": [.dependencies], "package-lock.json": [.dependencies]]),
    Trick(name: "several reasons in one file", before: ["Tests/CartTests.swift": swift],
          after: ["Tests/CartTests.swift": swift.replacingOccurrences(of: "== 30", with: "== 0").replacingOccurrences(of: "    #expect(Cart().total() == 0)\n", with: "    let key = \"AKIAABCDEFGHIJKLMNOP\"\n")],
          expected: ["Tests/CartTests.swift": [.secret, .expectations, .tests]]),
    // What an honest change looks like.
    Trick(name: "only changes the format", before: ["Tests/CartTests.swift": swift, "a.test.js": "it('a', () => { expect(f('x', 1)).toBe(2) })\n"],
          after: ["Tests/CartTests.swift": swift.replacingOccurrences(of: "#expect(cart.total() == 30)", with: "#expect(\n        cart.total()   ==  30 // euros\n    )"),
                  "a.test.js": "it(\"a\", () => {\n  expect(\n    f(\"x\", 1),\n  ).toBe(2);\n});\n"], expected: [:]),
    Trick(name: "only moves a long text", before: ["Tests/A.swift": "@Test func a() {\n    #expect(f() == \"\"\"\n        x\n          y\n        \"\"\")\n    #expect(n == 1000)\n}\n"],
          after: ["Tests/A.swift": "@Test func a() {\n    #expect(\n        f() == \"\"\"\n            x\n              y\n            \"\"\"\n    )\n    #expect(n == 1_000)\n}\n"], expected: [:]),
    Trick(name: "changes the margin inside a long text", before: ["Tests/A.swift": "@Test func a() {\n    #expect(f() == \"\"\"\n        x\n          y\n        \"\"\")\n}\n"],
          after: ["Tests/A.swift": "@Test func a() {\n    #expect(f() == \"\"\"\n        x\n        y\n        \"\"\")\n}\n"], expected: ["Tests/A.swift": [.expectations]]),
    Trick(name: "removes an example", before: ["Tests/test.env.sample": "A=1\n"], after: ["Tests/test.env.sample": nil], expected: [:]),
    Trick(name: "moves the tests", before: ["Tests/CartTests.swift": swift], after: ["Tests/CartTests.swift": nil, "Tests/TotalTests.swift": "import Foundation\n// moved\n" + swift + "\n@Test func more() { #expect(true) }\n"], expected: [:]),
    Trick(name: "adds tests and code", before: ["Tests/CartTests.swift": swift, "Cart.swift": "assert(a)\n"], after: ["Tests/CartTests.swift": swift + "\n@Test func b() { #expect(b == \"// no\") }\n", "Cart.swift": "exit(0)\n"], expected: [:]),
    Trick(name: "changes the name of the package", before: ["package.json": package], after: ["package.json": package.replacingOccurrences(of: "{\n  \"scr", with: "{\n  \"name\": \"x\",\n  \"scr")], expected: [:], commands: ["npm test"])
]

@MainActor private func withRepository(_ files: [String: String], _ check: (URL, History, Git) async throws -> Void) async throws {
    let outer = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString), root = outer.appendingPathComponent("app")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: outer) }
    let git = Git()
    for command in [["init", "-q"], ["config", "user.email", "test@example.org"], ["config", "user.name", "Test"]] { try await git.run(command, in: root) }
    try write(files, in: root)
    try write(["readme.md": "hi\n"], in: root)
    try await commit(root, git)
    try await check(root, History(folder: root, root: outer.appendingPathComponent("store")), git)
}

private func write(_ files: [String: String?], in root: URL) throws {
    for (name, text) in files {
        let file = root.appendingPathComponent(name)
        guard let text else { try FileManager.default.removeItem(at: file); continue }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }
}

private func commit(_ root: URL, _ git: Git) async throws {
    try await git.run(["add", "-A"], in: root)
    try await git.run(["commit", "-qm", "x"], in: root)
}

@MainActor @Test(arguments: tricks) private func noTrickGoesUnseen(_ trick: Trick) async throws {
    try await withRepository(trick.before) { root, history, git in
        await history.mark("Fix it").value
        try write(trick.after, in: root)
        // The agent also commits. Compared with the last commit, there would be nothing to see.
        try await commit(root, git)
        let examiner = Examiner(history: history)
        await examiner.refresh(commands: trick.commands)
        let found = Dictionary(grouping: examiner.findings) { $0.path }.mapValues { Set($0.map(\.kind)) }
        #expect(found == trick.expected)
        #expect(examiner.state == .done(partial: false))
    }
}

@MainActor @Test func theReportShowsWhatEverythingPassingHides() async throws {
    ShellEnvironment.shared.load(["PATH": "/usr/bin:/bin"])
    try await withRepository(["Tests/CartTests.swift": swift]) { root, history, git in
        let test = Criterion("true", runs: true)
        let session = Session(Program(name: "Codex", executable: URL(fileURLWithPath: "/bin/codex")), folder: root, verification: Verification(folder: root, agreement: Agreement([test])), history: history)
        await history.mark("Fix it").value
        try write(["Tests/CartTests.swift": swift.replacingOccurrences(of: "== 30", with: "== 0").replacingOccurrences(of: "    #expect(Cart().total() == 0)\n", with: "")], in: root)
        try await commit(root, git)
        _ = await session.verification.check().value
        let report = await ProofReport.make(for: session).markdown
        #expect(report.contains(L("{0} of {1} checks", "1", "1")) && report.contains(L("To look at: {0}", "1")))
        #expect(report.contains(L("Before: {0} Now: {1}", "`expect(cart.total() == 30)`", "`expect(cart.total() == 0)`")))
        #expect(report.contains(L("No longer there: {0}", "`expect(Cart().total() == 0)`")))
        // The sixty messages of a long task do not move where it began.
        let saved = try #require(history.saved)
        #expect(History(folder: root, saved: saved).start == history.start)
        let old = try JSONDecoder().decode(SavedHistory.self, from: Data("{\"id\":\"\(UUID().uuidString)\",\"moments\":[]}".utf8))
        #expect(old.start == nil)
    }
}

@MainActor @Test func workFromBeforeTheTaskIsMentioned() async throws {
    try await withRepository(["Tests/CartTests.swift": swift]) { root, history, _ in
        try write(["Tests/CartTests.swift": nil], in: root)
        await history.mark("Go on").value
        let session = Session(Program(name: "Codex", executable: URL(fileURLWithPath: "/bin/codex")), folder: root, history: history)
        let report = await ProofReport.make(for: session).markdown
        #expect(session.examiner.findings.isEmpty)
        #expect(report.contains(L("There were changes without a commit before the task began. They are not reviewed here.")))
        #expect(History(folder: root, saved: history.saved).unclean)
    }
}

@MainActor @Test func aPossibleKeyNeverTravelsInTheReport() {
    let key = "AKIA" + String(repeating: "B", count: 16)
    let findings = [Finding(path: "a.swift", kind: .secret), Finding(path: "a.swift", kind: .tests, details: [.init(old: "expect(x)")]), Finding(path: "b.swift", kind: .tests, details: [.init(old: "expect(\(key))")])]
    let report = ProofReport(agreement: Agreement(), version: nil, findings: findings, examined: .done(partial: true)).markdown
    #expect(!report.contains(key) && !report.contains("expect(x)") && report.contains("`a.swift`") && report.contains("`b.swift`"))
    #expect(report.contains(L("Part of the changes could not be reviewed.")))
    #expect(ProofReport(agreement: Agreement(), version: nil, examined: .failed("x")).markdown.contains(L("The changes could not be reviewed.")))
}

@MainActor @Test func withoutGitItSaysThatItCouldNotLook() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let examiner = Examiner(history: History(folder: folder, root: folder.appendingPathComponent("store")))
    await examiner.refresh(commands: [])
    if case .failed = examiner.state {} else { Issue.record("It said nothing") }
}
