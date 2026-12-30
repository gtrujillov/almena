import AppKit
import SwiftUI
import Testing
@testable import Almena

private func done(_ tool: String, _ input: [String: Any], _ more: [String: Any] = [:]) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["hook_event_name": "PostToolUse", "tool_name": tool, "tool_input": input].merging(more) { _, new in new })
}

private func folder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

private func repository(_ files: [String: String]) async throws -> URL {
    let folder = try folder()
    for (name, text) in files {
        let file = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }
    for command in [["init", "-q", "-b", "main"], ["config", "user.email", "demo@example.org"], ["config", "user.name", "Demo"], ["add", "."], ["commit", "-qm", "start"]] {
        try await Git().run(command, in: folder)
    }
    return folder
}

@MainActor @Test func theTrailTellsTheWayToTheSolution() throws {
    // The folder can come without its final slash.
    let project = URL(fileURLWithPath: try folder().path, isDirectory: false), trail = Trail(folder: project)
    defer { try? FileManager.default.removeItem(at: project) }
    try "a".write(to: project.appendingPathComponent("Pay.swift"), atomically: true, encoding: .utf8)
    func path(_ name: String) -> String { project.path + "/" + name }
    trail.receive(try done("Grep", ["pattern": "total()", "path": project.path]))
    trail.receive(try done("Read", ["file_path": path("Cart.swift")]))
    trail.receive(try done("Read", ["file_path": path("Cart.swift"), "offset": 200]))
    trail.receive(try done("Bash", ["command": "cat Pay.swift | grep \"total\" nothing.swift"]))
    trail.receive(try done("Read", ["file_path": path("Order.swift")], ["agent_id": "a", "agent_type": "Explore"]))
    trail.receive(try done("Read", ["file_path": "/etc/hosts"]))
    trail.receive(try done("Edit", ["file_path": path("Cart.swift")]), said: "I looked at it.\n\nThe total ignores the discount.")
    trail.receive(try done("Edit", ["file_path": path("Order.swift")]), said: "I looked at it.\n\nThe total ignores the discount.")
    // What was not done is not part of the way.
    trail.receive(try JSONSerialization.data(withJSONObject: ["hook_event_name": "PostToolUseFailure", "tool_name": "Edit", "tool_input": ["file_path": path("No.swift")]]))
    trail.receive(try JSONSerialization.data(withJSONObject: ["hook_event_name": "PreToolUse", "tool_name": "Read", "tool_input": ["file_path": path("No.swift")]]))

    let knowledge = Knowledge(folder: project)
    let route = Route(trail.visits, place: knowledge.place)
    #expect(route.stops.map(\.name) == ["total()", "Cart.swift", "Pay.swift", "Order.swift"])
    #expect(route.stops.map(\.kind) == [.search, .change, .named, .change])
    #expect(route.stops.map(\.said) == [nil, "The total ignores the discount.", nil, nil])
    // A command can change a file without the agent saying so. Git knows.
    #expect(Route(trail.visits, changed: ["Pay.swift"], place: knowledge.place).count(.change) == 3)
}

@MainActor @Test func theTrailComesBackWithTheSession() throws {
    let visits = [Visit(kind: .change, place: "/a/b", said: "why")]
    let saved = SavedSession(id: UUID(), name: "", note: "", folder: URL(fileURLWithPath: "/a"), programName: "", trail: visits)
    let data = try JSONEncoder().encode(saved)
    #expect(try JSONDecoder().decode(SavedSession.self, from: data).trail == visits)
    // The sessions of previous versions do not have one.
    var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    old["trail"] = nil
    #expect(try JSONDecoder().decode(SavedSession.self, from: JSONSerialization.data(withJSONObject: old)).trail == nil)
}

