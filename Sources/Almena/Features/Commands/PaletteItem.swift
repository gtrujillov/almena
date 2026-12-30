import Foundation

struct PaletteItem: Identifiable {
    enum Group: Hashable {
        case sessions, launch, actions, prompts, code
        func title(project: String) -> String {
            switch self {
            case .sessions: return L("Sessions")
            case .launch: return L("New session in {0}", project)
            case .actions: return L("Actions")
            case .prompts: return L("Prompts")
            case .code: return L("Code")
            }
        }
    }

    let id: String
    let group: Group
    let title: String
    let icon: String
    var program: Program?
    var detail = ""
    var shortcut = ""
    var current = false
    var attention = false
    var keywords = ""
    let perform: @MainActor () -> Void
    var searchText: String { [title, detail, keywords].filter { !$0.isEmpty }.joined(separator: " · ") }

    @MainActor static func items(for work: Workspace, settings: @escaping @MainActor () -> Void) -> [Self] {
        var items: [Self] = []
        let waiting = work.inbox
        let calm = work.sessions.filter { session in !waiting.contains { $0.id == session.id } }
        for session in waiting + calm.filter({ !$0.active }) + calm.filter(\.active) {
            let index = work.ordered.firstIndex { $0.id == session.id } ?? 9
            let project = work.projectName(work.project(session))
            let detail = [session.needsYou ? session.activity.title : (session.ended ? session.status : ""),
                          work.projects.count > 1 ? project : "", session.note].filter { !$0.isEmpty }.joined(separator: " · ")
            items.append(Self(id: session.id.uuidString, group: .sessions, title: session.name, icon: session.activity.symbol,
                              program: session.needsYou ? nil : session.program, detail: detail,
                              shortcut: index < 9 ? "⌘\(index + 1)" : "", current: session.active, attention: session.needsYou,
                              keywords: "\(project) \(session.program.name)") { work.select(session) })
        }
        for program in work.agents.programs {
            let duplicate = work.agents.programs.contains { $0.id != program.id && $0.name == program.name }
            items.append(Self(id: "program/\(program.id)", group: .launch, title: program.name, icon: program.symbol,
                              program: program, detail: duplicate ? program.id : "",
                              shortcut: program == .shell ? ShortcutStore.shared[.newTerminal].label : "",
                              keywords: L("New session")) { work.add(program) })
        }
        for command in Command.allCases where ![.palette, .newTerminal].contains(command) && work.available(command) {
            items.append(Self(id: "command/\(command.rawValue)", group: .actions, title: command.title, icon: command.symbol,
                              shortcut: ShortcutStore.shared[command].label, keywords: command.rawValue) { work.perform(command) })
        }
        if let current = work.current, current.ended {
            items.append(Self(id: "reopen", group: .actions, title: L("Reopen session"), icon: "arrow.clockwise") { work.reopen(current) })
        }
        if let current = work.current, let date = current.resumes ?? current.renewal {
            let on = current.resumes == nil
            items.append(Self(id: "continue", group: .actions, title: on ? L("Continue when it renews, at {0}", ContinueLater.text(date)) : L("Do not continue at {0}", ContinueLater.text(date)),
                              icon: "hourglass") { current.continueLater(on) })
        }
        if let current = work.current {
            let project = work.project(current), pinned = work.look(project).pinned
            items.append(Self(id: "project", group: .actions, title: L("Name, color and emoji of the project…"), icon: "paintpalette",
                              detail: work.projectName(project)) { work.sheet = .project(project) })
            items.append(Self(id: "pin", group: .actions, title: pinned ? L("Unpin project") : L("Pin project"), icon: pinned ? "pin.slash" : "pin",
                              detail: work.projectName(project)) { work.pin(project, !pinned) })
        }
        items.append(Self(id: "prompts", group: .actions, title: L("Choose prompts folder…"), icon: "folder.badge.gearshape") {
            work.library.chooseDirectory(for: work.current.map(work.project) ?? work.folder)
        })
        items.append(Self(id: "settings", group: .actions, title: L("Settings…"), icon: "gearshape", shortcut: "⌘,",
                          keywords: L("theme language agents shortcuts"), perform: settings))
        for prompt in work.library.prompts {
            items.append(Self(id: "prompt/\(prompt.id)", group: .prompts, title: prompt.name, icon: "doc.text",
                              detail: prompt.file.pathExtension, keywords: "prompt") { work.compose(prompt: prompt) })
        }
        return items
    }

    @MainActor static func code(_ matches: [CodeMatch], in work: Workspace) -> [Self] {
        matches.map { match in
            Self(id: "code/\(match.id)", group: .code, title: match.title, icon: match.symbol.kind == .type ? "cube" : "function",
                 detail: "\(match.file.lastPathComponent):\(match.symbol.line) · \(match.symbol.signature)", keywords: match.path) {
                work.open(match.file, line: match.symbol.line)
            }
        }
    }

    /// Without a query, recent actions go first in their group. With one, the best match wins.
    static func ranked(_ items: [Self], query: String, recent: [String]) -> [Self] {
        func recency(_ item: Self) -> Int { recent.firstIndex(of: item.id) ?? recent.count }
        let text = query.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            let actions = items.enumerated().filter { $0.element.group == .actions }
                .sorted { (recency($0.element), $0.offset) < (recency($1.element), $1.offset) }.map(\.element)
            return items.filter { $0.group == .sessions || $0.group == .launch } + actions + items.filter { $0.group == .prompts }
        }
        return items.enumerated().compactMap { offset, item -> (Self, Int, Int)? in
            let title = FuzzyMatch.score(text, in: item.title).map { $0 + 25 }
            guard let score = [title, FuzzyMatch.score(text, in: item.searchText)].compactMap({ $0 }).max() else { return nil }
            return (item, score + max(0, 8 - recency(item)), offset)
        }.sorted { ($0.1, -$0.2) > ($1.1, -$1.2) }.map(\.0)
    }
}
