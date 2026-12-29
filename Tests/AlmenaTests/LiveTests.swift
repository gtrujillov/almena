import AppKit
import Testing
@testable import Almena

private let live = ProcessInfo.processInfo.environment["ALMENA_LIVE"] != nil

/// Uses the real agents installed on this Mac, with their account: ALMENA_LIVE=1 swift test --filter live
@MainActor private func wait(_ session: Session, seconds: Int = 60, for goal: (Session) -> Bool) async -> Bool {
    for _ in 0..<(seconds * 10) {
        if goal(session) { return true }
        try? await Task.sleep(for: .milliseconds(100))
    }
    print("LIVE", session.program.name, session.activity, session.status, session.reason.prefix(200))
    print(String(decoding: session.terminal.getBufferAsData(), as: UTF8.self).suffix(3000))
    return false
}

@MainActor private func agent(_ name: String, _ options: [String]) async throws -> Program {
    if ShellEnvironment.shared.values == nil {
        ShellEnvironment.shared.load()
        await withCheckedContinuation { done in ShellEnvironment.shared.whenReady { done.resume() } }
    }
    return Program(name: name, executable: try #require(ExecutablePolicy.installed(name)), options: options)
}

private let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

@MainActor @Test(.enabled(if: live)) func liveClaudeReportsPermissionsAnswersAndResumes() async throws {
    let program = try await agent("claude", ["--model", "haiku", "--permission-mode", "default"])
    let session = Session(program, folder: folder, prompt: "Reply only with the word ready. Do not use tools.")
    session.launch()
    #expect(await wait(session) { $0.activity == .finished })
    #expect(session.reason.lowercased().contains("ready"))
    #expect(session.conversation != nil && session.unread)
    #expect(session.reply("Use the Bash tool to run exactly: mkdir /private/tmp/almena-live-test"))
    #expect(await wait(session) { $0.activity == .permission })
    print("LIVE reason:", session.reason)
    #expect(!session.reply("must not be sent"))
    session.stop()
    let resumed = Session(program, folder: folder, conversation: session.conversation)
    resumed.launch()
    try await Task.sleep(for: .seconds(4))
    #expect(!resumed.ended)
    #expect(resumed.reply("Reply only with the word again."))
    #expect(await wait(resumed) { $0.activity == .finished && $0.reason.lowercased().contains("again") })
    resumed.stop()
}

private final class Forgetful: AgentStoring {
    func load() -> [String]? { [] }
    func save(_ paths: [String]) {}
    func options() -> [String: String] { [:] }
    func save(options: [String: String]) {}
}

/// The whole cycle: a check fails, the agent receives the failure, fixes it and Almena checks again by itself.
@MainActor @Test(.enabled(if: live)) func liveClaudeFixesACheckThatFails() async throws {
    let program = try await agent("claude", ["--model", "haiku", "--permission-mode", "acceptEdits", "--disallowedTools", "Bash"])
    let place = folder.appendingPathComponent(".build/almena-live-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: place) }
    try "no\n".write(to: place.appendingPathComponent("ready.txt"), atomically: true, encoding: .utf8)
    try await Git().run(["init", "-q"], in: place)
    let defaults = UserDefaults(suiteName: "almena.live")!
    let work = Workspace(agents: AgentCatalog(store: Forgetful(), presets: []), library: PromptLibrary(defaults: defaults),
                         interaction: MacWorkspaceInteraction(), defaults: defaults)
    work.add(program, in: place, name: "Live", prompt: "Reply only with the word ready. Do not use tools.")
    let session = work.sessions[0], proof = session.verification
    session.launch()
    // A folder that the agent does not know: it asks whether to trust it, and Almena must notice.
    try #require(await wait(session, seconds: 25) { $0.activity == .question || $0.activity == .finished })
    if session.activity == .question {
        print("LIVE before starting:", session.reason)
        #expect(!session.reply("must not be sent"))
        session.terminal.send(txt: "\u{1b}[B")
        try await Task.sleep(for: .milliseconds(400))
        session.terminal.send(txt: "\r")
    }
    try #require(await wait(session, seconds: 40) { $0.activity == .finished })
    proof.replace([Criterion("grep -x yes ready.txt || { echo 'ready.txt must contain only: yes'; exit 1; }", runs: true)])
    #expect(await proof.check().value)
    #expect(proof.score.failed == 1 && proof.failures?.contains("must contain only") == true)
    work.sendFailures(session)
    #expect(await wait(session, seconds: 60) { $0.activity == .finished && !$0.verification.busy && $0.verification.score.passed == 1 })
    // Its messages became places to return to: before the fix, the file said "no".
    #expect(session.history.moments.count == 1)
    let fixed = place.appendingPathComponent("ready.txt")
    try await session.history.goBack(to: session.history.moments[0])
    #expect(try String(contentsOf: fixed, encoding: .utf8) == "no\n")
    await proof.refresh()
    #expect(proof.score.passed == 0)
    session.history.forget()
    print("LIVE cycle:", session.headline, "·", session.reason.prefix(120))
    session.stop()
}

/// The log, drawn from what the agent reports, and a permission answered from it.
@MainActor @Test(.enabled(if: live)) func liveClaudeTalksAndAsksThroughTheConsole() async throws {
    let program = try await agent("claude", ["--model", "haiku", "--permission-mode", "default"])
    let mark = FileManager.default.temporaryDirectory.appendingPathComponent("almena-talk-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: mark) }
    let session = Session(program, folder: folder, prompt: "Read Package.swift with the Read tool. Then use the Bash tool to run exactly: mkdir \(mark.path) . Then reply only with the word ready.")
    session.launch()
    try #require(await wait(session) { $0.request != nil })
    #expect(session.request?.tool == "Bash" && session.request?.detail.contains(mark.path) == true)
    #expect(!FileManager.default.fileExists(atPath: mark.path))
    let asked = Date.now
    session.decide(allow: true)
    try #require(await wait(session) { $0.activity == .finished })
    #expect(FileManager.default.fileExists(atPath: mark.path))
    try await Task.sleep(for: .seconds(1))
    let turn = try #require(session.talk.turns.first)
    #expect(session.talk.turns.count == 1 && turn.steps.map(\.kind) == [.read, .run] && turn.steps.allSatisfy { $0.state == .done })
    #expect(turn.parts.last?.text.lowercased().contains("ready") == true)
    print("LIVE talk:", turn.parts.map { $0.text.isEmpty ? "[steps]" : $0.text }, "after the answer:", Date.now.timeIntervalSince(asked))

    print("LIVE limits:", session.limits as Any)
    #expect(session.limits?.context != nil)
    #expect(session.reply("Use the Bash tool to run exactly: mkdir \(mark.path)-no"))
    try #require(await wait(session) { $0.request != nil })
    session.decide(allow: false)
    #expect(await wait(session, seconds: 30) { $0.activity == .finished || $0.activity == .idle })
    #expect(!FileManager.default.fileExists(atPath: mark.path + "-no"))
    print("LIVE denied:", session.activity, session.talk.turns.last?.steps.map(\.state) ?? [], session.reason.prefix(100))
    session.history.forget()
    session.stop()
}

@MainActor @Test(.enabled(if: live)) func liveCodexReportsItsTurn() async throws {
    let session = Session(try await agent("codex", ["-c", "features.hooks=false"] + (ProcessInfo.processInfo.environment["ALMENA_CODEX_MODEL"].map { ["-m", $0, "-c", "model_reasoning_effort=low"] } ?? [])), folder: folder, prompt: "Reply only with the word ready. Do not use tools.")
    session.launch()
    #expect(await wait(session) { $0.activity == .finished })
    print("LIVE codex reason:", session.reason)
    session.stop()
}

@MainActor @Test(.enabled(if: live)) func liveMemoryWithTenTerminals() async throws {
    func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Double(info.phys_footprint) / 1_048_576
    }
    let before = footprint()
    let sessions = (0..<10).map { _ in Session(.shell, folder: folder) }
    sessions.forEach { $0.launch() }
    try await Task.sleep(for: .seconds(2))
    sessions.forEach { $0.terminal.send(txt: "seq 1 5000\r") }
    try await Task.sleep(for: .seconds(4))
    print("LIVE memory MB:", Int(before), "→", Int(footprint()))
    #expect(sessions.allSatisfy { !$0.ended })
    sessions.forEach { $0.stop() }
}

/// The real program without a server to talk to: it breaks without spending anything.
@MainActor @Test(.enabled(if: live)) func liveClaudeTellsThatItsTurnBroke() async throws {
    let real = try await agent("claude", [])
    let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: place) }
    let program = place.appendingPathComponent("claude")
    try """
        #!/bin/sh
        export ANTHROPIC_BASE_URL=http://127.0.0.1:9 ANTHROPIC_AUTH_TOKEN=stand-in CLAUDE_CODE_MAX_RETRIES=0
        exec "\(try #require(real.executable).path)" "$@"
        """.write(to: program, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    let session = Session(Program(name: "Claude Code", executable: program), folder: folder, prompt: "hello")
    session.launch()
    #expect(await wait(session) { $0.activity.broken })
    print("LIVE broke:", session.activity, session.reason)
    session.history.forget()
    session.stop()
}