@MainActor @Test func aFileIsKnownUntilItsContentChanges() async throws {
    let project = try await repository(["app/Cart.swift": "one", "Other.swift": "x"]), store = try folder()
    defer { for item in [project, store] { try? FileManager.default.removeItem(at: item) } }
    let knowledge = Knowledge(folder: project.appendingPathComponent("app"), store: store)
    await knowledge.load()
    // Opened in a folder inside the repository, the paths are still those of the repository.
    #expect(knowledge.place(project.path + "/app/Cart.swift") == "app/Cart.swift" && knowledge.place(project.path + "/Other.swift") == "Other.swift")
    #expect(knowledge.place("/etc/hosts") == nil && knowledge.place(project.path + "-other/a") == nil)
    let file = project.appendingPathComponent("app/Cart.swift")
    let prints = await Knowledge.prints(["app/Cart.swift", "Gone.swift"], in: knowledge.root)
    #expect(prints["Gone.swift"] == "deleted")
    knowledge.mark("app/Cart.swift", print: prints["app/Cart.swift"])
    await knowledge.refresh()
    #expect(knowledge.states == ["app/Cart.swift": .reviewed])
    try "two".write(to: file, atomically: true, encoding: .utf8)
    await knowledge.refresh()
    #expect(knowledge.states == ["app/Cart.swift": .different])
    // Back to what you saw, you know it again.
    try "one".write(to: file, atomically: true, encoding: .utf8)
    await knowledge.refresh()
    #expect(knowledge.states == ["app/Cart.swift": .reviewed])
    knowledge.mark("app/Cart.swift", print: nil)
    #expect(knowledge.states.isEmpty)
}

@Test func whatChangedWhileItWasReadIsNotGivenAsSeen() async throws {
    let project = try folder()
    defer { try? FileManager.default.removeItem(at: project) }
    let start = Date.now.addingTimeInterval(-5)
    try "late".write(to: project.appendingPathComponent("a"), atomically: true, encoding: .utf8)
    #expect(await Knowledge.prints(["a"], in: project, before: start).isEmpty)
    #expect(await Knowledge.prints(["a"], in: project, before: .now.addingTimeInterval(5)).count == 1)
}

@MainActor @Test func yourWordsComeBackWithTheFiles() async throws {
    let project = try await repository(["Cart.swift": "one"]), store = try folder()
    let copy = store.appendingPathComponent("copy")
    defer { for item in [project, store] { try? FileManager.default.removeItem(at: item) } }
    try await Git().run(["worktree", "add", "-q", "-b", "task", copy.path], in: project)
    let knowledge = Knowledge(folder: project, store: store), apart = Knowledge(folder: copy, store: store), task = UUID()
    await knowledge.load()
    await apart.load()
    apart.explain(task, "The payment used the old total.", files: ["Cart.swift"])
    // What you understood in a separate copy is about the same project.
    #expect(knowledge.explanations(of: "Cart.swift").map(\.text) == ["The payment used the old total."])
    #expect(knowledge.explanations(of: "Other.swift").isEmpty)
    apart.explain(task, "Better words.", files: ["Cart.swift", "Pay.swift"])
    #expect(knowledge.explanation(task)?.files == ["Cart.swift", "Pay.swift"])
    let files = try FileManager.default.contentsOfDirectory(at: store, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
    let file = try #require(files.first)
    #expect(files.count == 1)
    #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
    #expect(Book(file).pages.explanations.map(\.text) == ["Better words."])
    apart.explain(task, "  \n", files: [])
    #expect(!FileManager.default.fileExists(atPath: file.path))
    // A file that cannot be read is kept aside.
    try "broken".write(to: file, atomically: true, encoding: .utf8)
    #expect(Book(file).pages == Book.Pages())
    #expect(try FileManager.default.contentsOfDirectory(atPath: store.path).contains { $0.contains("damaged") })
}

@MainActor private struct Mute: WorkspaceInteraction {
    func selectFolder(startingAt folder: URL) -> URL? { nil }
    func selectDocument(startingAt folder: URL) -> URL? { nil }
    func confirm(_ title: String, _ detail: String, action: String) -> Bool { false }
}

@MainActor private func writer(in view: NSView?) -> Writer? {
    guard let view else { return nil }
    return view as? Writer ?? view.subviews.lazy.compactMap { writer(in: $0) }.first
}

/// The real review: what you write in it is kept, also while the agent goes on.
@MainActor @Test func theReviewKeepsYourWords() async throws {
    let project = try await repository(["Cart.swift": "one\n", "Pay.swift": "one\n"])
    let work = Workspace(agents: AgentCatalog(), library: PromptLibrary(), interaction: Mute(), defaults: try #require(UserDefaults(suiteName: "almena-\(UUID().uuidString)")))
    let session = Session(Program(name: "Claude Code", executable: URL(fileURLWithPath: "/usr/local/bin/claude")), folder: project)
    let knowledge = work.knowledge(of: session)
    await session.history.mark("go").value
    try "two\n".write(to: project.appendingPathComponent("Cart.swift"), atomically: true, encoding: .utf8)
    let style = TerminalStyle(palette: Theme.almena.palette(.light), typeface: .system, size: 14, metaKey: false)
    func review() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ReviewPanel(session: session, work: work, style: style).frame(width: 440, height: 600))
        window.orderBack(nil)
        return window
    }
    func field(_ window: NSWindow) async throws -> Writer {
        for _ in 0..<100 {
            if let found = writer(in: window.contentView) { return found }
            try await Task.sleep(for: .milliseconds(50))
        }
        return try #require(writer(in: window.contentView))
    }
    let window = review()
    defer {
        window.close()
        knowledge.explain(session.id, "", files: [])
        session.history.forget()
        try? FileManager.default.removeItem(at: project)
    }
    let first = try await field(window)
    first.insertText("The total ignored the discount.", replacementRange: first.selectedRange())
    #expect(knowledge.explanation(session.id)?.files == ["Cart.swift"])
    try "two\n".write(to: project.appendingPathComponent("Pay.swift"), atomically: true, encoding: .utf8)
    let again = review()
    defer { again.close() }
    let second = try await field(again)
    for _ in 0..<100 where second.string.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
    #expect(second.string == "The total ignored the discount.")
    // The words are now about both files.
    for _ in 0..<100 where knowledge.explanation(session.id)?.files.count != 2 { try await Task.sleep(for: .milliseconds(50)) }
    #expect(knowledge.explanation(session.id)?.files == ["Cart.swift", "Pay.swift"])
}

