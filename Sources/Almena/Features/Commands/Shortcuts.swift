import SwiftUI
import Observation

enum Command: String, CaseIterable, Identifiable {
    case newTask, newTerminal, openFolder, openFile, close
    case palette, inbox, answerNext, review, flow, check, history, conversation, report
    case previousSession, nextSession, rename, find
    case splitRight, splitDown, nextPane, previousPane, zoomPane, hidePane
    case files, sidebar, concentrate, shortcuts

    enum Group: CaseIterable {
        case agents, sessions, panes, view
        var title: String {
            switch self {
            case .agents: return L("Agents")
            case .sessions: return L("Sessions")
            case .panes: return L("Panes")
            case .view: return L("View")
            }
        }
    }

    var id: String { rawValue }
    var group: Group {
        switch self {
        case .newTask, .inbox, .answerNext, .review, .flow, .check, .history, .conversation, .report: return .agents
        case .newTerminal, .openFolder, .openFile, .close, .previousSession, .nextSession, .rename, .find: return .sessions
        case .splitRight, .splitDown, .nextPane, .previousPane, .zoomPane, .hidePane: return .panes
        case .palette, .files, .sidebar, .concentrate, .shortcuts: return .view
        }
    }

    var title: String {
        switch self {
        case .newTask: return L("New task…")
        case .newTerminal: return L("New terminal")
        case .openFolder: return L("Open folder…")
        case .openFile: return L("Edit file…")
        case .close: return L("Close session")
        case .palette: return L("Search or run…")
        case .inbox: return L("Inbox")
        case .answerNext: return L("Go to who needs you")
        case .review: return L("Review changes")
        case .flow: return L("Flow of the change")
        case .check: return L("Check the work")
        case .report: return L("Proof report…")
        case .history: return L("Go back in time…")
        case .conversation: return L("Change the terminal view")
        case .previousSession: return L("Previous session")
        case .nextSession: return L("Next session")
        case .rename: return L("Name and note…")
        case .find: return L("Find in terminal…")
        case .splitRight: return L("Split right")
        case .splitDown: return L("Split down")
        case .nextPane: return L("Next pane")
        case .previousPane: return L("Previous pane")
        case .zoomPane: return L("Enlarge pane")
        case .hidePane: return L("Hide pane")
        case .files: return L("Show or hide the files")
        case .sidebar: return L("Show or hide sidebar")
        case .concentrate: return L("Concentration")
        case .shortcuts: return L("Keyboard shortcuts")
        }
    }

    var symbol: String {
        switch self {
        case .newTask: return "sparkles.rectangle.stack"
        case .newTerminal: return "terminal"
        case .openFolder: return "folder"
        case .openFile: return "square.and.pencil"
        case .close: return "xmark"
        case .palette: return "magnifyingglass"
        case .inbox: return "tray"
        case .answerNext: return "arrow.turn.down.right"
        case .review: return "plus.forwardslash.minus"
        case .flow: return "point.topleft.down.to.point.bottomright.curvepath"
        case .check: return "checklist"
        case .report: return "doc.text"
        case .history: return "clock.arrow.circlepath"
        case .conversation: return "text.alignleft"
        case .previousSession: return "arrow.left"
        case .nextSession: return "arrow.right"
        case .rename: return "note.text"
        case .find: return "text.magnifyingglass"
        case .splitRight: return "rectangle.split.2x1"
        case .splitDown: return "rectangle.split.1x2"
        case .nextPane, .previousPane: return "rectangle.on.rectangle"
        case .zoomPane: return "arrow.up.left.and.arrow.down.right"
        case .hidePane: return "eye.slash"
        case .files: return "folder"
        case .sidebar: return "sidebar.left"
        case .concentrate: return "viewfinder"
        case .shortcuts: return "keyboard"
        }
    }

    var standard: Shortcut {
        switch self {
        case .newTask: return Shortcut("n")
        case .newTerminal: return Shortcut("t")
        case .openFolder: return Shortcut("o", [.command, .shift])
        case .openFile: return Shortcut("o")
        case .close: return Shortcut("w")
        case .palette: return Shortcut("k")
        case .inbox: return Shortcut("i")
        case .answerNext: return Shortcut("j")
        case .review: return Shortcut("r")
        case .flow: return Shortcut("e", [.command, .shift])
        case .check: return Shortcut("u")
        case .report: return Shortcut("c", [.command, .shift])
        case .history: return Shortcut("y")
        case .conversation: return Shortcut("e")
        case .previousSession: return Shortcut("left", [.command, .option])
        case .nextSession: return Shortcut("right", [.command, .option])
        case .rename: return Shortcut("r", [.command, .shift])
        case .find: return Shortcut("f")
        case .splitRight: return Shortcut("d")
        case .splitDown: return Shortcut("d", [.command, .shift])
        case .nextPane: return Shortcut("]")
        case .previousPane: return Shortcut("[")
        case .zoomPane: return Shortcut("return", [.command, .shift])
        case .hidePane: return Shortcut("w", [.command, .option])
        case .files: return Shortcut("b")
        case .sidebar: return Shortcut("s", [.command, .control])
        case .concentrate: return Shortcut("f", [.command, .shift])
        case .shortcuts: return Shortcut("/")
        }
    }
}

struct Shortcut: Codable, Hashable {
    let key: String
    let modifiers: Int

    init(_ key: String, _ modifiers: EventModifiers = .command) {
        self.key = key
        self.modifiers = modifiers.rawValue
    }

