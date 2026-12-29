import Foundation
import Testing
@testable import Almena

private func hook(_ name: String, _ more: [String: Any] = [:]) throws -> AgentEvent? {
    let body = more.merging(["hook_event_name": name, "session_id": "abc"]) { old, _ in old }
    return AgentEvent.claude(try JSONSerialization.data(withJSONObject: body))
}

@Test func claudeEventsExplainWhoNeedsYouAndWhy() throws {
    #expect(try hook("UserPromptSubmit")?.activity == .working)
    let permission = try #require(try hook("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "npm test"]]))
    #expect(permission.activity == .permission && permission.reason == "Bash: npm test")
    let question = try #require(try hook("PermissionRequest", ["tool_name": "AskUserQuestion",
                                                              "tool_input": ["questions": [["question": "Which one?"]]]]))
    #expect(question.activity == .question && question.reason == "Which one?")
    let stop = try #require(try hook("Stop", ["last_assistant_message": "Done"]))
    #expect(stop.activity == .finished && stop.reason == "Done" && stop.conversation == "abc")
    #expect(try hook("SessionStart", ["source": "compact"])?.activity == nil)
    #expect(try hook("Unknown") == nil)
    #expect(AgentEvent.claude(Data("no".utf8)) == nil)
}

@Test func codexNoticesAreClassified() {
    #expect(AgentEvent.codex(title: "", body: "Approval requested: rm x").activity == .permission)
    #expect(AgentEvent.codex(title: "", body: "Codex wants to edit a.swift").activity == .permission)
    #expect(AgentEvent.codex(title: "", body: "Question requested: x").activity == .question)
    #expect(AgentEvent.codex(title: "All tests pass", body: "").activity == .finished)
}

@Test func launchesNeverTouchTheUserConfiguration() {
    let events = URL(fileURLWithPath: "/tmp/e")
    let claude = AgentLaunch.make(kind: .claude, options: ["--model", "x"], prompt: "-rf is text", conversation: "id", events: events)
    #expect(claude.arguments.first == "--settings")
    #expect(claude.arguments.suffix(6) == ["--session-id", "id", "--model", "x", "--", "-rf is text"])
    #expect(claude.environment == ["ALMENA_EVENTS": "/tmp/e"])
    let resumed = AgentLaunch.make(kind: .claude, conversation: "id", resume: true, events: events)
    #expect(resumed.arguments.suffix(2) == ["--resume", "id"])
    #expect(AgentLaunch.make(kind: .codex, conversation: "id", resume: true, events: events).arguments.first == "resume")
    let other = AgentLaunch.make(kind: .other, prompt: "hello", conversation: "id", events: events)
    #expect(other.arguments.isEmpty && other.pendingPrompt == "hello")
    #expect(AgentLaunch.split(#"--a "b c" 'd "e' f\ g"#) == ["--a", "b c", "d \"e", "f g"])
}

