import Foundation
import Testing
@testable import Almena

@MainActor private final class Answers: WorkspaceInteraction {
    var accepts = true
    var asked = 0
    func selectFolder(startingAt folder: URL) -> URL? { nil }
    func selectDocument(startingAt folder: URL) -> URL? { nil }
    func confirm(_ title: String, _ detail: String, action: String) -> Bool { asked += 1; return accepts }
}

private final class MemoryStore: WorkspaceStoring {
    var saved: SavedWorkspace?
    func load() -> SavedWorkspace? { saved }
    func save(_ workspace: SavedWorkspace) { saved = workspace }
}

@MainActor private final class Notices: Notifying {
    var open: ((UUID) -> Void)?
    var posted: [UUID] = []
    var count = 0
    func requestAccess() {}
    func post(session: UUID, title: String, body: String) { posted.append(session) }
    func clear(session: UUID) {}
    func badge(_ count: Int) { self.count = count }
}

private final class NoAgents: AgentStoring {
    func load() -> [String]? { [] }
    func save(_ paths: [String]) {}
    func options() -> [String: String] { [:] }
    func save(options: [String: String]) {}
}

@MainActor private func workspace(_ store: MemoryStore = MemoryStore(), _ notices: Notices? = nil,
                                  _ answers: Answers? = nil) -> Workspace {
    let defaults = UserDefaults(suiteName: "almena.tests.\(UUID().uuidString)")!
    return Workspace(agents: AgentCatalog(store: NoAgents(), presets: []), library: PromptLibrary(defaults: defaults),
                     interaction: answers ?? Answers(), defaults: defaults, store: store, notifier: notices)
}

private let agent = Program(name: "Claude Code", executable: URL(fileURLWithPath: "/usr/local/bin/claude"))
private let place = URL(fileURLWithPath: "/tmp")

@MainActor @Test func inboxPutsBlockedAgentsFirst() {
    let notices = Notices()
    let work = workspace(MemoryStore(), notices)
    for _ in 0..<3 { work.add(agent, in: place) }
    work.sessions[0].receive(AgentEvent(activity: .finished, reason: "ok"), watched: false)
    work.sessions[1].receive(AgentEvent(activity: .permission, reason: "Bash"), watched: false)
    #expect(work.inbox.map(\.id) == [work.sessions[1].id, work.sessions[0].id])
    #expect(notices.posted.count == 2 && notices.count == 2)
    work.answerNext()
    #expect(work.selected == work.sessions[1].id)
    work.answerNext()
    #expect(work.selected == work.sessions[0].id)
    // Looking at a finished turn settles it. A permission stays until it is answered.
    #expect(work.inbox.map(\.id) == [work.sessions[1].id])
    work.sessions[1].receive(AgentEvent(activity: .working))
    #expect(work.inbox.isEmpty && notices.count == 0)
}

@MainActor @Test func watchedAgentsDoNotInterrupt() {
    let notices = Notices()
    let work = workspace(MemoryStore(), notices)
    work.add(agent, in: place)
    work.sessions[0].receive(AgentEvent(activity: .finished, reason: "ok"), watched: true)
    #expect(notices.posted.isEmpty && work.inbox.isEmpty)
    work.sessions[0].receive(AgentEvent(activity: .question, onlyIfWorking: true), watched: false)
    #expect(work.inbox.isEmpty)
}

@MainActor @Test func repliesNeverAnswerAPermissionDialog() {
    let work = workspace()
    work.add(agent, in: place)
    work.sessions[0].receive(AgentEvent(activity: .permission), watched: false)
    #expect(!work.sessions[0].reply("yes"))
}

@MainActor @Test func sessionsComeBackAfterReopening() throws {
    let store = MemoryStore()
    let work = workspace(store)
    work.add(agent, in: place, name: "Login")
    work.sessions[0].note = "half way"
    work.sessions[0].receive(AgentEvent(activity: .working, conversation: "talk", started: true))
    work.split(.vertical)
    work.save()
    let again = workspace(store)
    #expect(again.sessions.map(\.name) == ["Login", "Terminal"])
    #expect(again.sessions[0].note == "half way" && again.sessions[0].conversation == "talk")
    #expect(!again.sessions[0].started)
    #expect(again.selected == work.selected && again.layout == work.layout)
    let saved = try #require(store.saved)
    #expect(try JSONDecoder().decode(SavedWorkspace.self, from: JSONEncoder().encode(saved)) == saved)
}

