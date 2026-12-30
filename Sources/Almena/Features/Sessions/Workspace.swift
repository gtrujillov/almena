import Foundation
import Observation

@MainActor @Observable
final class Workspace {
    enum Sheet: Identifiable {
        case palette, inbox, shortcuts
        case task(TaskDraft)
        case details(Session)
        case project(URL)
        case editor(Document)
        case report(Session)
        var id: String {
            switch self {
            case .palette: return "palette"
            case .inbox: return "inbox"
            case .shortcuts: return "shortcuts"
            case .task: return "task"
            case .details(let session): return "details/\(session.id)"
            case .project(let folder): return "project/\(folder.path)"
            case .editor(let document): return "editor/\(document.id)"
            case .report(let session): return "report/\(session.id)"
            }
        }
    }

    let interaction: any WorkspaceInteraction
    let agents: AgentCatalog
    let library: PromptLibrary
    let notifier: (any Notifying)?
    private let defaults: UserDefaults
    private let store: (any WorkspaceStoring)?
    private let git = Git()
    private var lastFolder: URL

    private(set) var sessions: [Session] = []
    private(set) var selected: UUID?
    private(set) var layout: PaneLayout?
    var zoomed = false
    var concentrating = false
    var reviewing = false
    var sidebarFits = true
    /// The panel of files, which stays as you left it.
    var filesWanted: Bool { didSet { defaults.set(filesWanted, forKey: "files") } }
    /// There is room for the files next to the terminal, and also for the sidebar.
    var filesFit = true
    var filesLeaveRoom = true
    var showsFiles: Bool { filesWanted && filesFit && !concentrating && current != nil }
    /// Changes with the files of the visible session.
    private(set) var disk = 0
    @ObservationIgnored private var listings: [URL: ProjectFiles] = [:]
    /// Each folder remembers what you had open.
    func files(of session: Session) -> ProjectFiles {
        if let known = listings[session.folder] { return known }
        let fresh = ProjectFiles(root: session.folder)
        listings[session.folder] = fresh
        return fresh
    }
    @ObservationIgnored private var known: [URL: Knowledge] = [:]
    /// What you have reviewed and explained in the project of a session.
    func knowledge(of session: Session) -> Knowledge {
        if let known = known[session.folder] { return known }
        let fresh = Knowledge(folder: session.folder)
        known[session.folder] = fresh
        return fresh
    }
    func explanations(of file: URL) -> [Explanation] {
        guard let session = current else { return [] }
        let knowledge = knowledge(of: session)
        return knowledge.place(file.standardizedFileURL.path).map(knowledge.explanations) ?? []
    }
    var sheet: Sheet?
    var error: String?
    /// Changes whenever an agent finishes something, so the review can refresh.
    private(set) var pulse = 0
    var remembering = false
    /// The plan is the same for all the sessions, so the last report is enough.
    private(set) var limits: UsageLimits?
    /// Shows the editor of the agreement in the review.
    var agreeing = false
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var watched: URL?
    @ObservationIgnored var pendingAction: (() -> Void)?

    var folder: URL { current?.folder ?? lastFolder }
    /// The welcome covers the window.
    var touring = false
    var hasSheet: Bool { sheet != nil || touring }
    var current: Session? { sessions.first { $0.id == selected } }
    var editing: Document? { if case .editor(let document) = sheet { return document } else { return nil } }

    /// Who needs an answer, most urgent first and then who has waited longest.
    var inbox: [Session] {
        sessions.filter(\.needsYou).sorted {
            ($0.activity.urgency, $0.since) < ($1.activity.urgency, $1.since)
        }
    }

    /// Pinned ones first, in the order in which they were pinned.
    var projects: [URL] {
        var seen = Set<URL>()
        return (looks.filter(\.pinned).map(\.folder) + sessions.map(project)).filter { seen.insert($0).inserted }
    }

