import Foundation
import Testing
@testable import Almena

private func withFolder(_ check: (URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try await check(folder)
}

private let environment = ["PATH": "/usr/bin:/bin"]

@Test func sentencesAreNotTakenForCommands() {
    for text in ["npm test", "swift test", "swift test --filter login", "make test", "go test ./...", "./check.sh fast", "CI=1 yarn test"] {
        #expect(Criterion.looksLikeCommand(text), "\(text)")
    }
    for text in ["make sure the total is right", "go back to the list after saving", "The total never goes below zero", "",
                 "swift animations feel right"] {
        #expect(!Criterion.looksLikeCommand(text), "\(text)")
    }
}

@Test func proofsOnlyCountForTheCodeTheyChecked() throws {
    let test = Criterion("npm test"), look = Criterion("The button is centered")
    var agreement = Agreement([test, look])
    #expect(agreement.state(test, version: "a") == .unchecked)
    agreement.record(Proof(passed: true, version: "a"), for: test)
    agreement.record(Proof(passed: true, version: "a"), for: look)
    #expect(agreement.score(version: "a") == .init(passed: 2, failed: 0, total: 2))
    // What a person approved also expires.
    #expect(agreement.state(look, version: "b") == .outdated && agreement.score(version: "b").passed == 0)
    #expect(agreement.state(test, version: nil) == .outdated)
    agreement.record(Proof(passed: false, version: "b", output: "1 failed"), for: test)
    #expect(agreement.failures(version: "b")?.contains("`npm test`\n1 failed") == true)
    #expect(agreement.failures(version: "c") == nil)
    #expect(try JSONDecoder().decode(Agreement.self, from: JSONEncoder().encode(agreement)) == agreement)
    // Editing a line discards its proof and nothing else.
    var edited = test
    edited.text = "npm run test:all"
    agreement.replace([edited, look])
    #expect(agreement.state(edited, version: "b") == .unchecked && agreement.state(look, version: "a") == .passed)
    agreement.record(Proof(passed: true, version: "b"), for: test)
    #expect(agreement.state(edited, version: "b") == .unchecked)
}

@Test func theAgentReceivesTheAgreement() {
    let text = Agreement.request("Add a discount", criteria: [Criterion("npm test"), Criterion("Never below zero")])
    #expect(text.hasPrefix("Add a discount\n\n") && text.contains("`npm test`") && text.hasSuffix("- Never below zero"))
    #expect(Agreement.request("", criteria: [Criterion("npm test")]).isEmpty)
    #expect(Agreement.request("Hello", criteria: []) == "Hello")
}

@Test func checksReportTheResultAndTheOutput() async throws {
    try await withFolder { folder in
        let good = await CheckRunner().run("basename $PWD; echo $CI", in: folder, environment: environment)
        #expect(good.passed && good.output == "\(folder.lastPathComponent)\ntrue")
        let bad = await CheckRunner().run("printf '\\033[31mbroken\\033[0m\\n' >&2; exit 3", in: folder, environment: environment)
        #expect(!bad.passed && bad.output == "broken")
        let long = await CheckRunner().run("yes line | head -200000; echo end", in: folder, environment: environment)
        #expect(long.passed && long.output.count <= 24_000 && long.output.hasSuffix("end"))
    }
}

@Test func checksStopWithEverythingTheyStarted() async throws {
    try await withFolder { folder in
        let start = Date.now
        let command = "(sleep 4; touch late) & sleep 30"
        let slow = await CheckRunner(limit: 0.5).run(command, in: folder, environment: environment)
        #expect(!slow.passed)
        let task = Task { await CheckRunner().run(command, in: folder, environment: environment) }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()
        #expect(await !task.value.passed)
        // A process left in the background must not hold the result.
        #expect(await CheckRunner().run("sleep 20 & echo ok", in: folder, environment: environment).passed)
        #expect(Date.now.timeIntervalSince(start) < 4)
        try await Task.sleep(for: .seconds(4))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("late").path))
    }
}

