import Foundation
import Testing
@testable import Almena

private func data(_ name: String, _ more: [String: Any] = [:]) throws -> Data {
    try JSONSerialization.data(withJSONObject: more.merging(["hook_event_name": name, "session_id": "abc"]) { old, _ in old })
}

@MainActor @Test func logIsDrawnFromTheReports() throws {
    let talk = Talk(folder: URL(fileURLWithPath: "/tmp/app"))
    func say(_ text: String, _ index: Int, _ message: String, _ key: String) throws {
        talk.receive(try data("MessageDisplay", ["delta": text, "index": index, "message_id": message, "prompt_id": key]))
    }
    talk.receive(try data("UserPromptSubmit", ["prompt": "Fix it", "prompt_id": "p1"]))
    // Out of order.
    try say("world", 1, "m1", "p1")
    try say("Hello ", 0, "m1", "p1")
    talk.receive(try data("PreToolUse", ["tool_use_id": "a", "tool_name": "Edit", "tool_input": ["file_path": "/tmp/app/src/a.swift"]]))
    talk.receive(try data("PreToolUse", ["tool_use_id": "b", "tool_name": "Bash", "tool_input": ["command": "npm test"]]))
    talk.receive(try data("PreToolUse", ["tool_use_id": "z", "tool_name": "Bash", "tool_input": ["command": "x"], "agent_id": "helper"]))
    talk.receive(try data("PostToolUse", ["tool_use_id": "a", "tool_response": ["structuredPatch": [["oldStart": 4, "newStart": 4, "lines": [" a", "-b", "+c", "+d", " e"]]]]]))
    talk.receive(try data("PostToolUseFailure", ["tool_use_id": "b", "error": "exit 1"]))
    talk.receive(try data("PreToolUse", ["tool_use_id": "c", "tool_name": "Read", "tool_input": ["file_path": "/etc/hosts"]]))
    #expect(talk.turns.count == 1 && talk.turns[0].parts.count == 2)
    #expect(talk.turns[0].parts[0].text == "Hello world")
    #expect(talk.turns[0].steps.map(\.state) == [.done, .failed, .running])
    #expect(talk.turns[0].steps.map(\.detail) == ["src/a.swift", "npm test", "/etc/hosts"] && talk.turns[0].steps[1].output == "exit 1")
    #expect(talk.turns[0].edited == ["src/a.swift"])
    #expect(talk.turns[0].steps[0].changes == [.init(number: 4, kind: .same, text: "a"), .init(number: 5, kind: .removed, text: "b"),
        .init(number: 5, kind: .added, text: "c"), .init(number: 6, kind: .added, text: "d"), .init(number: 7, kind: .same, text: "e")])
    #expect(Talk.changes(["type": "create", "content": "x\ny", "structuredPatch": [Any]()]).map(\.text) == ["x", "y"])
    talk.settle()
    #expect(talk.turns[0].steps[2].state == .stopped)

    // A short answer is reported after the end of the turn, and even after the next message. It appears once.
    talk.receive(try data("UserPromptSubmit", ["prompt": "Ready?", "prompt_id": "p2"]))
    talk.receive(try data("Stop", ["last_assistant_message": "ready"]))
    #expect(talk.turns[1].parts.map(\.text) == ["ready"])
    talk.receive(try data("UserPromptSubmit", ["prompt": "Next", "prompt_id": "p3"]))
    try say("ready", 0, "m2", "p2")
    #expect(talk.turns[1].parts.map(\.text) == ["ready"] && talk.turns[2].parts.isEmpty)
    talk.receive(try data("SessionStart", ["source": "clear"]))
    #expect(talk.turns.isEmpty)
    talk.receive(Data("no".utf8))
}

@Test func messagesKeepTheirShape() {
    #expect(RichText.blocks("# Title\nOne\ntwo\n\n- a\n  - b\n1. c\n> q\n---\n```swift\nlet x = 1\n\n```\n| a | b |\n| - | - |") == [
        .heading("Title"), .paragraph("One\ntwo"), .item(mark: "•", depth: 0, "a"), .item(mark: "•", depth: 1, "b"),
        .item(mark: "1.", depth: 0, "c"), .quote("q"), .rule, .code("let x = 1\n", "swift"), .code("| a | b |\n| - | - |")])
    // Still being written.
    #expect(RichText.blocks("Look:\n```\nhalf") == [.paragraph("Look:"), .code("half")])
}

@MainActor @Test func severalPermissionsAreAnsweredInOrder() throws {
    let session = Session(Program(name: "Claude", executable: URL(fileURLWithPath: "/tmp/claude")), folder: URL(fileURLWithPath: "/tmp"))
    func ask(_ command: String) throws {
        session.receive(try data("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": command]]), ticket: command)
    }
    try ask("one"); try ask("two"); try ask("three")
    #expect(session.request?.detail == "one" && session.requests.count == 3)
    // Another tool ends: the agent still waits.
    session.receive(try data("PostToolUse", ["tool_name": "Read", "tool_input": ["file_path": "x"]]), ticket: nil)
    #expect(session.activity == .permission && session.requests.count == 3)
    session.decide(allow: true)
    #expect(session.activity == .permission && session.request?.detail == "two" && session.reason == "Bash: two")
    // The second one was answered in the terminal.
    session.receive(try data("PostToolUse", ["tool_name": "Bash", "tool_input": ["command": "two"]]), ticket: nil)
    #expect(session.activity == .permission && session.request?.detail == "three")
    session.decide(allow: false)
    #expect(session.activity == .working && session.request == nil)
    try ask("four")
    session.receive(try data("Stop", ["last_assistant_message": "Done"]), ticket: nil)
    #expect(session.activity == .finished && session.requests.isEmpty)
    session.stop()
}