    /// The order of the sidebar, which is also the one of ⌘1–9.
    var ordered: [Session] { projects.flatMap(sessions(in:)) }
    func sessions(in folder: URL) -> [Session] { sessions.filter { project($0) == folder } }

    private(set) var looks: [ProjectLook] = []
    func look(_ folder: URL) -> ProjectLook { looks.first { $0.folder == folder } ?? ProjectLook(folder: folder) }

    func set(_ look: ProjectLook) {
        var look = look
        look.name = look.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = looks.firstIndex { $0.folder == look.folder }
        if let place, looks[place].pinned == look.pinned, !look.isPlain { looks[place] = look } else {
            if let place { looks.remove(at: place) }
            if !look.isPlain { looks.append(look) }
        }
        save()
    }

    func pin(_ folder: URL, _ pinned: Bool) {
        var look = look(folder)
        look.pinned = pinned
        set(look)
    }

    /// Worktrees stay under the project they came from.
    func project(_ session: Session) -> URL { session.worktree?.repository ?? session.folder }

    func projectName(_ url: URL) -> String {
        let chosen = look(url).name
        if !chosen.isEmpty { return chosen }
        let name = url.lastPathComponent
        let duplicate = projects.contains { $0 != url && $0.lastPathComponent == name }
        return duplicate ? (url.path as NSString).abbreviatingWithTildeInPath : name
    }

    init(agents: AgentCatalog, library: PromptLibrary, interaction: any WorkspaceInteraction,
         defaults: UserDefaults = .standard, store: (any WorkspaceStoring)? = nil, notifier: (any Notifying)? = nil) {
        self.interaction = interaction
        self.defaults = defaults
        filesWanted = defaults.object(forKey: "files") as? Bool ?? true
        self.agents = agents
        self.library = library
        self.store = store
        self.notifier = notifier
        let home = FileManager.default.homeDirectoryForCurrentUser
        let proposed = defaults.url(forKey: "workspace") ?? home
        var directory: ObjCBool = false
        lastFolder = FileManager.default.fileExists(atPath: proposed.path, isDirectory: &directory)
            && directory.boolValue ? proposed : home
        notifier?.open = { [weak self] id in
            guard let self, let session = self.sessions.first(where: { $0.id == id }) else { return }
            self.sheet = nil
            self.select(session)
        }
        restore()
    }

    // MARK: Saving

    private func restore() {
        guard let saved = store?.load() else { return }
        looks = saved.looks ?? []
        for item in saved.sessions {
            let program = item.executable.map { url in
                agents.agents.first { $0.executable == url } ?? Program(name: item.programName, executable: url)
            } ?? .shell
            let session = Session(program, folder: item.folder, name: item.name, worktree: item.worktree,
                                  id: item.id, conversation: item.conversation,
                                  verification: Verification(folder: item.folder, agreement: item.agreement ?? Agreement()),
                                  history: History(folder: item.folder, saved: item.history), trail: item.trail ?? [])
            session.note = item.note
            adopt(session)
            Task {
                await session.verification.refresh()
                if session.history.start != nil || session.worktree != nil { await session.examine() }
            }
        }
        let known = Set(sessions.map(\.id))
        layout = (saved.layout?.sessions ?? []).filter { !known.contains($0) }
            .reduce(saved.layout) { $0?.removing($1) }
        if let session = sessions.first(where: { $0.id == saved.selected }) ?? sessions.first { select(session) }
    }

    func save() {
        store?.save(SavedWorkspace(sessions: sessions.map {
            SavedSession(id: $0.id, name: $0.name, note: $0.note, folder: $0.folder, executable: $0.program.executable,
                         programName: $0.program.name, conversation: $0.conversation, worktree: $0.worktree,
                         agreement: $0.verification.agreement.isEmpty ? nil : $0.verification.agreement,
                         history: $0.history.saved, trail: $0.trail.visits.isEmpty ? nil : $0.trail.visits)
        }, selected: selected, layout: layout, looks: looks.isEmpty ? nil : looks))
    }

