import Foundation
import Testing
@testable import Almena

private func data(_ name: String, _ more: [String: Any] = [:]) throws -> Data {
    try JSONSerialization.data(withJSONObject: more.merging(["hook_event_name": name, "session_id": "abc"]) { old, _ in old })
}

private func project() throws -> URL {
    let root = URL(fileURLWithPath: "/private/tmp/almena-\(UUID().uuidString)")
    for folder in ["src/deep", "build", ".git-not"] { try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true) }
    for file in ["src/a.swift", "src/deep/cartón b.swift", "build/out.o", "readme.md"] { try "x\n".write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8) }
    return root
}

@MainActor @Test func helpersAppearWithTheirTaskAndFiles() throws {
    let crew = Crew(folder: URL(fileURLWithPath: "/p"))
    crew.receive(try data("UserPromptSubmit", ["prompt": "Go"]))
    crew.receive(try data("PreToolUse", ["tool_use_id": "t1", "tool_name": "Agent", "tool_input": ["subagent_type": "Explore", "description": "Find the cart", "prompt": "…"]]))
    crew.receive(try data("SubagentStart", ["agent_id": "h1", "agent_type": "Explore"]))
    crew.receive(try data("PreToolUse", ["agent_id": "h1", "agent_type": "Explore", "tool_use_id": "r", "tool_name": "Read", "tool_input": ["file_path": "/p/a.swift"]]))
    crew.receive(try data("PreToolUse", ["tool_use_id": "e", "tool_name": "Edit", "tool_input": ["file_path": "/p/b.swift"]]))
    #expect(crew.helpers.map(\.name) == ["Explore"] && crew.helpers[0].task == "Find the cart" && crew.helpers[0].working)
    #expect(crew.touch("/p/a.swift")?.kind == .read && crew.touch("/p/a.swift")?.now == true)
    #expect(crew.touch("/p/b.swift")?.kind == .edited && crew.touch("/p/c.swift") == nil)
    crew.receive(try data("PostToolUse", ["agent_id": "h1", "agent_type": "Explore", "tool_use_id": "r", "tool_name": "Read"]))
    #expect(crew.touch("/p/a.swift")?.now == false)
    // The agent's own helpers do not say what they are.
    crew.receive(try data("SubagentStop", ["agent_id": "secret", "agent_type": ""]))
    crew.receive(try data("PreToolUse", ["agent_id": "secret", "tool_use_id": "s", "tool_name": "Read", "tool_input": ["file_path": "/p/z"]]))
    #expect(crew.helpers.count == 1)
    crew.receive(try data("SubagentStop", ["agent_id": "h1", "agent_type": "Explore"]))
    #expect(crew.helpers[0].working == false)
    crew.receive(try data("UserPromptSubmit", ["prompt": "More"]))
    #expect(crew.helpers.isEmpty && crew.touch("/p/b.swift") == nil)
}

@MainActor @Test func twoHelpersAlikeGetTheirTaskWhenItIsCertain() throws {
    let crew = Crew(folder: URL(fileURLWithPath: "/p"))
    for (call, task) in [("t1", "One"), ("t2", "Two")] {
        crew.receive(try data("PreToolUse", ["tool_use_id": call, "tool_name": "Task", "tool_input": ["subagent_type": "Explore", "description": task]]))
    }
    for id in ["h2", "h1"] { crew.receive(try data("SubagentStart", ["agent_id": id, "agent_type": "Explore"])) }
    #expect(crew.helpers.map(\.task) == ["", ""])
    crew.receive(try data("PostToolUse", ["tool_use_id": "t1", "tool_name": "Task", "tool_response": ["agentId": "h1"]]))
    #expect(crew.helpers.map(\.task) == ["", "One"])
}

