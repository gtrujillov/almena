import SwiftUI

/// The files of the project, with whoever is touching them. It has the look of a listing, not of a dashboard.
struct FilesPanel: View {
    let files: ProjectFiles
    let session: Session
    let work: Workspace
    let palette: Palette
    let knowledge: Knowledge
    @State private var query = ""
    @State private var found: [FileNode]?
    /// The helper whose files are the only ones on screen.
    @State private var chosen: String?
    @FocusState private var searching: Bool

    private var member: Crew.Member? { chosen.flatMap { id in session.crew.members.first { $0.id == id } } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(L("Find a file"), text: $query).textFieldStyle(.plain).focused($searching).disableAutocorrection(true)
                    .onSubmit { if let first = found?.first { work.open(first.url) } }
                    .onExitCommand { query = ""; work.focusCurrent() }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel(L("Clear search"))
                }
                Button { work.perform(.files) } label: { Image(systemName: "xmark").frame(width: 22, height: 22).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel(L("Hide the files")).help("\(L("Hide the files")) · \(ShortcutStore.shared[.files].label)")
            }.padding(.leading, 14).padding(.trailing, 8).frame(height: 44)
            Divider()
            if !session.crew.helpers.isEmpty { crew; Divider() }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let found {
                        if found.isEmpty { note(L("No results")) }
                        ForEach(found) { flat($0) }
                    } else if let member {
                        if member.files.isEmpty { note(L("It has not touched any file yet.")) }
                        ForEach(member.files.keys.sorted(), id: \.self) { flat(FileNode(url: URL(fileURLWithPath: $0), folder: false, link: false)) }
                    } else {
                        if files.loaded, files.rows.isEmpty { note(L("This folder is empty.")) }
                        ForEach(files.rows) { row($0.node, name: $0.node.name, depth: $0.depth) }
                    }
                }.padding(.vertical, 6)
            }
        }
        .task(id: work.disk) {
            // An agent changes many files in a row.
            if files.loaded { try? await Task.sleep(for: .milliseconds(400)) }
            if !Task.isCancelled { await files.refresh() }
            if !Task.isCancelled { await knowledge.refresh() }
        }
        .task(id: "\(query)\n\(work.disk)") {
            if query.trimmingCharacters(in: .whitespaces).isEmpty { found = nil; return }
            try? await Task.sleep(for: .milliseconds(80))
            if Task.isCancelled { return }
            let result = await files.search(query)
            if !Task.isCancelled { found = result }
        }
        .onChange(of: session.crew.members.map(\.id)) { if member == nil { chosen = nil } }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.vertical, 8)
    }

    // MARK: Who is working

    private var crew: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                Text(L("Working here")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 14).padding(.bottom, 3).accessibilityAddTraits(.isHeader)
                ForEach(session.crew.members) { person($0) }
            }.padding(.vertical, 9)
        }.frame(maxHeight: 190).fixedSize(horizontal: false, vertical: true)
    }

    private func person(_ member: Crew.Member) -> some View {
        let name = member.id.isEmpty ? session.program.name : member.name
        return Button { chosen = chosen == member.id ? nil : member.id; query = "" } label: {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(verbatim: member.working ? "●" : "✓").font(.caption).foregroundStyle(member.working ? AnyShapeStyle(palette.tint) : AnyShapeStyle(.secondary)).frame(width: 12)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(verbatim: name).fontWeight(.medium)
                        Spacer(minLength: 0)
                        if !member.files.isEmpty { Text(L("Files: {0}", String(member.files.count))).font(.caption).foregroundStyle(.secondary) }
                    }
                    let detail = [member.task, member.working ? member.action : ""].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !detail.isEmpty { Text(verbatim: detail).font(.caption).foregroundStyle(.secondary).truncationMode(.middle) }
                }
            }
            .lineLimit(1).padding(.leading, member.id.isEmpty ? 0 : 12).padding(.horizontal, 8).padding(.vertical, 4)
            .background(chosen == member.id ? palette.tint.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(L("Show only the files it has touched"))
        .accessibilityLabel("\(name), \(member.working ? L("Working") : L("Finished"))").accessibilityValue(member.task)
        .accessibilityAddTraits(chosen == member.id ? .isSelected : [])
    }

    // MARK: Files

    /// Outside the tree, a file needs its folder to be recognized.
    private func flat(_ node: FileNode) -> some View {
        let base = files.root.path + "/"
        let path = node.id.hasPrefix(base) ? String(node.id.dropFirst(base.count)) : (node.id as NSString).abbreviatingWithTildeInPath
        return row(node, name: path, depth: 0)
    }

    private func row(_ node: FileNode, name: String, depth: Int) -> some View {
        let touch = session.crew.touch(node.id), change = files.changes[node.id], open = files.isOpen(node)
        let stirred = node.folder && !open && files.stirred.contains(node.id)
        let place = node.folder ? nil : knowledge.place(node.id), known = place.flatMap { knowledge.states[$0] }
        let words = place.flatMap { knowledge.explanations(of: $0).first?.text }
        return FileRow(palette: palette, action: { act(node) }) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(open ? 90 : 0))
                    .foregroundStyle(.tertiary).frame(width: 12).opacity(node.folder ? 1 : 0)
                Image(systemName: node.folder ? "folder" : node.link ? "arrow.up.right" : "doc.text").font(.system(size: 11))
                    .foregroundStyle(node.folder ? AnyShapeStyle(palette.tint) : AnyShapeStyle(.secondary)).frame(width: 16)
                Text(verbatim: name).truncationMode(.middle)
                    .foregroundStyle(change == .new ? palette.added : change == .modified || stirred ? palette.tint : palette.text)
                Spacer(minLength: 4)
                if let touch {
                    Image(systemName: touch.kind == .edited ? "pencil" : "eye").font(.system(size: 10, weight: touch.now ? .bold : .regular))
                        .foregroundStyle(touch.now ? AnyShapeStyle(palette.tint) : AnyShapeStyle(.secondary))
                        .help(touch.kind == .edited ? L("The agent has changed it in this request") : L("The agent has read it in this request"))
                }
                if words != nil { Image(systemName: "text.bubble").font(.system(size: 10)).foregroundStyle(.secondary) }
                if let known {
                    Image(systemName: known == .reviewed ? "checkmark" : "clock.arrow.circlepath").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                        .help(known == .reviewed ? L("You have reviewed it") : L("It is not as you reviewed it"))
                }
                if stirred { Circle().fill(palette.tint).frame(width: 5, height: 5) }
                if let change { Text(verbatim: change == .new ? "+" : "~").fontWeight(.bold).foregroundStyle(change == .new ? palette.added : palette.tint) }
            }
            .lineLimit(1).padding(.leading, CGFloat(depth) * 14)
            .opacity(files.isIgnored(node.id) ? 0.45 : 1)
        }
        .help([node.id, words.map { L("You wrote: “{0}”", $0) }].compactMap { $0 }.joined(separator: "\n\n"))
        .contextMenu { menu(node) }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel(name)
        .accessibilityValue([known.map { $0 == .reviewed ? L("You have reviewed it") : L("It is not as you reviewed it") } ?? "", words.map { L("You wrote: “{0}”", $0) } ?? "", node.folder ? (open ? L("Open folder") : L("Closed folder")) : "", change == .new ? L("New") : change == .modified ? L("Changed") : "",
                             touch.map { $0.kind == .edited ? L("The agent has changed it in this request") : L("The agent has read it in this request") } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAction { act(node) }
    }

    private func act(_ node: FileNode) {
        if node.folder { Task { await files.toggle(node) } }
        else if node.link { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
        else { work.open(node.url) }
    }

    @ViewBuilder private func menu(_ node: FileNode) -> some View {
        if !node.folder, !node.link { Button(L("Open")) { work.open(node.url) } }
        Button(session.program.executable == nil ? L("Write its path in the terminal") : L("Mention it to the agent")) { session.mention(node.url) }
            .disabled(!session.canMention(node.url))
        Divider()
        Button(L("Copy path")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(node.id, forType: .string)
        }
        Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
    }
}

private struct FileRow<Content: View>: View {
    let palette: Palette
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            content().font(.system(size: 12.5)).padding(.horizontal, 8).frame(height: 25)
                .background(.primary.opacity(hovered ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, 6).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 }
    }
}

/// Changes the width of the panel. A double click brings back the usual one.
struct FilesDivider: View {
    @Binding var width: Double
    @State private var start: Double?
    static let usual = 260.0, limits = 200.0...460.0

    var body: some View {
        Rectangle().fill(.separator).frame(width: 1).frame(width: 9).contentShape(Rectangle())
            .onHover { if $0 { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { value in
                let from = start ?? width
                start = from
                width = min(Self.limits.upperBound, max(Self.limits.lowerBound, from + value.translation.width))
            }.onEnded { _ in start = nil })
            .onTapGesture(count: 2) { width = Self.usual }
            .frame(width: 1).accessibilityHidden(true)
    }
}
