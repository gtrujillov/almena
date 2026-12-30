import Foundation
import Testing
@testable import Almena

@MainActor private struct Quiet: WorkspaceInteraction {
    func selectFolder(startingAt folder: URL) -> URL? { nil }
    func selectDocument(startingAt folder: URL) -> URL? { nil }
    func confirm(_ title: String, _ detail: String, action: String) -> Bool { false }
}

@MainActor private func workspace() throws -> Workspace {
    let defaults = try #require(UserDefaults(suiteName: "almena-\(UUID().uuidString)"))
    defaults.set(FileManager.default.temporaryDirectory, forKey: "workspace")
    return Workspace(agents: AgentCatalog(), library: PromptLibrary(), interaction: Quiet(), defaults: defaults)
}

@MainActor private func wait(_ seconds: Double, until done: () -> Bool) async throws {
    let end = Date.now.addingTimeInterval(seconds)
    while !done(), .now < end { try await Task.sleep(for: .milliseconds(50)) }
}

@MainActor private func write(_ text: String, in session: Session) {
    session.terminal.terminalDelegate?.send(source: session.terminal, data: ArraySlice(text.utf8))
}

@Test func agentsAreRecognizedByHowTheyWereStarted() {
    #expect(ForegroundProgram.kind(of: ["claude", "--resume"]) == .claude)
    #expect(ForegroundProgram.kind(of: ["/opt/homebrew/bin/codex"]) == .codex)
    #expect(ForegroundProgram.kind(of: ["/usr/local/bin/node", "/usr/local/bin/claude"]) == .claude)
    #expect(ForegroundProgram.kind(of: ["vim", "claude"]) == nil)
    #expect(ForegroundProgram.kind(of: ["-zsh"]) == nil)
    #expect(ForegroundProgram.kind(of: ["other"]) == nil)
    #expect(ForegroundProgram.kind(of: []) == nil)
}

@MainActor @Test func anAgentOpenedByHandIsNoticedWithItsFolder() async throws {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("almena-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = Session(.shell, folder: FileManager.default.temporaryDirectory)
    session.launch()
    defer { session.stop() }
    #expect(session.untouched && session.guest == nil)
    write("cd '\(folder.path)' && (exec -a claude sleep 30)\r", in: session)
    #expect(!session.untouched)
    try await wait(20) { session.guest != nil }
    #expect(session.guest?.kind == .claude)
    #expect(session.guest?.folder.lastPathComponent == folder.lastPathComponent)
    // It goes away with the program.
    write("\u{3}", in: session)
    try await wait(10) { session.guest == nil }
    #expect(session.guest == nil)
}

@MainActor @Test func anUntouchedTerminalBecomesTheAgentInItsPlace() throws {
    let work = try workspace()
    work.add(.shell)
    work.split(.horizontal, with: .shell)
    let first = work.sessions[0], second = work.sessions[1]
    defer { work.sessions.forEach { $0.stop() } }
    let agent = Program(name: "Claude Code", executable: URL(fileURLWithPath: "/usr/bin/true"))
    work.swap(second, for: agent)
    #expect(work.sessions.count == 2) // Not started yet: there is nothing to replace.
    #expect(work.sessions[1].id == second.id)
    second.launch()
    work.swap(second, for: agent)
    #expect(work.sessions.map(\.program) == [.shell, agent])
    #expect(work.layout?.sessions == [first.id, work.sessions[1].id])
    #expect(work.selected == work.sessions[1].id)
    first.launch()
    write("l", in: first)
    work.swap(first, for: agent)
    #expect(work.sessions[0].id == first.id)
}

@MainActor @Test func theReadableViewComesBackAfterOneAnswer() throws {
    let session = Session(Program(name: "Claude Code", executable: URL(fileURLWithPath: "/usr/local/bin/claude")), folder: FileManager.default.temporaryDirectory)
    session.friendly = true
    session.lendTerminal()
    #expect(!session.friendly)
    session.receive(AgentEvent(activity: .working))
    #expect(session.friendly)
    // Who chooses the terminal keeps it.
    session.changeView()
    session.receive(AgentEvent(activity: .working))
    #expect(!session.friendly)
}