/// Runs the real command of the hook, as the agent does.
@MainActor @Test func permissionsAreAnsweredOrLeftToTheTerminal() async throws {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var requests: [PermissionRequest] = []
    let spool = EventSpool(id: UUID(), root: root) { data, ticket in
        if let ticket, let request = PermissionRequest(data, ticket: ticket) { requests.append(request) }
    }
    try spool.start()
    func ask(_ command: String) throws -> (Process, Pipe) {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", AgentLaunch.permissionCommand]
        process.environment = ["ALMENA_EVENTS": spool.folder.path, "PATH": "/usr/bin:/bin"]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(try data("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": command]]))
        try input.fileHandleForWriting.close()
        return (process, output)
    }
    func finish(_ asked: (Process, Pipe)) async throws -> String {
        for _ in 0..<150 where asked.0.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        try #require(!asked.0.isRunning)
        #expect(asked.0.terminationStatus == 0)
        return String(decoding: asked.1.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
    func arrive(_ count: Int) async throws { for _ in 0..<150 where requests.count < count { try await Task.sleep(for: .milliseconds(20)) } }

    let allowed = try ask("npm test\nrm x")
    try await arrive(1)
    try #require(requests.count == 1)
    #expect(requests[0].detail == "npm test\nrm x" && requests[0].summary == "Bash: npm test" && allowed.0.isRunning)
    #expect(requests[0].ended(with: try data("PostToolUse", ["tool_name": "Bash", "tool_input": ["command": "npm test\nrm x"]])))
    #expect(!requests[0].ended(with: try data("PostToolUse", ["tool_name": "Bash", "tool_input": ["command": "ls"]])))
    spool.answer(requests[0].ticket, with: PermissionRequest.answer(allow: true))
    #expect(try await finish(allowed).contains(#""behavior":"allow""#))

    let denied = try ask("rm y"), inTerminal = try ask("ls")
    try await arrive(3)
    let no = try #require(requests.first { $0.detail == "rm y" }), other = try #require(requests.first { $0.detail == "ls" })
    spool.answer(no.ticket, with: PermissionRequest.answer(allow: false))
    #expect(try await finish(denied).contains(#""behavior":"deny""#))
    #expect(inTerminal.0.isRunning)
    spool.release(other.ticket)
    #expect(try await finish(inTerminal).isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: spool.folder.path).isEmpty)

    // Closing the session, or a crash that cleans its folder, never leaves the agent waiting.
    let closed = try ask("ls")
    try await arrive(4)
    spool.stop()
    #expect(try await finish(closed).isEmpty)
    #expect(PermissionRequest(try data("PermissionRequest", ["tool_name": "ExitPlanMode"]), ticket: "x") == nil)
}

@Test func companionsMoveWithoutJumpsAndKeepTheirBones() {
    #expect(keyed(0, [(0, 1), (0.5, 3), (1, 1)]) == 1 && keyed(0.5, [(0, 1), (0.5, 3), (1, 1)]) == 3 && keyed(1, [(0, 1), (0.5, 3), (1, 1)]) == 1)
    let middle = keyed(0.25, [(0, 1), (0.5, 3), (1, 1)])
    #expect(abs(middle - 2) < 0.0001)
    let knee = Pose.joint(.zero, CGPoint(x: 0, y: 0.3), bone: 0.24, side: 1)
    #expect(abs(hypot(knee.x, knee.y) - 0.24) < 0.0001)
    #expect(Companion.allCases.allSatisfy { $0.length > 0 && !$0.name.isEmpty })
}

@MainActor @Test func theConversationCanBeSearched() throws {
    let talk = Talk(folder: URL(fileURLWithPath: "/tmp"))
    func tell(_ name: String, _ more: [String: Any]) throws {
        talk.receive(try JSONSerialization.data(withJSONObject: more.merging(["hook_event_name": name]) { old, _ in old }))
    }
    try tell("UserPromptSubmit", ["prompt_id": "1", "prompt": "Añade el botón"])
    try tell("PreToolUse", ["tool_use_id": "t", "tool_name": "Bash", "tool_input": ["command": "npm test"]])
    try tell("MessageDisplay", ["prompt_id": "1", "message_id": "m", "index": 0, "delta": "The Button is ready"])
    let turn = try #require(talk.turns.first)
    #expect(talk.find("BOTON") == [Talk.Place(turn: turn.id)])
    #expect(talk.find("npm") == [Talk.Place(turn: turn.id, part: "t")])
    #expect(talk.find("button ").map(\.part) == ["m"] && talk.find(" ").isEmpty && talk.find("zzz").isEmpty)
    #expect(turn.answer == "The Button is ready")
}
