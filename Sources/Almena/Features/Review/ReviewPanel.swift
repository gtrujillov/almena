import SwiftUI

struct ReviewPanel: View {
    let session: Session
    let work: Workspace
    let style: TerminalStyle
    @State private var changes: [FileChange] = []
    @State private var attention: [String: [Attention]] = [:]
    @State private var issue: String?
    @State private var loading = true
    @State private var closed: Set<String> = []
    @State private var target: Target?
    @State private var draft = ""
    @State private var criteria: [Criterion] = []
    @State private var scope = ReviewScope.start
    @State private var unfinished = ""
    @State private var writing = 0

    /// A line in its file. The list is one for all the files, so its identifier includes the path.
    struct Target: Equatable, Identifiable {
        let path: String
        let line: FileChange.Line
        var id: String { "\(path)#\(line.id)" }
        static func all(in file: FileChange) -> [Target] { file.lines.prefix(maxLines).map { Target(path: file.path, line: $0) } }
    }
    private var palette: Palette { style.palette }
    private var moment: Moment? { scope.moment }
    private static let maxLines = 1500

    private func refresh() async {
        do {
            await session.examine()
            let next: [FileChange]
            switch scope {
            case .moment(let moment): next = try await session.history.changes(during: moment)
            case .uncommitted: next = try await Git().changes(in: session.folder, since: nil)
            case .start:
                if case .failed(let text) = session.examiner.state { throw Git.Failure(message: text) }
                next = session.examiner.changes
            }
            guard !Task.isCancelled else { return }
            arrange(next)
            issue = nil
        } catch { issue = error.localizedDescription }
        loading = false
    }

    /// First what deserves a look, and then the rest in its usual order.
    private func arrange(_ next: [FileChange]) {
        let found = Dictionary(grouping: session.examiner.findings, by: \.path).mapValues { $0.map(\.kind).sorted() }
        let first = next.filter { found[$0.path] != nil }.sorted { found[$0.path]![0] < found[$1.path]![0] }
        let all = first + next.filter { found[$0.path] == nil }
        if found != attention { attention = found }
        if all != changes { changes = all }
    }

    private func agree() {
        var draft = TaskDraft(program: session.program, folder: session.folder)
        draft.criteria = criteria
        draft.pendingCriterion = unfinished
        session.verification.replace(draft.agreed)
        unfinished = ""
        work.agreeing = false
    }