@MainActor @Test func filesShowWhatChangedAndStayInside() async throws {
    let root = try project()
    defer { try? FileManager.default.removeItem(at: root) }
    let git = Git()
    try "build/\n".write(to: root.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
    for command in [["init", "-q"], ["config", "user.email", "a@example.org"], ["config", "user.name", "A"], ["add", "."], ["commit", "-qm", "x"]] { try await git.run(command, in: root) }
    try "y\n".write(to: root.appendingPathComponent("src/deep/cartón b.swift"), atomically: true, encoding: .utf8)
    try "y\n".write(to: root.appendingPathComponent("new\nline.txt"), atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("out"), withDestinationURL: URL(fileURLWithPath: "/etc"))
    let files = ProjectFiles(root: root)
    await files.refresh()
    func path(_ name: String) -> String { files.root.path + "/" + name }
    #expect(files.rows.map(\.node.name) == [".git-not", "build", "src", ".gitignore", "new\nline.txt", "out", "readme.md"])
    let link = try #require(files.rows.first { $0.node.name == "out" }?.node)
    #expect(link.link && !link.folder)
    #expect(files.changes[path("src/deep/cartón b.swift")] == .modified && files.changes[path("new\nline.txt")] == .new)
    #expect(files.stirred == [path("src"), path("src/deep")])
    #expect(files.isIgnored(path("build/out.o")) && !files.isIgnored(path("src/a.swift")))
    let source = try #require(files.rows.first { $0.node.name == "src" }?.node)
    await files.toggle(source)
    #expect(files.rows.filter { $0.depth == 1 }.map(\.node.name) == ["deep", "a.swift"])
    #expect(await files.search("CARTON").map(\.name) == ["cartón b.swift"])
    #expect(await files.search("out.o").isEmpty)
    await files.toggle(source)
    #expect(files.rows.allSatisfy { $0.depth == 0 })
    // Opened through a link, and from a folder inside the repository.
    let link2 = URL(fileURLWithPath: root.path + "-link")
    try FileManager.default.createSymbolicLink(at: link2, withDestinationURL: root.appendingPathComponent("src"))
    defer { try? FileManager.default.removeItem(at: link2) }
    let inner = ProjectFiles(root: link2)
    await inner.refresh()
    #expect(inner.changes == [inner.root.path + "/deep/cartón b.swift": .modified])
    let crew = Crew(folder: link2)
    crew.receive(try data("PreToolUse", ["tool_use_id": "1", "tool_name": "Read", "tool_input": ["file_path": root.path + "/src/a.swift"]]))
    #expect(crew.touch(inner.root.path + "/a.swift")?.kind == .read)
}

@MainActor @Test func aPathIsWrittenWithoutRunningAnything() {
    let root = URL(fileURLWithPath: "/tmp/app")
    let agent = Session(Program(name: "Claude Code", executable: URL(fileURLWithPath: "/bin/claude")), folder: root)
    let shell = Session(Program(name: "Terminal", executable: nil), folder: root)
    #expect(agent.mentionText(root.appendingPathComponent("a.swift")) == "@a.swift ")
    #expect(agent.mentionText(root.appendingPathComponent("a b.swift")) == "@\"a b.swift\" ")
    #expect(shell.mentionText(root.appendingPathComponent("it's $(x).txt")) == "'it'\\''s $(x).txt' ")
    #expect(shell.mentionText(root.appendingPathComponent("a\nrm.txt")) == nil)
}

@MainActor @Test func aLateHelperDoesNotKeepTheSessionBusy() throws {
    let session = Session(Program(name: "Claude Code", executable: URL(fileURLWithPath: "/bin/claude")), folder: URL(fileURLWithPath: "/tmp/app"))
    session.receive(try data("UserPromptSubmit", ["prompt": "Go"]), ticket: nil)
    #expect(session.activity == .working)
    session.receive(try data("Stop"), ticket: nil)
    let ended = session.activity
    #expect(ended != .working)
    session.receive(try data("PostToolUse", ["agent_id": "h", "agent_type": "Explore", "tool_name": "Read"]), ticket: nil)
    #expect(session.activity == ended)
    session.receive(try data("PostToolUse", ["tool_name": "Read"]), ticket: nil)
    #expect(session.activity == .working)
}
