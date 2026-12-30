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
    /// What you knew the last time, so that a file folds or opens by itself only once.
    @State private var folded: [String: Knowledge.State] = [:]
    @State private var target: Target?
    /// What each piece of the code is, by file and line.
    @State private var colors: [String: [[CodeSpan]]] = [:]
    @State private var draft = ""
    @State private var criteria: [Criterion] = []
    @State private var scope = ReviewScope.start
    @State private var unfinished = ""
    @State private var writing = 0
    /// What was on screen of each file, to know it again.
    @State private var prints: [String: String] = [:]
    @State private var route = Route([]) { _ in nil }
    @State private var words = ""
    /// The change that the words are about: the whole task, or one message.
    @State private var subject: UUID?

    /// A line in its file. The list is one for all the files, so its identifier includes the path.
    struct Target: Equatable, Identifiable {
        let path: String
        let line: FileChange.Line
        var id: String { "\(path)#\(line.id)" }
        static func all(in file: FileChange) -> [Target] { file.lines.prefix(maxLines).map { Target(path: file.path, line: $0) } }
    }
    private var palette: Palette { style.palette }
    private var moment: Moment? { scope.moment }
    private var knowledge: Knowledge { work.knowledge(of: session) }
    /// A file is reviewed when you have seen all that changed in it, so not in a part of the task.
    private var reviewable: Bool { scope == .start }
    private var reviewed: Int { changes.filter { knowledge.states[$0.path] == .reviewed }.count }
    private static let maxLines = 1500

    private func refresh() async {
        let began = Date.now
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
            await knowledge.refresh()
            let seen = await Knowledge.prints(next.map(\.path), in: knowledge.root, before: began)
            guard !Task.isCancelled else { return }
            let most = Self.maxLines
            let painted = await Task.detached { [next] in
                Dictionary(next.map { ($0.path, CodeRow.spans($0.lines.prefix(most).map(CodeRow.init), CodeLanguage.of($0.path))) }) { _, last in last }
            }.value
            guard !Task.isCancelled else { return }
            colors = painted
            arrange(next)
            prints = seen
            // What you know stays folded. What is different from what you saw opens again.
            for file in next where reviewable && knowledge.states[file.path] != folded[file.path] {
                if knowledge.states[file.path] == .reviewed { closed.insert(file.id) } else { closed.remove(file.id) }
            }
            if reviewable { folded = knowledge.states }
            follow()
            issue = nil
        } catch { issue = error.localizedDescription }
        loading = false
    }

    /// The way of this part of the task, and what you wrote about it.
    private func follow() {
        var visits = session.trail.visits
        if let moment, let index = session.history.moments.firstIndex(of: moment) {
            let end = index + 1 < session.history.moments.count ? session.history.moments[index + 1].date : .distantFuture
            visits = visits.filter { $0.date >= moment.date && $0.date < end }
        }
        let next = Route(visits, changed: Set(changes.map(\.path)), place: knowledge.place)
        if next != route { route = next }
        let about = moment?.id ?? session.id
        if subject != about {
            subject = about
            words = knowledge.explanation(about)?.text ?? ""
        }
        // The files that it explains can be more by now.
        if !words.isEmpty { note(words) }
    }

    private func note(_ text: String) {
        guard let subject, subject == moment?.id ?? session.id else { return }
        let files = changes.map(\.path)
        knowledge.explain(subject, text, files: files.isEmpty ? knowledge.explanation(subject)?.files ?? [] : files)
    }

    private func toggle(_ file: FileChange) {
        if knowledge.states[file.path] == .reviewed {
            knowledge.mark(file.path, print: nil)
            for change in session.flow.chart.changes where change.path == file.path { knowledge.look(change.id, print: change.before) }
            closed.remove(file.id)
            return
        }
        guard let print = prints[file.path] else {
            // It was changing while it was read. It is read again before you say that you know it.
            Task { await refresh() }
            return
        }
        knowledge.mark(file.path, print: print)
        closed.insert(file.id)
        // The file could be different by now.
        Task { await knowledge.refresh() }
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
                            Text(scope.title).font(.headline).lineLimit(1)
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
                if reviewable, !changes.isEmpty, reviewed > 0 {
                    let text = L("Reviewed: {0} of {1}", String(reviewed), String(changes.count))
                    Label { Text(verbatim: "\(reviewed)/\(changes.count)") } icon: { Image(systemName: "checkmark") }
                        .labelStyle(.titleAndIcon).font(.callout).foregroundStyle(.secondary).fixedSize().help(text)
                        .accessibilityElement(children: .ignore).accessibilityLabel(text)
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
                ScrollViewReader { reader in ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                        if !route.stops.isEmpty {
                            RouteSection(route: route, palette: palette) { stop in
                                guard changes.contains(where: { $0.path == stop.name }) else { work.open(knowledge.url(stop.name)); return }
                                closed.remove(stop.name)
                                withAnimation { reader.scrollTo(stop.name, anchor: .top) }
                            }
                            Divider()
                        }
                        ExplanationSection(text: Binding(get: { words }, set: { words = $0; note($0) }), palette: palette)
                        Divider()
                        ForEach(changes) { file in
                            Section {
                                if !closed.contains(file.id) {
                                    let past = knowledge.explanations(of: file.path).filter { $0.id != subject }
                                    if !past.isEmpty { PastExplanations(items: past); Divider() }
                                    lines(file)
                                }
                            } header: { heading(file) }
                        }
                    }
                } }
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
        let state = reviewable ? knowledge.states[file.path] : nil
        return HStack(spacing: 0) {
            name(file, state)
            if reviewable {
                Button { toggle(file) } label: {
                    Image(systemName: state == .reviewed ? "checkmark.circle.fill" : "circle").font(.system(size: 14))
                        .foregroundStyle(state == .reviewed ? AnyShapeStyle(palette.tint) : AnyShapeStyle(.secondary)).frame(width: 38, height: 34).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(state == .reviewed ? L("Not reviewed yet") : L("I have reviewed it"))
                .accessibilityLabel("\(L("I have reviewed it")): \(file.path)").accessibilityAddTraits(state == .reviewed ? .isSelected : [])
            }
        }
        .background(palette.sidebar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func name(_ file: FileChange, _ state: Knowledge.State?) -> some View {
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
                    if state == .different { Text(L("It is not as you reviewed it")).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 4)
                if file.kind == .added { Text(L("New")).foregroundStyle(palette.added) }
                Text("+\(file.added)").foregroundStyle(palette.added)
                Text("−\(file.removed)").foregroundStyle(palette.removed)
            }
            .font(.callout).monospacedDigit().padding(.leading, 14).padding(.trailing, reviewable ? 4 : 14)
            .frame(height: 34 + (attention[file.path] == nil ? 0 : 12) + (state == .different ? 13 : 0)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(file.path)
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
                let spans = colors[file.path].flatMap { $0.indices.contains(line.id) ? $0[line.id] : nil } ?? []
                HStack(alignment: .top, spacing: 8) {
                    Text((line.new ?? line.old).map(String.init) ?? "").foregroundStyle(.secondary)
                        .frame(width: style.codeWidth(5), alignment: .trailing)
                    Text(line.kind == .added ? "+" : (line.kind == .removed ? "−" : " ")).foregroundStyle(line.kind == .added ? palette.added : palette.removed)
                    Group {
                        if line.kind == .section { Text(verbatim: line.text).foregroundStyle(.secondary) } else { CodeText(text: line.text, spans: spans, style: style) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(style.codeFont).padding(.vertical, 1.5).padding(.trailing, 10)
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

    private func background(_ line: FileChange.Line, active: Bool) -> Color {
        if active { return palette.tint.opacity(0.2) }
        return palette.paper(CodeRow(line).kind)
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