@MainActor @Test func hookDeliversTheEventAndLeavesNothingBehind() async throws {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var received: [String] = []
    let spool = EventSpool(id: UUID(), root: root) { data, _ in received.append(String(decoding: data, as: UTF8.self)) }
    try spool.start()
    for text in ["one", "two"] {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", AgentLaunch.hookCommand]
        process.environment = ["ALMENA_EVENTS": spool.folder.path, "PATH": "/usr/bin:/bin"]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(Data(text.utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        #expect(output.fileHandleForReading.readDataToEndOfFile().isEmpty)
    }
    for _ in 0..<50 where received.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
    #expect(received == ["one", "two"])
    #expect(try FileManager.default.contentsOfDirectory(atPath: spool.folder.path).isEmpty)
    let mode = try FileManager.default.attributesOfItem(atPath: spool.folder.path)[.posixPermissions] as? Int
    #expect(mode == 0o700)
    spool.stop()
    #expect(!FileManager.default.fileExists(atPath: spool.folder.path))
}

@Test func profileOutputIsIgnoredBeforeTheMarker() {
    let data = Data("Welcome!\nFAKE=1\0MARK\0PATH=/a:/b\0KEY=x=y\nz\0".utf8)
    #expect(ShellEnvironment.parse(data, marker: "MARK") == ["PATH": "/a:/b", "KEY": "x=y\nz"])
    let merged = ShellEnvironment.merged(["KEY": "v", "SHLVL": "3"], paths: ["/a"], extra: ["E": "1"])
    #expect(merged.contains("KEY=v") && merged.contains("E=1") && merged.contains("PATH=/a:/usr/sbin:/sbin"))
    #expect(!merged.contains("SHLVL=3"))
}

/// A stand-in named "codex" that emits the notice Codex sends to the terminal.
@MainActor @Test func codexNoticesTravelThroughTheTerminal() async throws {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let program = folder.appendingPathComponent("codex")
    try "#!/bin/sh\necho \"$@\" > \"\(folder.path)/arguments\"\nprintf '\\033]9;Approval requested: npm test\\007'\nsleep 20\n"
        .write(to: program, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    ShellEnvironment.shared.load()
    let session = Session(Program(name: "Codex", executable: program), folder: folder, prompt: "do it")
    session.launch()
    for _ in 0..<200 where session.activity != .permission { try await Task.sleep(for: .milliseconds(50)) }
    #expect(session.activity == .permission && session.reason == "Approval requested: npm test")
    #expect(try String(contentsOf: folder.appendingPathComponent("arguments"), encoding: .utf8).contains("osc9"))
    session.stop()
}

@Test func aTurnThatBreaksIsNeverShownAsWork() throws {
    let limit = try #require(try hook("StopFailure", ["error": "rate_limit", "error_details": "429", "last_assistant_message": "You've hit your limit"]))
    #expect(limit.activity == .limited && limit.reason == "You've hit your limit" && limit.started)
    let other = try #require(try hook("StopFailure", ["error": "server_error"]))
    #expect(other.activity == .failed && other.reason == "server_error")
    #expect(AgentLaunch.settings().contains("StopFailure"))
}

private let limitScreen = ["› Reply only with the word ready.", "", "■ You’ve hit your usage limit. Upgrade to Pro, visit", "settings to purchase more credits or try again at 6:34 PM.", "",
                           "  Approaching rate limits", "› 1. Switch model", "  2. Keep current model"]

@Test func codexErrorsAreReadFromTheScreen() {
    let limit = AgentEvent.codex(screen: limitScreen)
    #expect(limit?.activity == .limited)
    #expect(limit?.reason == "You’ve hit your usage limit. Upgrade to Pro, visit settings to purchase more credits or try again at 6:34 PM.")
    // After an old error, new work counts more.
    #expect(AgentEvent.codex(screen: limitScreen + ["› again", "", "◦ Working (3s • esc to interrupt)"]) == nil)
    #expect(AgentEvent.codex(screen: ["› hello", "• Hi, ■ is a square", ""]) == nil)
    #expect(AgentEvent.codex(screen: ["■ stream disconnected"])?.activity == .failed)
    #expect(AgentEvent.codex(screen: ["■ Conversation interrupted - tell the model"])?.activity == .idle)
}

/// A stand-in that writes the same as Codex when it reaches its limit, and then waits.
@MainActor @Test func aCodexLimitTurnsOnTheLight() async throws {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let program = folder.appendingPathComponent("codex")
    try "#!/bin/sh\ncat <<'END'\n\(limitScreen.joined(separator: "\n"))\nEND\nsleep 20\n".write(to: program, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    ShellEnvironment.shared.load()
    let session = Session(Program(name: "Codex", executable: program), folder: folder, prompt: "do it")
    session.launch()
    for _ in 0..<200 where session.activity != .limited { try await Task.sleep(for: .milliseconds(50)) }
    #expect(session.activity == .limited && session.reason.contains("6:34 PM") && session.needsYou && session.acceptsReply)
    session.stop()
}
