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
    /// While the checks run there is nothing to decide yet.
    var needsYou: Bool { !ended && activity.blocks || unread && !verification.busy }
    let verification: Verification
    let examiner: Examiner
    /// Looks again at what changed since the task began.
    func examine() async { await examiner.refresh(commands: verification.agreement.commands.map(\.text)) }
    let history: History
    let talk: Talk
    let crew: Crew
    let trail: Trail
    let flow: FlowReader
    /// The flow takes the place of the conversation. The agent goes on behind it.
    /// Nothing that is typed there may reach it.
    var flowing = false { didSet { if flowing, !oldValue { terminal.window?.makeFirstResponder(nil) } } }
    /// Text for the message field, such as the path of a file.
    var handed: String?
    /// Shows the readable console instead of the original terminal. Only for agents that report what they write.
    var friendly: Bool
    var talks: Bool { program.kind == .claude }
    /// The original terminal is only for one answer. Then the readable view comes back.
    @ObservationIgnored private var borrowed = false
    func lendTerminal() {
        guard friendly else { return }
        friendly = false
        borrowed = true
        focus()
    }
    func changeView() {
        friendly.toggle()
        borrowed = false
    }

    /// Nobody has written in this terminal yet.
    private(set) var written = false
    var untouched: Bool { program.executable == nil && started && !ended && !written }
    /// An agent opened by hand inside an ordinary terminal.
    private(set) var guest: ForegroundProgram?
    @ObservationIgnored private var dismissed = false
    @ObservationIgnored private var watch: Task<Void, Never>?
    func dismissGuest() { dismissed = true; guest = nil }

    /// Starts when a command is sent, and ends soon if it was not an agent.
    private func lookForGuest() {
        watch?.cancel()
        watch = Task { [weak self] in
            var misses = 0
            while misses < 3 {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled, let self, !self.ended else { return }
                let found = ForegroundProgram(terminal: self.terminal.process.childfd).flatMap { $0.kind == .claude ? $0 : nil }
                if found == nil { misses += 1; self.dismissed = false } else { misses = 0 }
                let shown = self.dismissed ? nil : found
                if self.guest != shown { self.guest = shown }
            }
        }
    }

    /// An agent that uses several tools at once can ask for several permissions. They are answered in order.
    private(set) var requests: [PermissionRequest] = []
    var request: PermissionRequest? { requests.first }
    /// Moves the keyboard to the message field.
    private(set) var focusRequests = 0
    /// The state, with the result of the checks once the agent has finished.
    var headline: String {
        guard activity == .finished else { return activity.title }
        let look = examiner.places > 0 ? " · " + L("To look at: {0}", String(examiner.places)) : ""
        guard !verification.agreement.isEmpty else { return activity.title + look }
        if verification.busy { return L("Checking…") }
        let score = verification.score
        return (score.failed > 0 ? L("Checks that fail: {0}", String(score.failed))
            : L("Finished · {0} of {1} checks", String(score.passed), String(score.total))) + look
    }
    var symbol: String { activity == .finished && verification.score.failed > 0 ? "xmark.circle.fill" : activity.symbol }

    /// Agent conversation that can be resumed after reopening the app.
    private(set) var conversation: String?
    private(set) var pendingPrompt: String?
    var comments: [ReviewComment] = []
    var active = false

    @ObservationIgnored let terminal = LiveTerminal(frame: NSRect(x: 0, y: 0, width: 820, height: 520))
    @ObservationIgnored var onEvent: ((Session, Bool) -> Void)?
    @ObservationIgnored var onFocus: ((Session) -> Void)?
    @ObservationIgnored private var prompt: String?
    @ObservationIgnored private let continues: Bool
    @ObservationIgnored private var currentConversation = UUID().uuidString.lowercased()
    @ObservationIgnored private var spool: EventSpool?
    /// Before its first event, an agent may be asking whether to trust the folder. Text sent then would answer that.
    private(set) var greeted = false
    static let patience = Duration.seconds(8)
    @ObservationIgnored private var lookout: Task<Void, Never>?

    private(set) var limits: UsageLimits?
    @ObservationIgnored var onLimits: ((UsageLimits) -> Void)?
    /// When a stopped agent will go on by itself, if the user asked for it.
    private(set) var resumes: Date?
    @ObservationIgnored private var alarm: Task<Void, Never>?

    var status: String {
        if let launchIssue { return launchIssue }
        if ended {
            if let exitCode, exitCode != 0 { return L("Process ended · Code {0}", String(exitCode)) }
            return L("Session ended")
        }
        if !started { return L("Paused. It starts when you open it.") }
        return program.executable == nil && activity == .idle ? L("Terminal") : headline
    }

    init(_ program: Program, folder: URL, name: String? = nil, prompt: String? = nil, worktree: Worktree? = nil,
         id: UUID = UUID(), conversation: String? = nil, verification: Verification? = nil, history: History? = nil, trail: [Visit] = []) {
        let history = history ?? History(folder: folder)
        self.history = history
        examiner = Examiner(history: history, base: worktree?.base)
        talk = Talk(folder: folder)
        crew = Crew(folder: folder)
        self.trail = Trail(folder: folder, visits: trail)
        flow = FlowReader(folder: folder)
        friendly = program.kind == .claude && UserDefaults.standard.object(forKey: "conversations") as? Bool ?? true
        self.verification = verification ?? Verification(folder: folder)
        self.id = id
        self.program = program
        self.folder = folder
        self.name = name ?? program.name
        self.prompt = prompt
        self.worktree = worktree
        self.conversation = conversation
        continues = conversation != nil
        if let conversation { currentConversation = conversation }
        terminal.configure()
        terminal.processDelegate = self
        terminal.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        terminal.typed = { [weak self] in self?.userTyped($0) }
        terminal.focused = { [weak self] in if let self { self.onFocus?(self) } }
    }

    private static var settingsFolder: URL {
        ShellEnvironment.shared.values?["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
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
            let spool = EventSpool(id: id) { [weak self] in self?.receive($0, ticket: $1) }
            if program.kind == .claude { try spool.start() }
            self.spool = spool
            let launch = AgentLaunch.make(kind: program.kind, options: program.options, prompt: prompt,
                                          conversation: currentConversation, resume: continues, events: spool.folder,
                                          statusLine: program.kind == .claude ? UsageLimits.statusLine(home: Self.settingsFolder) : nil)
            pendingPrompt = launch.pendingPrompt
            if let prompt, !prompt.isEmpty, launch.pendingPrompt == nil {
                // Claude Code tells it by itself, with the text.
                if program.kind != .claude { history.mark(prompt) }
                change(to: .working, reason: "")
            }
            prompt = nil
            if program.kind == .claude { Task { [weak self] in
                try? await Task.sleep(for: Self.patience)
                self?.suspectQuestion()
            } } else { greeted = true }
            terminal.run(target, arguments: launch.arguments,
                         environment: environment.forAgents(adding: launch.environment), in: folder)
        } catch { fail(error.localizedDescription) }
    }

    /// Agents only report once they have started, so silence means that something waits in the terminal.
    func suspectQuestion(watched: Bool? = nil) {
        guard started, !ended, !greeted, !activity.blocks else { return }
        change(to: .question, reason: L("It asks something before it starts. Open the session to answer."), watched: watched ?? isWatched)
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
        lookout?.cancel()
        watch?.cancel()
        guest = nil
        crew.settle()
        continueLater(false)
        verification.stop()
        spool?.stop()
    }

    func focus() {
        guard active, let window = terminal.window, window.attachedSheet == nil else { return }
        launch()
        if flowing { return }
        if friendly { focusRequests += 1; return }
        if window.firstResponder !== terminal { window.makeFirstResponder(terminal) }
    }

    /// Shows the search of the readable console.
    var searching = false

    func find() {
        if friendly { searching = true; return }
        let item = NSMenuItem()
        item.tag = NSTextFinder.Action.showFindInterface.rawValue
        terminal.performTextFinderAction(item)
    }

    // MARK: Activity

    private var isWatched: Bool { active && NSApp?.isActive == true && terminal.window?.isKeyWindow == true }

    func receive(_ data: Data, ticket: String?) {
        if ticket == nil, let limits = UsageLimits(data) {
            self.limits = limits
            onLimits?(limits)
            return
        }
        talk.receive(data)
        crew.receive(data)
        trail.receive(data, said: talk.turns.last?.parts.last { !$0.text.isEmpty }?.text)
        if ticket == nil, let place = requests.firstIndex(where: { $0.ended(with: data) }) {
            // It was answered in the terminal.
            let over = requests.remove(at: place)
            spool?.release(over.ticket)
        }
        // Another tool ended, but the agent still waits for this answer.
        if ticket == nil, !requests.isEmpty, PermissionRequest.isResult(data) { return }
        if let event = AgentEvent.claude(data) {
            // A helper can go on after the agent has ended its turn. It is not the agent who works then.
            if event.activity == .working, AgentEvent.fromHelper(data), !activity.blocks, activity != .working { return }
            receive(event)
        }
        guard let ticket else { return }
        if activity == .permission, let next = PermissionRequest(data, ticket: ticket) { requests.append(next) } else { spool?.release(ticket) }
    }

    func decide(allow: Bool) {
        guard let request, activity == .permission else { return }
        // The sender removes the ticket once it has read the answer.
        spool?.answer(request.ticket, with: PermissionRequest.answer(allow: allow))
        requests.removeFirst()
        next()
    }

    /// The first request is over. If there are more, the agent still waits.
    private func answered() {
        if let over = request {
            requests.removeFirst()
            spool?.release(over.ticket)
        }
        next()
    }

    private func next() {
        if let next = request { change(to: .permission, reason: next.summary) } else { change(to: .working, reason: "") }
    }

    /// The same as Esc in the terminal.
    func interrupt() {
        guard started, !ended, activity == .working else { return }
        terminal.send([27])
        change(to: .idle, reason: "")
        crew.settle()
    }

    func receive(_ event: AgentEvent, watched: Bool? = nil) {
        guard !ended else { return }
        greeted = true
        if borrowed, event.prompt != nil || event.activity == .working { changeView(); focus() }
        if let prompt = event.prompt { history.mark(prompt) }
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
        if next != .permission {
            requests.forEach { spool?.release($0.ticket) }
            requests = []
        }
        if next != .working, !next.blocks { talk.settle() }
        if next != .limited { continueLater(false) }
        if next != .working { lookout?.cancel(); lookout = nil } else if program.kind == .codex, lookout == nil { lookOut() }
        if !same { since = .now }
        let alert = next.urgency < Activity.working.urgency && !watched
        unread = alert
        onEvent?(self, alert)
    }

    /// Reads the screen while Codex works, because it does not tell when a turn breaks.
    private func lookOut() {
        lookout = Task { [weak self] in
            var signs = 0
            try? await Task.sleep(for: .seconds(2))
            while !Task.isCancelled {
                guard let session = self, !session.ended else { return }
                if let event = AgentEvent.codex(screen: session.terminal.screen) {
                    signs += 1
                    // Twice, in case it was still drawing.
                    if signs == 2 { session.receive(event); return }
                } else { signs = 0 }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // MARK: Limits

    /// When the agent can work again, if somebody has told.
    var renewal: Date? {
        guard activity == .limited, !ended else { return nil }
        return program.kind == .codex ? UsageLimits.renewal(in: reason, after: since) : limits?.renewal()
    }

    func continueLater(_ on: Bool, margin: TimeInterval = 60) {
        alarm?.cancel()
        alarm = nil
        guard on, let date = renewal else { resumes = nil; return }
        // A bit later, because clocks do not agree to the second.
        let goal = date.addingTimeInterval(margin)
        resumes = goal
        alarm = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, goal.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self, self.activity == .limited, !self.ended else { return }
            self.resumes = nil
            self.reply(L("Continue where you stopped."))
        }
    }

    /// An agent may be showing options after an error. A message with Return would choose one of them.
    nonisolated static func showsMenu(_ screen: [String]) -> Bool {
        screen.suffix(40).contains { $0.firstMatch(of: #/^\s*[│┃]?\s*[›❯>] \d+[.)] /#) != nil }
    }

    /// The turn ended before; the news is the result of its checks.
    func checksEnded(watched: Bool? = nil) -> Bool {
        guard activity == .finished, !ended else { return false }
        unread = !(watched ?? isWatched)
        since = .now
        return unread
    }

    func seen() {
        if unread { unread = false }
    }

    private func userTyped(_ bytes: ArraySlice<UInt8>) {
        if program.executable == nil {
            // The terminal answers some questions of the shell by itself; those begin with Esc.
            if bytes.first != 27 { written = true }
            if bytes.contains(13) { lookForGuest() }
        }
        guard program.executable != nil, bytes.count == 1, let key = bytes.first else { return }
        if key == 13 {
            greeted = true
            if program.kind != .claude, !activity.blocks, activity != .working { history.mark("") }
        }
        if key == 13, let pendingPrompt, !pendingPrompt.isEmpty, activity == .working { self.pendingPrompt = nil }
        if activity.blocks {
            // The answer went through. The next event from the agent will confirm the state.
            if key == 13 || (49...57).contains(key) || key == 121 { answered() }
            else if key == 27 || key == 3 { change(to: .idle, reason: "") }
        } else if program.kind == .codex, key == 13, activity != .working {
            change(to: .working, reason: "")
        } else if activity == .working, key == 27 || key == 3 {
            change(to: .idle, reason: "")
        }
    }

    /// A pasted reply could accept a permission dialog, so those are only answered in the terminal.
    var acceptsReply: Bool { started && !ended && program.executable != nil && !activity.blocks && greeted }

    /// Why a message cannot be sent now, if it cannot.
    var replyObstacle: String? {
        if acceptsReply { return nil }
        if program.executable == nil { return L("Open an agent to send comments.") }
        return ended ? L("Reopen the session first.") : started ? L("Answer the agent first.") : L("Open the session first.")
    }

    @discardableResult
    func reply(_ text: String) -> Bool {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard acceptsReply, !message.isEmpty else { return false }
        if activity.broken, Self.showsMenu(terminal.screen) {
            terminal.send([27])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self, self.acceptsReply else { return }
                if Self.showsMenu(self.terminal.screen) { self.receive(AgentEvent(activity: .question, reason: L("It shows some options. Open the original terminal to choose."))) }
                else { self.deliver(message) }
            }
        } else { deliver(message) }
        return true
    }

    private func deliver(_ message: String) {
        if program.kind != .claude { history.mark(message) }
        terminal.pasteText(message)
        // Agents treat a Return that arrives with the paste as part of the text.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.acceptsReply else { return }
            self.terminal.send([13])
            // The commands of the agent do not always start a turn. If they do, it tells.
            if self.program.kind == .codex || self.program.kind == .claude && !message.hasPrefix("/") { self.change(to: .working, reason: "") }
        }
    }

    /// As agents write files (`@path`), or as a shell needs them.
    func mentionText(_ url: URL) -> String? {
        let base = folder.standardizedFileURL.path + "/"
        let path = url.path.hasPrefix(base) ? String(url.path.dropFirst(base.count)) : url.path
        // A name can have a line break, and the terminal would run what follows.
        guard !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) else { return nil }
        if program.executable == nil { return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "' " }
        return (path.contains(" ") ? "@\"\(path)\"" : "@\(path)") + " "
    }

    func canMention(_ url: URL) -> Bool { started && !ended && !activity.blocks && mentionText(url) != nil }

    func mention(_ url: URL) {
        guard canMention(url), let text = mentionText(url) else { return }
        if friendly { handed = text } else { terminal.pasteText(text) }
        focus()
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