    private func comment() {
        guard let target else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            session.comments.append(ReviewComment(path: target.path, line: target.line.new ?? target.line.old,
                                                  code: target.line.text, text: text))
        }
        draft = ""
        self.target = nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if session.history.moments.isEmpty, scope == .start {
                    Text(L("Changes")).font(.headline).accessibilityAddTraits(.isHeader)
                } else {
                    Button { work.remembering.toggle() } label: {
                        HStack(spacing: 5) {
                            Text(scope.title).font(.headline)
                            Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                        }.contentShape(Rectangle())
                    }
                    .help("\(Command.history.title) · \(ShortcutStore.shared[.history].label)")
                    .popover(isPresented: Binding(get: { work.remembering }, set: { work.remembering = $0 }), arrowEdge: .bottom) {
                        MomentList(history: session.history, chosen: $scope) { work.remembering = false }
                    }
                }
                if !changes.isEmpty {
                    Text("+\(changes.map(\.added).reduce(0, +))").foregroundStyle(palette.added)
                    Text("−\(changes.map(\.removed).reduce(0, +))").foregroundStyle(palette.removed)
                }
                Spacer()
                Button { work.agreeing = true } label: { Image(systemName: "checklist") }
                    .accessibilityLabel(L("Edit what done means")).help(L("Edit what done means"))
                    .popover(isPresented: Binding(get: { work.agreeing }, set: { if !$0 { agree() } }), arrowEdge: .bottom) {
                        AgreementEditor(criteria: $criteria, pending: $unfinished, folder: session.folder)
                            .padding(16).frame(width: 420)
                            .onAppear { criteria = session.verification.agreement.criteria }
                    }
                Button { Task { await refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel(L("Refresh")).help(L("Refresh"))
                Button { work.perform(.review) } label: { Image(systemName: "xmark") }
                    .accessibilityLabel(L("Close")).help("\(L("Close")) · \(ShortcutStore.shared[.review].label)")
            }
            .buttonStyle(.plain).monospacedDigit().padding(.horizontal, 16).frame(height: 46)
            Divider()
            if let moment { past(moment); Divider() }
            if scope != .start, session.examiner.places > 0 {
                Button { scope = .start } label: {
                    Label(L("To look at since the task began: {0}", String(session.examiner.places)), systemImage: "eye").frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain).foregroundStyle(palette.tint).padding(.horizontal, 16).padding(.vertical, 8)
                Divider()
            }
            if scope == .start, session.examiner.skipsEarlierWork {
                Label(L("There were changes without a commit before the task began. They are not reviewed here."), systemImage: "info.circle")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8)
                Divider()
            }
            if case .done(partial: true) = session.examiner.state {
                Label(L("Part of the changes could not be reviewed."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8)
                Divider()
            }
            if !session.verification.agreement.isEmpty, moment == nil {
                AgreementSection(session: session, work: work, palette: palette)
                Divider()
            }
            if let issue {
                ContentUnavailableView(L("No changes to show"), systemImage: "arrow.triangle.branch", description: Text(issue))
                    .frame(maxHeight: .infinity)
            } else if changes.isEmpty {
                ContentUnavailableView(loading ? L("Looking for changes…") : L("No changes yet"), systemImage: "checkmark.circle",
                                       description: Text(loading ? "" : L("What the agent edits will appear here.")))
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                        ForEach(changes) { file in
                            Section { if !closed.contains(file.id) { lines(file) } } header: { heading(file) }
                        }
                    }
                }
            }
            if !session.comments.isEmpty { pending }
        }
        .task(id: "\(work.pulse) \(scope.title) \(moment?.id.uuidString ?? "")") { await refresh() }
        .onChange(of: session.history.moments) { if let moment, !session.history.moments.contains(moment) { scope = .start } }
    }

    private func past(_ moment: Moment) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(moment.label).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            Button(L("Go back to before")) { work.goBack(session, to: moment) }
                .disabled(session.history.returning).help(L("Leaves the files as they were before this message"))
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func heading(_ file: FileChange) -> some View {
        Button { closed.formSymmetricDifference([file.id]) } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(closed.contains(file.id) ? 0 : 90)).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(file.path).fontWeight(.medium).lineLimit(1).truncationMode(.head)
                        .strikethrough(file.kind == .deleted)
                    if let reasons = attention[file.path] {
                        let text = reasons.map(\.title).joined(separator: " · ")
                        Label(text, systemImage: "eye").font(.caption.weight(.medium)).foregroundStyle(palette.tint).lineLimit(1).help(text)
                    }
                }
                Spacer(minLength: 4)
                if file.kind == .added { Text(L("New")).foregroundStyle(palette.added) }
                Text("+\(file.added)").foregroundStyle(palette.added)
                Text("−\(file.removed)").foregroundStyle(palette.removed)
            }
            .font(.callout).monospacedDigit().padding(.horizontal, 14).frame(height: attention[file.path] == nil ? 34 : 46)
            .background(palette.sidebar).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(file.path)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder private func lines(_ file: FileChange) -> some View {
        if file.binary {
            Text(L("Binary or very large file")).foregroundStyle(.secondary).padding(14)
        }
        ForEach(Target.all(in: file)) { place in
            let line = place.line
            Button {
                guard line.kind != .section else { return }
                target = target == place ? nil : place
                draft = ""
                writing += 1
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Text((line.new ?? line.old).map(String.init) ?? "").foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing)
                    Text(line.kind == .added ? "+" : (line.kind == .removed ? "−" : " "))
                    Text(verbatim: line.text.isEmpty ? " " : line.text).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(color(line)).padding(.vertical, 1.5).padding(.trailing, 10)
                .background(background(line, active: target == place)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(line.kind == .section ? "" : L("Click to comment"))
            if target == place {
                HStack(alignment: .bottom, spacing: 8) {
                    WritingField(text: $draft, label: L("Comment on this line…"), font: .systemFont(ofSize: 13), ink: NSColor(rgb: palette.ink),
                                 accent: NSColor(rgb: palette.accent), focus: writing, maxLines: 8, submit: comment) { key in
                        guard case .escape = key else { return false }
                        target = nil
                        return true
                    }
                    .overlay(alignment: .topLeading) {
                        if draft.isEmpty { Text(L("Comment on this line…")).foregroundStyle(.tertiary).allowsHitTesting(false).accessibilityHidden(true) }
                    }
                    .padding(.vertical, 3)
                    Button(L("Add"), action: comment).disabled(draft.isEmpty)
                }
                .padding(10).background(palette.canvas, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.tint)).padding(8)
            }
        }
        if file.lines.count > Self.maxLines {
            Text(L("{0} more lines", String(file.lines.count - Self.maxLines))).foregroundStyle(.secondary).padding(14)
        }
    }

    private func color(_ line: FileChange.Line) -> Color {
        switch line.kind {
        case .added: return palette.added
        case .removed: return palette.removed
        case .section: return .secondary
        case .context: return palette.text
        }
    }

    private func background(_ line: FileChange.Line, active: Bool) -> Color {
        if active { return palette.tint.opacity(0.2) }
        switch line.kind {
        case .added: return palette.added.opacity(0.09)
        case .removed: return palette.removed.opacity(0.09)
        case .section: return Color.primary.opacity(0.04)
        case .context: return .clear
        }
    }

    private var pending: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(session.comments) { item in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\((item.path as NSString).lastPathComponent):\(item.line ?? 0)").font(.caption).foregroundStyle(.secondary)
                                Text(item.text)
                            }
                            Spacer()
                            Button { session.comments.removeAll { $0.id == item.id } } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("Delete comment"))
                        }
                    }
                }
            }.frame(maxHeight: 130).fixedSize(horizontal: false, vertical: true)
            HStack {
                if let obstacle = session.replyObstacle {
                    Text(obstacle)
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("Send {0} to the agent", String(session.comments.count))) {
                    if session.reply(ReviewComment.message(session.comments)) { session.comments = []; work.focusCurrent() }
                }
                .buttonStyle(.borderedProminent).disabled(!session.acceptsReply)
            }
        }.padding(.horizontal, 14).padding(.bottom, 14)
    }
}
