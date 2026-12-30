import SwiftUI

struct WorkspaceCommands: Commands {
    let work: Workspace
    let updates: UpdateChecker
    /// Rebuilds the menu titles when the language changes.
    let language: String

    var body: some Commands {
        CommandGroup(after: .appInfo) { UpdateAction(updates: updates) }
        CommandGroup(replacing: .newItem) {
            Actions(work: work, commands: [.newTask, .newTerminal])
            Menu(L("New session")) { Programs(work: work) }
            Actions(work: work, commands: [.openFolder, .openFile])
            Divider()
            CloseAction(work: work)
        }
        CommandGroup(replacing: .saveItem) {}
        CommandGroup(before: .textEditing) { Actions(work: work, commands: [.find]) }
        CommandMenu(L("Agents")) { Actions(work: work, commands: [.answerNext, .inbox, .conversation, .flow, .review, .check, .report, .history]) }
        CommandMenu(L("Session")) {
            Actions(work: work, commands: [.palette, .rename, .previousSession, .nextSession])
            Numbers(work: work)
            Divider()
            Actions(work: work, commands: [.splitRight, .splitDown, .nextPane, .previousPane, .zoomPane, .hidePane])
        }
        CommandGroup(after: .toolbar) { DisplayActions(work: work) }
        CommandGroup(replacing: .help) {
            Actions(work: work, commands: [.shortcuts])
            Button(L("See the welcome again")) { work.touring = true }.disabled(work.hasSheet)
        }
    }
}

private struct Actions: View {
    let work: Workspace
    let commands: [Command]
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach(commands) { command in
            Button(command.title) {
                openWindow(id: "workspace")
                work.perform(command)
            }
            .shortcut(command).disabled(work.hasSheet || !work.available(command))
        }
    }
}

private struct Programs: View {
    let work: Workspace
    var body: some View {
        ForEach(work.agents.programs) { program in
            Button(program.name) { work.add(program) }
        }.disabled(work.hasSheet)
    }
}

/// ⌘W closes the session, or the window when it is Settings or there are none left.
private struct CloseAction: View {
    let work: Workspace
    var body: some View {
        Button(work.current == nil ? L("Close window") : Command.close.title) {
            if let session = work.current, session.terminal.window?.isKeyWindow == true { work.close(session) }
            else { NSApp.keyWindow?.performClose(nil) }
        }.shortcut(.close).disabled(work.hasSheet)
    }
}

private struct Numbers: View {
    let work: Workspace
    var body: some View {
        Menu(L("Go to session")) {
            ForEach(1...9, id: \.self) { number in
                Button(work.ordered.indices.contains(number - 1) ? work.ordered[number - 1].name : "\(L("Session")) \(number)") {
                    if work.ordered.indices.contains(number - 1) { work.select(work.ordered[number - 1]) }
                }
                .keyboardShortcut(KeyEquivalent(Character(String(number))))
                .disabled(work.hasSheet || !work.ordered.indices.contains(number - 1))
            }
        }
    }
}

private struct DisplayActions: View {
    let work: Workspace
    @AppStorage("typeSize") private var size = 14
    var body: some View {
        Group {
            Actions(work: work, commands: [.files, .sidebar, .concentrate])
            Divider()
            // The same keys, for what you are looking at.
            if let session = work.current, session.flowing {
                Button(L("Zoom in")) { session.flow.zoom(by: 1.2) }.keyboardShortcut("+")
                Button(L("Zoom out")) { session.flow.zoom(by: 1 / 1.2) }.keyboardShortcut("-")
                Button(L("See all of it")) { session.flow.zoomToFit() }.keyboardShortcut("0")
            } else {
                Button(L("Larger text")) { size = min(28, size + 1) }.keyboardShortcut("+").disabled(size >= 28)
                Button(L("Smaller text")) { size = max(10, size - 1) }.keyboardShortcut("-").disabled(size <= 10)
                Button(L("Original size")) { size = 14 }.keyboardShortcut("0")
            }
        }.disabled(work.hasSheet)
    }
}

private struct UpdateAction: View {
    let updates: UpdateChecker
    var body: some View {
        if let release = updates.available {
            Button(L("Download {0}", release.tag_name)) { NSWorkspace.shared.open(release.html_url) }
        } else {
            Button(L("Check for updates…")) {
                Task {
                    let outcome = await updates.check()
                    let alert = NSAlert()
                    alert.messageText = outcome == .current ? L("You are up to date")
                        : (outcome == .available ? L("There is a new version") : L("Could not check"))
                    alert.addButton(withTitle: outcome == .available ? L("Download") : L("OK"))
                    if outcome == .available { alert.addButton(withTitle: L("Later")) }
                    if alert.runModal() == .alertFirstButtonReturn, outcome == .available, let release = updates.available {
                        NSWorkspace.shared.open(release.html_url)
                    }
                }
            }
        }
    }
}