    private func adopt(_ session: Session) {
        session.onFocus = { [weak self] in
            guard let self, self.selected != $0.id else { return }
            self.select($0)
        }
        session.onEvent = { [weak self] session, alert in self?.handle(session, alert: alert) }
        session.onLimits = { [weak self] in if $0.short != nil || $0.week != nil { self?.limits = $0 } }
        session.verification.changed = { [weak self] in self?.save() }
        session.history.changed = { [weak self] in self?.save() }
        sessions.append(session)
    }

    private func announce(_ session: Session) {
        notifier?.post(session: session.id, title: "\(session.name) · \(session.headline)", body: session.reason)
    }

    private func handle(_ session: Session, alert: Bool) {
        let proof = session.verification
        if session.activity != .working, session.program.executable != nil { Task { await session.examine(); await brief(session) } }
        if session.activity == .working { proof.workStarted() }
        else if session.activity == .finished, !session.ended, !proof.agreement.commands.isEmpty, checksByThemselves {
            check(session, onlyPending: true)
            notifier?.badge(inbox.count)
            pulse += 1
            save()
            return
        } else { Task { await proof.refresh() } }
        if alert { announce(session) } else if !session.needsYou { notifier?.clear(session: session.id) }
        notifier?.badge(inbox.count)
        if session.activity != .working { pulse += 1 }
        save()
    }

    /// When a task ends, what it changed is already drawn: nobody has to ask for it. It is read on this Mac.
    func brief(_ session: Session) async {
        guard session.activity == .finished, !session.examiner.changes.isEmpty else { return }
        await session.flow.refresh(session.examiner, session.history.snapshots)
        let knowledge = knowledge(of: session)
        await knowledge.refresh()
        knowledge.meet(session.flow.chart.changes)
    }

    // MARK: Checks

    private var checksByThemselves: Bool { defaults.object(forKey: "autoChecks") as? Bool ?? true }

    func check(_ session: Session, onlyPending: Bool = false) {
        let checks = session.verification.check(onlyPending: onlyPending)
        Task {
            // One notice, with the result, instead of one when it ends and another when it is checked.
            let ended = await checks.value
            await session.examine()
            await brief(session)
            if ended, session.checksEnded() { announce(session) }
            notifier?.badge(inbox.count)
            pulse += 1
        }
    }

    func checkCurrent() {
        guard let current else { return }
        reviewing = true
        if current.verification.agreement.commands.isEmpty { agreeing = true } else { check(current) }
    }

    func sendFailures(_ session: Session) {
        guard let text = session.verification.failures, session.reply(text) else { return }
        session.seen()
        notifier?.badge(inbox.count)
    }

    // MARK: Going back

    func goBack(_ session: Session, to moment: Moment) {
        // Two hands on the same files would mix the present with the past.
        if let busy = sessions.first(where: { $0.folder == session.folder && $0.activity == .working && !$0.ended }) {
            error = L("{0} is working on these files. Wait for it to finish, or stop it.", busy.name)
            return
        }
        guard interaction.confirm(L("Go back to before “{0}”?", moment.label),
                                  L("The files return to how they were, also those you edited yourself. Commits and ignored files do not change. You can undo it from the same list. The agent will not know, so tell it in your next message."),
                                  action: L("Go back")) else { return }
        Task {
            do { try await session.history.goBack(to: moment) } catch { self.error = error.localizedDescription }
            pulse += 1
            await session.verification.refresh()
        }
    }

    @ObservationIgnored private var asked = Set<URL>()

