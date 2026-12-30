import SwiftUI

struct SessionList: View {
    let work: Workspace
    let palette: Palette

    var body: some View {
        VStack(spacing: 0) {
            Button { work.perform(.palette) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    Text(L("Search or run…")).lineLimit(1)
                    Spacer(minLength: 0)
                    ShortcutHint(ShortcutStore.shared[.palette].label)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10).frame(height: 32)
                .background(.primary.opacity(0.048), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.horizontal, 12).padding(.top, 14)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if !work.inbox.isEmpty { waiting }
                        ForEach(work.projects, id: \.self) { project in
                            ProjectHeading(project: project, work: work, palette: palette)
                            ForEach(work.sessions(in: project)) { session in
                                SessionRow(session: session, work: work, palette: palette).id(session.id)
                            }
                        }
                    }.padding(.horizontal, 10).padding(.bottom, 12)
                }
                .onChange(of: work.selected, initial: true) {
                    if let id = work.selected { reader.scrollTo(id) }
                }
            }
            if let limits = work.limits { LimitsView(limits: limits, palette: palette).padding(.horizontal, 20).padding(.vertical, 10) }
            Divider().padding(.horizontal, 15)
            HStack(spacing: 0) {
                Button { work.chooseFolder() } label: {
                    Label(L("Open folder…"), systemImage: "folder.badge.plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8).contentShape(Rectangle())
                }
                .help("\(L("Open folder…")) · \(ShortcutStore.shared[.openFolder].label)")
                SettingsLink {
                    Image(systemName: "gearshape").frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .accessibilityLabel(L("Settings…")).help("\(L("Settings…")) · ⌘,")
            }
            .foregroundStyle(.secondary).buttonStyle(.plain)
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(L("Waiting for you")).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                ShortcutHint(ShortcutStore.shared[.answerNext].label)
            }
            .foregroundStyle(palette.signal).padding(.horizontal, 9).padding(.top, 15)
            ForEach(work.inbox) { session in
                Button { work.select(session) } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: session.symbol).foregroundStyle(palette.signal).frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(session.name).fontWeight(.medium).lineLimit(1)
                                Spacer(minLength: 4)
                                WaitingTime(since: session.since).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(session.reason.isEmpty || session.verification.score.failed > 0 ? session.headline : session.reason)
                                .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .padding(9).background(palette.signal.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(session.name), \(session.headline)").accessibilityValue(session.reason)
            }
        }
    }
}

private struct ProjectHeading: View {
    let project: URL
    let work: Workspace
    let palette: Palette
    private var look: ProjectLook { work.look(project) }

    @ViewBuilder private var launchers: some View {
        Button(Command.newTask.title) { work.compose(in: project) }
        Divider()
        ForEach(work.agents.programs) { program in
            Button { work.add(program, in: project) } label: { Label(program.name, systemImage: program.symbol) }
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 7) {
                ProjectBadge(look: look)
                Text(work.projectName(project))
                    .foregroundStyle(look.color == nil && look.name.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(palette.text))
                if look.pinned { Image(systemName: "pin.fill").font(.caption2).accessibilityLabel(L("Pinned")) }
            }
            .font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            .help(project.path)
            Spacer(minLength: 0)
            Menu { launchers } label: {
                Image(systemName: "plus").frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(L("New session in {0}", project.lastPathComponent))
            .help(L("New session in {0}", project.lastPathComponent))
        }
        .foregroundStyle(.secondary)
        .padding(.leading, 9).padding(.trailing, 6).padding(.top, 15).padding(.bottom, 1)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { work.sheet = .project(project) }
        .contextMenu {
            Button(look.pinned ? L("Unpin project") : L("Pin project")) { work.pin(project, !look.pinned) }
            Button(L("Name, color and emoji…")) { work.sheet = .project(project) }
            Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([project]) }
            Divider()
            launchers
        }
    }
}

private struct SessionRow: View {
    let session: Session
    let work: Workspace
    let palette: Palette
    @State private var hovered = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    private var selected: Bool { session.id == work.selected }
    private var help: String {
        var lines = [session.name, session.status, session.folder.path]
        if let index = work.ordered.firstIndex(where: { $0.id == session.id }), index < 9 { lines[0] += "   ⌘\(index + 1)" }
        if !session.note.isEmpty { lines.append(session.note) }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        HStack(spacing: 0) {
            Button { work.select(session) } label: {
                HStack(spacing: 8) {
                    StateIcon(session: session, palette: palette)
                    Text(session.name).lineLimit(1).truncationMode(.middle)
                        .fontWeight(selected ? .semibold : .regular)
                    Spacer(minLength: 2)
                    if session.activity != .working, session.examiner.places > 0 { LookBadge(places: session.examiner.places, palette: palette) }
                    if !session.verification.agreement.isEmpty { ScoreBadge(verification: session.verification, palette: palette) }
                    if selected && differentiate {
                        Image(systemName: "checkmark").foregroundStyle(palette.tint)
                    } else if session.worktree != nil && !hovered {
                        Image(systemName: "arrow.triangle.branch").font(.caption).foregroundStyle(.secondary)
                            .accessibilityLabel(L("In its own worktree"))
                    } else if !session.note.isEmpty && !hovered {
                        Image(systemName: "note.text").font(.caption).foregroundStyle(.secondary).accessibilityLabel(L("Has a note"))
                    }
                }
                .padding(.leading, 9).frame(height: 35).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(help)
            if hovered || selected {
                Menu { actions } label: {
                    Image(systemName: "ellipsis").frame(width: 24, height: 28).contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .fixedSize().foregroundStyle(.secondary)
                .accessibilityLabel(L("Options for {0}", session.name))
            }
        }
        .padding(.trailing, 7)
        .background(selected ? palette.tint.opacity(0.16) : Color.primary.opacity(hovered ? 0.055 : 0),
                    in: RoundedRectangle(cornerRadius: 9))
        .onHover { hovered = $0 }
        .contextMenu { actions }
    }

    @ViewBuilder private var actions: some View {
        Button(L("Name and note…")) { work.sheet = .details(session) }
        Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([session.folder]) }
        if session.ended {
            Button(L("Reopen session")) { work.reopen(session) }
        } else {
            Button(L("Open another in this folder")) { work.add(session.program, in: session.folder) }
        }
        if let date = session.resumes {
            Button(L("Do not continue at {0}", ContinueLater.text(date))) { session.continueLater(false) }
        } else if let date = session.renewal {
            Button(L("Continue when it renews, at {0}", ContinueLater.text(date))) { session.continueLater(true) }
        }
        Divider()
        Button(L("Close session"), role: .destructive) { work.close(session) }
    }
}