@MainActor @Test func conversationsWithoutMessagesAreNotResumed() {
    let work = workspace()
    work.add(agent, in: place)
    work.sessions[0].receive(AgentEvent(activity: .idle, conversation: "empty"))
    #expect(work.sessions[0].conversation == nil)
}

@MainActor @Test func closingAsksOnlyWhenSomethingIsRunning() {
    let answers = Answers()
    let work = workspace(MemoryStore(), nil, answers)
    work.add(agent, in: place)
    work.close(work.sessions[0])
    #expect(work.sessions.isEmpty && answers.asked == 0 && work.layout == nil)
}

@Test func panesSplitResizeAndCloseWithoutLosingSpace() {
    let a = UUID(), b = UUID(), c = UUID()
    let layout = PaneLayout.leaf(a).splitting(a, axis: .horizontal, adding: b).splitting(b, axis: .vertical, adding: c)
    let result = layout.frames(in: CGRect(x: 0, y: 0, width: 1009, height: 609))
    #expect(result.panes[a] == CGRect(x: 0, y: 0, width: 500, height: 609))
    #expect(result.panes[b] == CGRect(x: 509, y: 0, width: 500, height: 300))
    #expect(result.panes[c] == CGRect(x: 509, y: 309, width: 500, height: 300))
    #expect(layout.sessions == [a, b, c] && result.dividers.count == 2)
    #expect(layout.removing(b)?.sessions == [a, c])
    #expect(PaneLayout.leaf(a).removing(a) == nil)
    let narrow = layout.resizing(result.dividers[0].id, to: 0).frames(in: CGRect(x: 0, y: 0, width: 1009, height: 609))
    #expect(narrow.panes[a]?.width == 150)
}

@Test func taskTitlesComeFromTheRequest() {
    var draft = TaskDraft(program: agent, folder: place, prompt: "# Fix the login button on small screens please\nmore")
    #expect(draft.title == "Fix the login button on")
    draft.name = " Login "
    #expect(draft.title == "Login")
    #expect(TaskDraft(program: agent, folder: place).title == "Claude Code")
}

@MainActor @Test func finishedTasksAreCheckedBeforeAskingForAttention() async throws {
    ShellEnvironment.shared.load(["PATH": "/usr/bin:/bin"])
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let notices = Notices(), store = MemoryStore()
    let work = workspace(store, notices)
    func settle(_ done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        #expect(done())
    }
    var draft = TaskDraft(program: agent, folder: folder, prompt: "Write ready.txt")
    draft.criteria = [Criterion("test -f ready.txt", runs: true)]
    draft.pendingCriterion = "It reads well"
    try await work.start(draft)
    let session = work.sessions[0], proof = session.verification
    #expect(proof.agreement.criteria.map(\.runs) == [true, false])

    session.receive(AgentEvent(activity: .finished, reason: "Done"), watched: false)
    #expect(proof.busy && work.inbox.isEmpty && notices.posted.isEmpty)
    try await settle { !notices.posted.isEmpty }
    #expect(notices.posted.count == 1 && work.inbox.count == 1)
    #expect(proof.score == .init(passed: 0, failed: 1, total: 2) && proof.failures?.contains("test -f ready.txt") == true)

    // More work makes every result outdated, and the next turn checks again.
    session.receive(AgentEvent(activity: .working, started: true))
    await proof.refresh()
    #expect(proof.score.failed == 0 && proof.failures == nil)
    try "x".write(to: folder.appendingPathComponent("ready.txt"), atomically: true, encoding: .utf8)
    session.receive(AgentEvent(activity: .finished, reason: "Done"), watched: false)
    try await settle { notices.posted.count == 2 }
    #expect(proof.score == .init(passed: 1, failed: 0, total: 2))
    proof.mark(proof.agreement.criteria[1], true)
    try await settle { proof.score.passed == 2 }
    #expect(store.saved?.sessions[0].agreement == proof.agreement)

    // Agreement and results come back when the app reopens.
    #expect(workspace(store).sessions[0].verification.agreement == proof.agreement)
    work.sessions.forEach { $0.stop() }
}