    /// Nothing may hide after a line break or a long line: what is left out is told.
    static func describe(_ found: [Git.RepositoryProgram]) -> String {
        let lines = found.prefix(6).map { program in
            let text = "\(program.name): \(program.command)".unicodeScalars.map { $0.value < 32 || $0.properties.isBidiControl ? "␤" : String($0) }.joined()
            return text.count > 240 ? "\(text.prefix(240))… (+\(text.count - 240))" : text
        }
        return (lines + (found.count > 6 ? ["… (+\(found.count - 6))"] : [])).joined(separator: "\n")
    }

    /// A repository can bring settings that make Git run programs. It asks once each time the app opens.
    private func askAboutPrograms(in folder: URL) {
        guard asked.insert(folder).inserted else { return }
        Task {
            guard let found = try? await git.programs(in: folder), !found.isEmpty else { return }
            let all = await git.identify(found, in: folder)
            guard !git.allows(all) else { return }
            let list = Self.describe(found)
            guard interaction.warn(L("Allow the programs of “{0}”?", folder.lastPathComponent),
                                   L("This repository tells Git to run these programs when somebody looks at its changes. Allow them only if you trust who made it.") + "\n\n" + list,
                                   action: L("Allow")) else { return }
            GitTrust().allow(all)
            pulse += 1
            await current?.verification.refresh()
        }
    }

