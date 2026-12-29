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