    private static let special: [String: (KeyEquivalent, String, UInt16)] = [
        "left": (.leftArrow, "←", 123), "right": (.rightArrow, "→", 124), "down": (.downArrow, "↓", 125),
        "up": (.upArrow, "↑", 126), "return": (.return, "↩", 36), "space": (.space, "␣", 49), "tab": (.tab, "⇥", 48)
    ]

    /// Needs ⌘ or ⌃⌥ so that a shortcut never takes a key away from the terminal.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        var modifiers: EventModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        guard modifiers.contains(.command) || modifiers.isSuperset(of: [.control, .option]) else { return nil }
        if let name = Self.special.first(where: { $0.value.2 == event.keyCode })?.key { self.init(name, modifiers); return }
        guard let text = event.characters(byApplyingModifiers: [])?.lowercased(), text.count == 1,
              let scalar = text.unicodeScalars.first, scalar.value > 32, scalar.value != 127, scalar.value < 0xF700 else { return nil }
        self.init(text, modifiers)
    }

    var eventModifiers: EventModifiers { EventModifiers(rawValue: modifiers) }
    var equivalent: KeyEquivalent { Self.special[key]?.0 ?? KeyEquivalent(key.first ?? " ") }
    var label: String {
        let set = eventModifiers
        return (set.contains(.control) ? "⌃" : "") + (set.contains(.option) ? "⌥" : "") + (set.contains(.shift) ? "⇧" : "")
            + (set.contains(.command) ? "⌘" : "") + (Self.special[key]?.1 ?? key.uppercased())
    }

    /// Used by macOS or by fixed commands of the app.
    var reserved: Bool {
        let plain = eventModifiers == .command
        return plain && (["q", "h", "m", ",", "c", "v", "x", "a", "z", "0", "+", "-", "s", "tab", "space"].contains(key)
                         || Int(key).map { (1...9).contains($0) } == true)
    }
}

@MainActor @Observable
final class ShortcutStore {
    enum Issue: Equatable { case reserved, used(Command) }
    static let shared = ShortcutStore()
    private let defaults: UserDefaults
    private(set) var custom: [String: Shortcut]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        custom = defaults.data(forKey: "shortcuts").flatMap { try? JSONDecoder().decode([String: Shortcut].self, from: $0) } ?? [:]
    }

    subscript(_ command: Command) -> Shortcut { custom[command.rawValue] ?? command.standard }

    func set(_ shortcut: Shortcut, for command: Command) -> Issue? {
        if shortcut.reserved { return .reserved }
        if let other = Command.allCases.first(where: { $0 != command && self[$0] == shortcut }) { return .used(other) }
        custom[command.rawValue] = shortcut == command.standard ? nil : shortcut
        persist()
        return nil
    }

    func reset() { custom = [:]; persist() }

    private func persist() { defaults.set(try? JSONEncoder().encode(custom), forKey: "shortcuts") }
}

extension View {
    @MainActor func shortcut(_ command: Command) -> some View {
        let value = ShortcutStore.shared[command]
        return keyboardShortcut(value.equivalent, modifiers: value.eventModifiers)
    }
}

extension Workspace {
    func perform(_ command: Command) {
        switch command {
        case .newTask: compose()
        case .newTerminal: add(.shell)
        case .openFolder: chooseFolder()
        case .openFile: chooseFile()
        case .close: if let current { close(current) }
        case .palette: sheet = .palette
        case .inbox: sheet = .inbox
        case .answerNext: answerNext()
        case .review: reviewing.toggle(); if !reviewing { focusCurrent() }
        case .check: checkCurrent()
        case .report: if let current { sheet = .report(current) }
        case .history: reviewing = true; remembering = true
        case .conversation: if current?.flowing == true { current?.flowing = false } else { current?.changeView() }; focusCurrent()
        case .flow: current?.flowing.toggle(); focusCurrent()
        case .previousSession: cycle(-1)
        case .nextSession: cycle(1)
        case .rename: if let current { sheet = .details(current) }
        case .find: current?.find()
        case .splitRight: split(.horizontal)
        case .splitDown: split(.vertical)
        case .nextPane: cyclePane(1)
        case .previousPane: cyclePane(-1)
        case .zoomPane: zoomed.toggle(); focusCurrent()
        case .hidePane: hidePane()
        case .files: toggleFiles()
        case .sidebar: toggleSidebar()
        case .concentrate: concentrating.toggle(); focusCurrent()
        case .shortcuts: sheet = .shortcuts
        }
    }

    func available(_ command: Command) -> Bool {
        switch command {
        case .close, .rename, .find, .review, .check, .files, .concentrate: return current != nil
        case .previousSession, .nextSession: return sessions.count > 1
        case .nextPane, .previousPane, .zoomPane, .hidePane: return (layout?.sessions.count ?? 0) > 1
        case .answerNext: return !inbox.isEmpty
        case .conversation: return current?.talks == true
        case .report: return current.map { !$0.verification.agreement.isEmpty && !$0.verification.busy } == true
        case .history: return current?.history.moments.isEmpty == false
        default: return true
        }
    }

    func toggleFiles() {
        let shown = showsFiles
        concentrating = false
        filesWanted = !shown
        if !shown, !filesFit { reviewing = false }
        focusCurrent()
    }

    func toggleSidebar() {
        let defaults = UserDefaults.standard
        let mode = SidebarMode(rawValue: defaults.string(forKey: "sidebarMode") ?? "") ?? .automatic
        let shown = showsSidebar(mode)
        defaults.set((shown ? SidebarMode.hidden : .visible).rawValue, forKey: "sidebarMode")
        // Without room for both, the last one you ask for wins.
        if !shown, !filesLeaveRoom { filesWanted = false }
        concentrating = false
        focusCurrent()
    }
}