    /// Follows the files of the visible session, whoever edits them.
    private func watch(_ session: Session) {
        guard watched != session.folder else { return }
        watched = session.folder
        watcher = FolderWatcher(session.folder) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let current = self.current else { return }
                if self.reviewing { self.pulse += 1 }
                self.disk += 1
                if !current.verification.busy { Task { await current.verification.refresh() } }
            }
        }
    }

    func seeCurrent() {
        guard let current, current.unread else { return }
        current.seen()
        notifier?.clear(session: current.id)
        notifier?.badge(inbox.count)
    }

    // MARK: Moving around

    func select(_ session: Session) {
        if let current, current.id != session.id { current.active = false }
        session.active = true
        if let layout {
            if !layout.sessions.contains(session.id) {
                self.layout = selected.map { layout.replacing($0, with: session.id) } ?? .leaf(session.id)
            }
        } else { layout = .leaf(session.id) }
        selected = session.id
        seeCurrent()
        if lastFolder != session.folder { library.load(for: project(session)) }
        lastFolder = session.folder
        watch(session)
        askAboutPrograms(in: session.folder)
        save()
        focusCurrent()
    }

    func cycle(_ offset: Int) {
        let all = ordered
        guard let index = all.firstIndex(where: { $0.id == selected }) else { return }
        select(all[(index + offset + all.count) % all.count])
    }

    func cyclePane(_ offset: Int) {
        guard let panes = layout?.sessions, let index = panes.firstIndex(where: { $0 == selected }),
              let next = sessions.first(where: { $0.id == panes[(index + offset + panes.count) % panes.count] }) else { return }
        select(next)
    }

    /// Goes to the most urgent one. Pressing again moves on to the next.
    func answerNext() {
        let waiting = inbox
        guard !waiting.isEmpty else { return }
        let index = waiting.firstIndex { $0.id == selected }
        select(waiting[index.map { ($0 + 1) % waiting.count } ?? 0])
    }

    func focusCurrent() {
        DispatchQueue.main.async { [weak self] in self?.current?.focus() }
    }

    func finishSheet() {
        let action = pendingAction
        pendingAction = nil
        if let action { action() } else { seeCurrent(); focusCurrent() }
    }

    /// Closes the open sheet first: macOS shows one at a time.
    func afterSheet(_ action: @escaping () -> Void) {
        if sheet == nil { action() } else { pendingAction = action; sheet = nil }
    }

    func showsSidebar(_ mode: SidebarMode) -> Bool {
        !concentrating && (filesLeaveRoom || !showsFiles) && (mode == .visible || (mode == .automatic && sidebarFits && (sessions.count > 1 || projects.count > 1)))
    }

    // MARK: Panes

    var visiblePanes: PaneLayout? {
        if zoomed || concentrating, let selected { return .leaf(selected) }
        return layout
    }

    func split(_ axis: PaneLayout.Axis, with program: Program = .shell) {
        guard let selected, let layout else { add(program); return }
        let session = make(program, in: folder)
        if program.executable != nil { notifier?.requestAccess() }
        adopt(session)
        zoomed = false
        concentrating = false
        self.layout = layout.splitting(selected, axis: axis, adding: session.id)
        select(session)
    }

    /// Hides the pane. Its session keeps running.
    func hidePane() {
        guard let selected, let layout, layout.sessions.count > 1, let rest = layout.removing(selected),
              let next = sessions.first(where: { $0.id == rest.sessions.last }) else { return }
        self.layout = rest
        select(next)
    }

    func resize(_ divider: UUID, to ratio: Double) { layout = layout?.resizing(divider, to: ratio) }

    // MARK: Sessions

    private func make(_ program: Program, in directory: URL, name: String? = nil, prompt: String? = nil,
                      worktree: Worktree? = nil, criteria: [Criterion] = []) -> Session {
        let base = name ?? program.name
        let names = Set(sessions.map(\.name))
        var title = base
        var index = 2
        while names.contains(title) {
            title = "\(base) \(index)"
            index += 1
        }
        return Session(program, folder: directory, name: title, prompt: prompt, worktree: worktree,
                       verification: Verification(folder: directory, agreement: Agreement(criteria)))
    }

    func add(_ program: Program, in directory: URL? = nil, name: String? = nil, prompt: String? = nil,
             worktree: Worktree? = nil, criteria: [Criterion] = []) {
        let session = make(program, in: directory ?? folder, name: name, prompt: prompt, worktree: worktree, criteria: criteria)
        adopt(session)
        if program.executable != nil { notifier?.requestAccess() }
        select(session)
    }

    func start(_ draft: TaskDraft) async throws {
        let text = draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = draft.title
        let worktree = draft.separate ? try await prepare(draft) : nil
        let criteria = draft.agreed
        remember(criteria, for: draft.folder)
        add(draft.program, in: worktree?.folder ?? draft.folder, name: title,
            prompt: Agreement.request(text, criteria: criteria), worktree: worktree, criteria: criteria)
    }

    /// A new copy only has what Git keeps. This adds the files the project asks for and runs its command.
    private func prepare(_ draft: TaskDraft) async throws -> Worktree {
        let command = draft.setup.trimmingCharacters(in: .whitespacesAndNewlines)
        var all = rememberedSetups
        all[draft.folder.path] = command.isEmpty ? nil : command
        defaults.set(all, forKey: "setups")
        let worktree = try await git.addWorktree(for: draft.folder, name: draft.title)
        do {
            try await git.copy(await git.included(in: worktree.repository), from: worktree.repository, to: worktree.folder)
            if !command.isEmpty {
                let result = await CheckRunner().run(command, in: worktree.folder, environment: await ShellEnvironment.shared.forChecks())
                try Task.checkCancellation()
                if !result.passed { throw Git.Failure(message: L("“{0}” failed, so the task has not started.", command) + "\n" + String(result.output.suffix(400))) }
            }
            try Task.checkCancellation()
            return worktree
        } catch {
            await git.discard(worktree)
            throw error
        }
    }

    private var rememberedSetups: [String: String] { defaults.dictionary(forKey: "setups") as? [String: String] ?? [:] }

    func compose(prompt: Prompt? = nil, in directory: URL? = nil) {
        guard let program = agents.agents.first(where: { $0.id == defaults.string(forKey: "lastAgent") }) ?? agents.agents.first else {
            error = L("Install an agent, or add one in Settings → Agents.")
            return
        }
        let base = directory ?? current.map(project) ?? lastFolder
        var draft = TaskDraft(program: program, folder: base)
        if let prompt {
            do { draft.prompt = try library.text(for: prompt) }
            catch { self.error = error.localizedDescription; return }
        }
        library.load(for: base)
        draft.setup = rememberedSetups[base.path] ?? ""
        draft.criteria = (rememberedChecks[base.path] ?? []).map { Criterion($0, runs: true) }
        sheet = .task(draft)
    }

    private var rememberedChecks: [String: [String]] { defaults.dictionary(forKey: "checks") as? [String: [String]] ?? [:] }

    /// The commands of a project are usually the same. Sentences belong to one task.
    private func remember(_ criteria: [Criterion], for project: URL) {
        var all = rememberedChecks
        let commands = criteria.filter(\.runs).map(\.text)
        all[project.path] = commands.isEmpty ? nil : commands
        defaults.set(all, forKey: "checks")
    }

    func remember(agent: Program) { defaults.set(agent.id, forKey: "lastAgent") }

    func reopen(_ session: Session) {
        guard session.ended, let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        let fresh = Session(session.program, folder: session.folder, name: session.name, worktree: session.worktree,
                            conversation: session.conversation, verification: session.verification, history: session.history)
        fresh.note = session.note
        fresh.comments = session.comments
        adopt(fresh)
        sessions.removeLast()
        sessions[index] = fresh
        layout = layout?.replacing(session.id, with: fresh.id)
        if selected == session.id { selected = fresh.id }
        select(fresh)
    }

    /// A terminal where nothing was written becomes the agent, in the same place.
    func swap(_ session: Session, for program: Program) {
        guard session.untouched, let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        let fresh = make(program, in: session.folder, worktree: session.worktree)
        session.stop()
        session.history.forget()
        adopt(fresh)
        sessions.removeLast()
        sessions[index] = fresh
        layout = layout?.replacing(session.id, with: fresh.id)
        if selected == session.id { selected = nil }
        notifier?.requestAccess()
        select(fresh)
    }

    func openGuest(of session: Session, with program: Program) {
        guard let guest = session.guest else { return }
        session.dismissGuest()
        if selected != session.id { select(session) }
        add(program, in: guest.folder)
    }

    func close(_ session: Session) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        guard session.ended || !session.started
            || interaction.confirm(L("Close {0}?", session.name), L("Its process will stop."), action: L("Close"))
        else { return }
        session.stop()
        session.history.forget()
        sessions.remove(at: index)
        let rest = layout?.removing(session.id)
        layout = rest
        notifier?.clear(session: session.id)
        notifier?.badge(inbox.count)
        if selected == session.id {
            selected = nil
            let sibling = rest.flatMap { rest in sessions.first { $0.id == rest.sessions.last } }
            if let next = sibling ?? (sessions.isEmpty ? nil : sessions[min(index, sessions.count - 1)]) { select(next) }
        }
        save()
        if let worktree = session.worktree, !sessions.contains(where: { $0.folder == session.folder }) {
            Task { await offerRemoval(of: worktree) }
        }
    }

    private func offerRemoval(of worktree: Worktree) async {
        guard await git.isClean(worktree.folder),
              interaction.confirm(L("Remove the worktree too?"),
                                  L("Everything is committed. The branch {0} stays in the repository, but files ignored by Git in {1} will be deleted.",
                                    worktree.branch, (worktree.folder.path as NSString).abbreviatingWithTildeInPath),
                                  action: L("Remove worktree")) else { return }
        do { try await git.remove(worktree) } catch { self.error = error.localizedDescription }
    }

    func chooseFolder() {
        guard let url = interaction.selectFolder(startingAt: folder) else { return }
        defaults.set(url, forKey: "workspace")
        add(.shell, in: url)
    }

    func chooseFile() {
        guard sheet == nil, let url = interaction.selectDocument(startingAt: folder) else { return }
        open(url)
    }

    func open(_ url: URL) {
        if let current { Task { await knowledge(of: current).load() } }
        do { sheet = .editor(try Document(url: url)) }
        catch { self.error = error.localizedDescription }
    }
}
