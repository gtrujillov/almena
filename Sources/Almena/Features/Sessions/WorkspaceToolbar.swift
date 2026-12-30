import SwiftUI

struct WorkspaceToolbar: ToolbarContent {
    let work: Workspace
    let palette: Palette
    let narrow: Bool

    private func tip(_ command: Command) -> String { "\(command.title) · \(ShortcutStore.shared[command].label)" }

    private enum Face { case almena, flow, terminal }

    private func show(_ face: Face, _ session: Session) {
        if face != .flow, session.friendly != (face == .almena) { session.changeView() }
        session.flowing = face == .flow
        work.focusCurrent()
    }

    private func programs(_ action: @escaping (Program) -> Void) -> some View {
        // Agents first: a terminal is what you already had.
        ForEach(work.agents.agents + [.shell]) { program in
            Button(program.name, systemImage: program.symbol) { action(program) }
        }
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { if work.concentrating { work.perform(.concentrate) } else { work.toggleSidebar() } } label: {
                Label(work.concentrating ? L("Leave concentration") : Command.sidebar.title,
                      systemImage: work.concentrating ? "arrow.down.right.and.arrow.up.left" : "sidebar.left")
            }
            .help(tip(work.concentrating ? .concentrate : .sidebar))
        }
        ToolbarItem(placement: .navigation) {
            if work.current != nil, !work.concentrating {
                Button { work.perform(.files) } label: { Label(Command.files.title, systemImage: work.showsFiles ? "folder.fill" : "folder") }
                    .help(tip(.files))
            }
        }
        ToolbarItem(placement: .principal) {
            Button { work.perform(.palette) } label: {
                HStack(spacing: 7) {
                    AlmenaMark(color: palette.tint, lit: !work.inbox.isEmpty).frame(width: 22, height: 22)
                    if !work.concentrating && !narrow, let session = work.current {
                        let look = work.look(work.project(session))
                        if !look.emoji.isEmpty || look.color != nil { ProjectBadge(look: look, size: 18) }
                        Text(work.projectName(work.project(session))).foregroundStyle(.secondary)
                            .truncationMode(.middle).frame(maxWidth: 166).fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "chevron.right").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                    }
                    Text(work.current?.name ?? "Almena").fontWeight(.medium)
                        .truncationMode(.middle).frame(maxWidth: narrow ? 145 : 210).fixedSize(horizontal: true, vertical: false)
                    if let tree = work.current?.worktree, !narrow {
                        Label(tree.branch, systemImage: "arrow.triangle.branch").font(.callout).foregroundStyle(.secondary)
                            .truncationMode(.middle).frame(maxWidth: 170).fixedSize(horizontal: true, vertical: false)
                    }
                }.lineLimit(1).padding(.horizontal, 5).frame(height: 27).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Actions and sessions"))
            .accessibilityValue("\(work.current?.name ?? "Almena"), \(work.folder.lastPathComponent)")
            .help("\(tip(.palette))\n\(work.folder.path)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if !work.inbox.isEmpty {
                Button { work.perform(.inbox) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "tray.full.fill")
                        Text(String(work.inbox.count)).monospacedDigit().fontWeight(.semibold)
                    }.foregroundStyle(palette.signal)
                }
                .accessibilityLabel(L("Waiting for you: {0}", String(work.inbox.count))).help(tip(.inbox))
            }
            if !work.concentrating {
                if let session = work.current, session.pendingPrompt != nil {
                    Button { session.insertPendingPrompt(); work.focusCurrent() } label: {
                        Label(L("Insert the prompt"), systemImage: "text.insert").labelStyle(.titleAndIcon)
                    }.help(L("Writes the prompt in the terminal without sending it"))
                }
                if let session = work.current {
                    Picker(Command.conversation.title, selection: Binding(get: { session.flowing ? Face.flow : session.friendly ? .almena : .terminal }, set: { show($0, session) })) {
                        if session.talks { Text(verbatim: "Almena").tag(Face.almena) }
                        Text(L("Flow")).tag(Face.flow)
                        Text(verbatim: "Terminal").tag(Face.terminal)
                    }.pickerStyle(.segmented).fixedSize().help("\(tip(.flow))\n\(tip(.conversation))")
                }
                if work.current != nil {
                    Button { work.perform(.review) } label: { Label(Command.review.title, systemImage: Command.review.symbol) }
                        .help(tip(.review))
                }
                if work.current != nil {
                    Menu {
                        Menu(Command.splitRight.title, systemImage: Command.splitRight.symbol) { programs { work.split(.horizontal, with: $0) } }
                        Menu(Command.splitDown.title, systemImage: Command.splitDown.symbol) { programs { work.split(.vertical, with: $0) } }
                        if work.available(.zoomPane) {
                            Divider()
                            Button(work.zoomed ? L("Show all the panes") : Command.zoomPane.title) { work.perform(.zoomPane) }
                            Button(Command.hidePane.title) { work.perform(.hidePane) }
                        }
                    } label: { Label(L("Panes"), systemImage: "rectangle.split.2x1") }
                        .help(L("Panes"))
                }
                Menu {
                    Button(Command.newTask.title, systemImage: Command.newTask.symbol) { work.perform(.newTask) }
                    Divider()
                    programs { work.add($0) }
                    Divider()
                    Button(Command.openFolder.title, systemImage: Command.openFolder.symbol) { work.perform(.openFolder) }
                } label: { Label(L("New session"), systemImage: "plus") }
                    .help(L("New session"))
            }
        }
    }
}