@MainActor @Test func aFunctionWaitsUntilYouLookAtIt() async throws {
    let project = try await repository(["Cart.swift": "one"]), store = try folder()
    defer { for item in [project, store] { try? FileManager.default.removeItem(at: item) } }
    let knowledge = Knowledge(folder: project, store: store)
    await knowledge.load()
    func change(_ before: String, _ after: String) -> FunctionChange { FunctionChange(id: "Cart.total()", title: "Cart.total()", path: "Cart.swift", before: before, after: after) }
    func now(_ print: String) -> Survey.Function { Survey.Function(id: "Cart.total()", title: "Cart.total()", path: "Cart.swift", line: 1, end: 1, print: print) }
    // Nothing is said about what is not known.
    #expect(!knowledge.waits(now("a")))
    knowledge.meet([change("a", "b")])
    #expect(knowledge.waits(change("a", "b")) && knowledge.waits(now("b")))
    // Undone, there is nothing to look at.
    #expect(!knowledge.waits(now("a")))
    knowledge.look("Cart.total()", print: "b")
    #expect(!knowledge.waits(change("a", "b")) && !knowledge.waits(now("b")))
    // Another task does not forget what you saw, and changes it again.
    knowledge.meet([change("b", "c")])
    #expect(knowledge.waits(now("c")))
    // A file that you have reviewed has nothing left, and only its function changes later.
    let prints = await Knowledge.prints(["Cart.swift"], in: knowledge.root)
    knowledge.mark("Cart.swift", print: prints["Cart.swift"])
    #expect(!knowledge.waits(change("b", "c")))
    knowledge.meet([change("b", "c")])
    try "two".write(to: project.appendingPathComponent("Cart.swift"), atomically: true, encoding: .utf8)
    await knowledge.refresh()
    #expect(!knowledge.waits(now("c")) && knowledge.waits(now("d")))
}

/// What the first versions saved does not have the functions, and your words are not lost.
@Test func theOldBookCanBeRead() throws {
    let old = Data(#"{"reviewed":{"a":"1"},"explanations":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","text":"why","files":["a"],"date":0}]}"#.utf8)
    let pages = try JSONDecoder().decode(Book.Pages.self, from: old)
    #expect(pages.reviewed == ["a": "1"] && pages.explanations.first?.text == "why" && pages.seen.isEmpty)
    #expect(try JSONDecoder().decode(Book.Pages.self, from: JSONEncoder().encode(pages)) == pages)
}
