import AppKit
import SwiftTerm
import Observation

@MainActor @Observable
final class Session: Identifiable, LocalProcessTerminalViewDelegate {
    let id: UUID
    let program: Program
    let folder: URL
    let worktree: Worktree?
    var name: String
    var note = ""
    private(set) var ended = false
    private(set) var exitCode: Int32?
    private(set) var launchIssue: String?
    private(set) var started = false

    private(set) var activity = Activity.idle
    private(set) var reason = ""
    private(set) var since = Date.now
    /// Something happened that the user has not looked at yet.
    private(set) var unread = false
    var needsYou: Bool { !ended && activity.blocks || unread }

    /// Agent conversation that can be resumed after reopening the app.
    private(set) var conversation: String?
    private(set) var pendingPrompt: String?
    var comments: [ReviewComment] = []
    var active = false

    @ObservationIgnored let terminal = LiveTerminal(frame: NSRect(x: 0, y: 0, width: 820, height: 520))
    @ObservationIgnored var onEvent: ((Session, Bool) -> Void)?
    @ObservationIgnored var onFocus: ((Session) -> Void)?
    @ObservationIgnored private var prompt: String?
    @ObservationIgnored private let resumes: Bool
    @ObservationIgnored private var currentConversation = UUID().uuidString.lowercased()
    @ObservationIgnored private var spool: EventSpool?

    var status: String {
        if let launchIssue { return launchIssue }
        if ended {
            if let exitCode, exitCode != 0 { return L("Process ended · Code {0}", String(exitCode)) }
            return L("Session ended")
        }
        if !started { return L("Paused. It starts when you open it.") }
        return program.executable == nil && activity == .idle ? L("Terminal") : activity.title
    }

    init(_ program: Program, folder: URL, name: String? = nil, prompt: String? = nil, worktree: Worktree? = nil,
         id: UUID = UUID(), conversation: String? = nil) {
        self.id = id
        self.program = program
        self.folder = folder
        self.name = name ?? program.name
        self.prompt = prompt
        self.worktree = worktree
        self.conversation = conversation
        resumes = conversation != nil
        if let conversation { currentConversation = conversation }
        terminal.configure()
        terminal.processDelegate = self
        terminal.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        terminal.typed = { [weak self] in self?.userTyped($0) }
        terminal.focused = { [weak self] in if let self { self.onFocus?(self) } }
    }

    func launch() {
        guard !started, !ended else { return }
        started = true
        if program.executable == nil { start(environment: nil) }
        else { ShellEnvironment.shared.whenReady { [weak self] in self?.start(environment: ShellEnvironment.shared) } }
    }