@Test func versionsFollowTheContentAndNotTheCommits() async throws {
    try await withFolder { root in
        let git = Git()
        #expect(await git.version(of: root) == nil)
        for command in [["init", "-q"], ["config", "user.email", "test@example.org"], ["config", "user.name", "Test"]] {
            try await git.run(command, in: root)
        }
        func write(_ text: String, _ name: String) throws {
            try text.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try write("build\n", ".gitignore")
        try write("one\n", "a.txt")
        let first = try #require(await git.version(of: root))
        // Looking must not stage anything or leave objects behind.
        #expect(try await git.run(["status", "--porcelain"], in: root).contains("?? a.txt"))
        #expect(try await git.run(["count-objects"], in: root).hasPrefix("0 objects"))
        try await git.run(["add", "."], in: root)
        try await git.run(["commit", "-qm", "start"], in: root)
        #expect(await git.version(of: root) == first)
        try write("ignored", "build")
        #expect(await git.version(of: root) == first)
        try write("two\n", "a.txt")
        #expect(await git.version(of: root) != first)
        try write("one\n", "a.txt")
        #expect(await git.version(of: root) == first)
        try write("new", "b.txt")
        #expect(await git.version(of: root) != first)
    }
}

@Test func projectsOfferTheirOwnChecks() async throws {
    try await withFolder { folder in
        #expect(ProjectChecks.find(in: folder).isEmpty)
        try #"{"scripts": {"test": "vitest", "lint": "eslint ."}}"#
            .write(to: folder.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        #expect(ProjectChecks.find(in: folder) == ["npm test", "npm run lint"])
        try "".write(to: folder.appendingPathComponent("pnpm-lock.yaml"), atomically: true, encoding: .utf8)
        #expect(ProjectChecks.find(in: folder) == ["pnpm test", "pnpm run lint"])
        try #"{"scripts": {"test": "echo \"Error: no test specified\" && exit 1"}}"#
            .write(to: folder.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        #expect(ProjectChecks.find(in: folder).isEmpty)
    }
}

@MainActor @Test func foldersTellWhenAFileChanges() async throws {
    try await withFolder { folder in
        var times = 0
        let watcher = FolderWatcher(folder) { times += 1 }
        try await Task.sleep(for: .milliseconds(300))
        try "x".write(to: folder.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        for _ in 0..<40 where times == 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(times > 0)
        withExtendedLifetime(watcher) {}
    }
}

@Test func reportSaysWhatNobodyChecked() {
    let test = Criterion("npm test"), lint = Criterion("npm run lint"), look = Criterion("The button is centered")
    var agreement = Agreement([test, lint, look])
    agreement.record(Proof(passed: true, version: "a", seconds: 12.4, output: "secret /Users/me"), for: test)
    agreement.record(Proof(passed: false, version: "a", seconds: 0.2, output: "token"), for: lint)
    let report = ProofReport(agreement: agreement, version: "a", code: .init(commit: "abc1234", complete: true), examined: .done(partial: false)).markdown
    // In the language of the app, whichever it is.
    #expect(report.components(separatedBy: "\n") == [
        "## " + L("Checks"), "", "**\(L("{0} of {1} checks", "1", "3"))** · \(L("Commit {0}", "`abc1234`"))", "",
        "### " + L("To look at"), "- " + L("Our rules found nothing in what changed since the task began."), "",
        "### " + L("Failed"), "- `npm run lint` · 1 s", "",
        "### " + L("Passed when run"), "- `npm test` · 12 s", "",
        "### " + L("Not checked"), "- The button is centered", "",
        L("Run on a Mac with {0}. It covers only these checks.", "[Almena](https://github.com/gtrujillov/almena)"), ""])
    // The output of the commands may hold private data, so it never travels.
    #expect(!report.contains("secret") && !report.contains("token"))
    let later = ProofReport(agreement: agreement, version: "b", code: .init(commit: "abc1234", complete: false)).markdown
    #expect(later.contains("**\(L("{0} of {1} checks", "0", "3"))** · \(L("Commit {0} with changes that are not committed", "`abc1234`"))"))
    #expect(later.contains("- `npm test` · \(L("The code has changed"))") && !later.contains(L("Passed when run")))
    #expect(ProofReport.quoted("echo `date`") == "`` echo `date` ``")
}

@MainActor @Test func reportKnowsWhichCommitWasChecked() async throws {
    try await withFolder { folder in
        let git = Git(), file = folder.appendingPathComponent("a.txt")
        for command in [["init", "-q"], ["config", "user.email", "test@example.org"], ["config", "user.name", "Test"]] { try await git.run(command, in: folder) }
        try "one".write(to: file, atomically: true, encoding: .utf8)
        #expect(await git.code(in: folder, version: git.version(of: folder)) == nil)
        try await git.run(["add", "."], in: folder)
        try await git.run(["commit", "-qm", "start"], in: folder)
        let commit = try await git.run(["rev-parse", "--short", "HEAD"], in: folder).trimmingCharacters(in: .newlines)
        #expect(await git.code(in: folder, version: git.version(of: folder)) == .init(commit: commit, complete: true))
        try "two".write(to: file, atomically: true, encoding: .utf8)
        #expect(await git.code(in: folder, version: git.version(of: folder)) == .init(commit: commit, complete: false))
    }
}