@Test func workspacesSavedByEarlierVersionsStillOpen() throws {
    let old = """
        {"sessions":[{"id":"\(UUID().uuidString)","name":"Login","note":"","folder":"file:///tmp/","programName":"Terminal"}]}
        """
    #expect(try JSONDecoder().decode(SavedWorkspace.self, from: Data(old.utf8)).sessions[0].agreement == nil)
}

@MainActor @Test func silentAgentsAreNotTakenForBusyOnes() async throws {
    ShellEnvironment.shared.load(["PATH": "/usr/bin:/bin"])
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("claude")
    try "#!/bin/sh\nexec sleep 30\n".write(to: file, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    let session = Session(Program(name: "Claude Code", executable: file), folder: folder, prompt: "Hello")
    session.launch()
    for _ in 0..<60 where session.activity != .working { try await Task.sleep(for: .milliseconds(50)) }
    #expect(session.activity == .working && !session.reply("too early"))
    session.suspectQuestion(watched: false)
    #expect(session.activity == .question && session.needsYou && !session.reply("too early"))
    session.receive(AgentEvent(activity: .idle, conversation: "talk"))
    #expect(!session.needsYou && session.acceptsReply)
    session.suspectQuestion(watched: false)
    #expect(session.activity == .idle)
    session.stop()
}

@MainActor @Test func projectsKeepTheirLookAndTheirPlace() throws {
    let store = MemoryStore(), work = workspace(store)
    let one = URL(fileURLWithPath: "/tmp"), two = URL(fileURLWithPath: "/usr")
    work.add(agent, in: one, name: "a")
    work.add(agent, in: two, name: "b")
    work.add(agent, in: one, name: "c")
    #expect(work.projects == [one, two] && work.ordered.map(\.name) == ["a", "c", "b"])
    work.pin(two, true)
    #expect(work.projects == [two, one] && work.ordered.map(\.name) == ["b", "a", "c"])
    work.set(ProjectLook(folder: one, name: " Shop ", emoji: "🛒", color: .teal))
    #expect(work.projectName(one) == "Shop" && work.projectName(two) == "usr")

    // It survives closing the app, and a pinned project survives without sessions.
    let again = workspace(store)
    #expect(again.look(one).emoji == "🛒" && again.look(one).color == .teal && again.projects == [two, one])
    let session = try #require(again.sessions(in: two).first)
    again.close(session)
    #expect(again.projects == [two, one] && again.sessions(in: two).isEmpty)
    again.pin(two, false)
    #expect(again.projects == [one] && again.looks.map(\.folder) == [one])

    // A file saved by an earlier version has no looks.
    let old = try JSONDecoder().decode(SavedWorkspace.self, from: Data(#"{"sessions":[]}"#.utf8))
    #expect(old.looks == nil)
}

@Test func onlyOneEmojiIsKept() {
    #expect(ProjectLook.emoji(in: "🚀🛒") == "🛒")
    #expect(ProjectLook.emoji(in: "👩‍💻") == "👩‍💻" && ProjectLook.emoji(in: "🇪🇸") == "🇪🇸" && ProjectLook.emoji(in: "❤️") == "❤️")
    #expect(ProjectLook.emoji(in: "a1#") == "")
}

@MainActor @Test func aTaskStartsOnlyInAPreparedCopy() async throws {
    let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let root = base.appendingPathComponent("repo"), git = Git()
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: base) }
    try await git.run(["init", "-q"], in: root)
    try await git.run(["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "start", "--allow-empty"], in: root)
    ShellEnvironment.shared.load()
    let work = workspace()
    var draft = TaskDraft(program: agent, folder: root, prompt: "do it", separate: true, setup: "echo broken; exit 3")
    do {
        try await work.start(draft)
        Issue.record("It started without being ready")
    } catch { #expect(error.localizedDescription.contains("broken")) }
    let copies = base.appendingPathComponent("repo-worktrees")
    let left = try FileManager.default.contentsOfDirectory(atPath: copies.path)
    #expect(work.sessions.isEmpty && left.isEmpty)

    draft.setup = "echo ready > made.txt"
    try await work.start(draft)
    let session = try #require(work.sessions.first)
    #expect(FileManager.default.fileExists(atPath: session.folder.appendingPathComponent("made.txt").path))
    #expect(session.worktree?.branch == "almena/do-it" && work.project(session) == session.worktree?.repository)
    session.stop()
}