    private func start(environment: ShellEnvironment?) {
        guard !ended else { return }
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &directory), directory.boolValue else {
            fail(L("The folder no longer exists: {0}", folder.path))
            return
        }
        do {
            guard let agent = program.executable, let environment else {
                terminal.runShell(in: folder)
                return
            }
            let target = try ExecutablePolicy.checked(agent)
            let spool = EventSpool(id: id) { [weak self] in
                if let event = AgentEvent.claude($0) { self?.receive(event) }
            }
            if program.kind == .claude { try spool.start() }
            self.spool = spool
            let launch = AgentLaunch.make(kind: program.kind, options: program.options, prompt: prompt,
                                          conversation: currentConversation, resume: resumes, events: spool.folder)
            pendingPrompt = launch.pendingPrompt
            if prompt?.isEmpty == false, launch.pendingPrompt == nil { change(to: .working, reason: "") }
            prompt = nil
            terminal.run(target, arguments: launch.arguments,
                         environment: environment.forAgents(adding: launch.environment), in: folder)
        } catch { fail(error.localizedDescription) }
    }

    private func fail(_ message: String) {
        launchIssue = message
        ended = true
        terminal.feed(text: message)
    }

    func stop() {
        if started && !ended { terminal.terminate() }
        ended = true
        unread = false
        spool?.stop()
    }

    func focus() {
        guard active, let window = terminal.window, window.attachedSheet == nil else { return }
        launch()
        if window.firstResponder !== terminal { window.makeFirstResponder(terminal) }
    }

    func find() {
        let item = NSMenuItem()
        item.tag = NSTextFinder.Action.showFindInterface.rawValue
        terminal.performTextFinderAction(item)
    }

    // MARK: Activity

    private var isWatched: Bool { active && NSApp?.isActive == true && terminal.window?.isKeyWindow == true }

    func receive(_ event: AgentEvent, watched: Bool? = nil) {
        guard !ended else { return }
        if let id = event.conversation {
            // A fresh conversation has nothing to resume until the first message.
            if id != currentConversation { conversation = nil }
            currentConversation = id
        }
        if event.started { conversation = currentConversation }
        guard let next = event.activity, !event.onlyIfWorking || activity == .working else {
            onEvent?(self, false)
            return
        }
        change(to: next, reason: event.reason, watched: watched ?? isWatched)
    }

    private func change(to next: Activity, reason: String, watched: Bool = true) {
        let same = next == activity && reason == self.reason
        activity = next
        self.reason = reason
        if !same { since = .now }
        let alert = next.urgency < Activity.working.urgency && !watched
        unread = alert
        onEvent?(self, alert)
    }

    func seen() {
        if unread { unread = false }
    }

    private func userTyped(_ bytes: ArraySlice<UInt8>) {
        guard program.executable != nil, bytes.count == 1, let key = bytes.first else { return }
        if key == 13, let pendingPrompt, !pendingPrompt.isEmpty, activity == .working { self.pendingPrompt = nil }
        if activity.blocks {
            // The answer went through. The next event from the agent will confirm the state.
            if key == 13 || (49...57).contains(key) || key == 121 { change(to: .working, reason: "") }
            else if key == 27 || key == 3 { change(to: .idle, reason: "") }
        } else if program.kind == .codex, key == 13, activity != .working {
            change(to: .working, reason: "")
        } else if activity == .working, key == 27 || key == 3 {
            change(to: .idle, reason: "")
        }
    }

    /// A pasted reply could accept a permission dialog, so those are only answered in the terminal.
    var acceptsReply: Bool { started && !ended && program.executable != nil && !activity.blocks }

    @discardableResult
    func reply(_ text: String) -> Bool {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard acceptsReply, !message.isEmpty else { return false }
        terminal.pasteText(message)
        // Agents treat a Return that arrives with the paste as part of the text.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, !self.ended, !self.activity.blocks else { return }
            self.terminal.send([13])
            if self.program.kind != .other { self.change(to: .working, reason: "") }
        }
        return true
    }

    func insertPendingPrompt() {
        guard let text = pendingPrompt, started, !ended else { return }
        terminal.pasteText(text)
        pendingPrompt = nil
    }

    // MARK: Terminal delegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        guard !ended else { return }
        spool?.drain()
        spool?.stop()
        self.exitCode = exitCode
        ended = true
        if program.executable != nil, !isWatched {
            unread = true
            reason = status
            activity = exitCode == 0 ? .finished : .failed
            since = .now
            onEvent?(self, true)
        } else { onEvent?(self, false) }
    }
    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        launchIssue = L("Could not start")
        ended = true
        spool?.stop()
        onEvent?(self, false)
    }
    func notificationPosted(source: LocalProcessTerminalView, title: String, body: String) {
        if program.kind == .codex { receive(.codex(title: title, body: body)); return }
        // This agent already reports through its events, with more detail.
        guard program.kind != .claude else { return }
        receive(AgentEvent(activity: .notice, reason: body.isEmpty ? title : body))
    }
    func bellRang(source: LocalProcessTerminalView, style: BellStyle) {
        guard program.kind == .other, !isWatched else { return }
        receive(AgentEvent(activity: .notice, reason: L("The terminal rang its bell.")))
    }
}
