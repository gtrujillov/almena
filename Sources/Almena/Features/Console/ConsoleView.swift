import SwiftUI

/// The terminal of an agent, easier to read: same typeface, same keys, a prompt and a log.
/// The original terminal keeps running underneath, one key away.
struct ConsoleView: View {
    let session: Session
    let work: Workspace
    let style: TerminalStyle
    /// Hidden sessions do not spend energy on animations.
    var visible = true
    @State private var draft = ""
    /// Position in the previous messages while going through them with the arrows.
    @State private var recalled: Int?
    /// Each change brings the keyboard to the message.
    @State private var writing = 0
    @State private var query = ""
    @State private var found = 0
    @FocusState private var looking: Bool
    private var places: [Talk.Place] { session.searching ? session.talk.find(query) : [] }
    private var place: Talk.Place? { places.indices.contains(found) ? places[found] : nil }
    private var palette: Palette { style.palette }
    private static let bottom = "bottom"

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { area in ScrollViewReader { reader in VStack(spacing: 0) {
                if session.searching { searchBar(reader) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            banner
                            ForEach(session.talk.turns) { turn in
                                TurnLog(turn: turn, last: turn.id == session.talk.turns.last?.id, session: session, work: work, style: style,
                                        found: place?.turn == turn.id ? place : nil)
                            }
                        }
                        if session.activity.blocks { question }
                        if session.activity.broken, !session.ended {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: "✗ \(session.activity.title)").fontWeight(.semibold).foregroundStyle(palette.removed)
                                if !session.reason.isEmpty { Text(verbatim: session.reason).textSelection(.enabled) }
                                ContinueLater(session: session, palette: palette)
                            }
                        }
                        if session.activity == .working { Spinner(since: session.since, style: style, visible: visible) }
                        if !session.ended { prompt.onChange(of: draft) { reader.scrollTo(Self.bottom, anchor: .bottom) } }
                        Color.clear.frame(height: 1).id(Self.bottom)
                    }
                    .padding(.horizontal, 20).padding(.top, 14)
                    .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .topLeading)
                    .contentShape(Rectangle()).onTapGesture {
                        if work.selected != session.id { work.select(session) }
                        writing += 1
                    }
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: session.talk.turns.count) { reader.scrollTo(Self.bottom, anchor: .bottom) }
                .onChange(of: session.activity) { if session.activity.blocks { reader.scrollTo(Self.bottom, anchor: .bottom) } }
            } } }
            StatusLine(session: session, work: work, style: style)
        }
        .font(style.font()).foregroundStyle(palette.text).tint(palette.tint).background(palette.canvas)
        .onChange(of: session.focusRequests, initial: true) { if session.active { writing += 1 } }
        .onChange(of: session.handed) {
            guard let text = session.handed else { return }
            draft += (draft.isEmpty || draft.last?.isWhitespace == true ? "" : " ") + text
            session.handed = nil
            writing += 1
        }
        .environment(\.openURL, OpenURLAction { url in TerminalPolicy.ask(toOpen: url.absoluteString); return .handled })
    }

    // MARK: Search

    private func searchBar(_ reader: ScrollViewProxy) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: "/").fontWeight(.bold).foregroundStyle(palette.tint).accessibilityHidden(true)
            TextField(L("Find in this conversation"), text: $query).textFieldStyle(.plain).focused($looking)
                .onSubmit { go(1, reader); looking = true }
                .onKeyPress(phases: .down) { key in
                    if key.key == .escape { close(); return .handled }
                    if key.key == .return, key.modifiers.contains(.shift) { go(-1, reader); return .handled }
                    return .ignored
                }
            if !query.isEmpty {
                Text(places.isEmpty ? L("No results") : L("{0} of {1}", String(found + 1), String(places.count))).foregroundStyle(.secondary).monospacedDigit()
            }
            Button { go(-1, reader) } label: { Image(systemName: "chevron.up") }.disabled(places.isEmpty).accessibilityLabel(L("Previous result")).help("⇧↩")
            Button { go(1, reader) } label: { Image(systemName: "chevron.down") }.disabled(places.isEmpty).accessibilityLabel(L("Next result")).help("↩")
            Button { close() } label: { Image(systemName: "xmark") }.accessibilityLabel(L("Close")).help("esc")
        }
        .buttonStyle(.plain).padding(.horizontal, 20).frame(height: 36).background(palette.sidebar)
        .onAppear { looking = true }
        .onChange(of: query) { found = max(0, places.count - 1); show(reader) }
    }

    private func go(_ step: Int, _ reader: ScrollViewProxy) {
        let count = places.count
        guard count > 0 else { return }
        found = (found + step + count) % count
        show(reader)
    }

    private func show(_ reader: ScrollViewProxy) {
        guard let place else { return }
        reader.scrollTo(place.turn, anchor: .top)
        // The parts of a message only exist once it is on the screen.
        if let part = place.part { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { reader.scrollTo(part, anchor: .center) } }
    }

    private func close() {
        session.searching = false
        query = ""
        writing += 1
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 9) {
                AlmenaMark(color: palette.tint).frame(width: 18, height: 18)
                Text(session.program.name).fontWeight(.semibold)
                Text((session.folder.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            if session.talk.continued {
                Text("\(L("The earlier messages are in the original terminal.")) \(ShortcutStore.shared[.conversation].label)").foregroundStyle(.secondary)
            }
            if !session.greeted, !session.activity.blocks { Text(L("Starting {0}…", session.program.name)).foregroundStyle(.secondary) }
        }
    }

    // MARK: Answers

    private var question: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("▲ \(session.activity.title)").fontWeight(.semibold).foregroundStyle(palette.signal)
            if let request = session.request {
                HStack(alignment: .top, spacing: 0) {
                    Text(verbatim: "\(request.tool)  ").foregroundStyle(palette.signal)
                    ScrollView {
                        Text(verbatim: request.detail).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 220).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 20) {
                    choice("y", L("Allow once")) { session.decide(allow: true) }
                    choice("n", L("Deny")) { session.decide(allow: false) }
                    choice(ShortcutStore.shared[.conversation].label, L("More options in the terminal")) { session.lendTerminal() }
                }
            } else {
                Text(verbatim: session.reason).textSelection(.enabled)
                choice(ShortcutStore.shared[.conversation].label, L("Answer in the terminal")) { session.lendTerminal() }
            }
        }
        .padding(.leading, 14).padding(.vertical, 2)
        .overlay(alignment: .leading) { Rectangle().fill(palette.signal).frame(width: 2) }
    }

    private func choice(_ key: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(key).fontWeight(.semibold).foregroundStyle(palette.canvas).padding(.horizontal, 6).background(palette.signal)
                Text(title)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    // MARK: Prompt

    private var prompt: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(verbatim: "❯ ").fontWeight(.bold).foregroundStyle(session.acceptsReply ? palette.tint : .secondary)
                .accessibilityHidden(true)
            WritingField(text: $draft, label: L("Message for {0}…", session.program.name), font: style.typeface.font(style.size),
                         ink: NSColor(rgb: palette.ink), accent: NSColor(rgb: palette.accent), focus: writing, submit: send, press: press)
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text(L("Message for {0}…", session.program.name)).foregroundStyle(.tertiary).lineLimit(1)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            // It always keeps its place, so the lines do not move when you begin to write.
            Button(action: send) { Text(verbatim: "↩ \(L("Send"))").contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(session.acceptsReply ? AnyShapeStyle(palette.tint) : AnyShapeStyle(.secondary))
                .disabled(!session.acceptsReply).padding(.leading, 14).help("\(session.replyObstacle ?? L("Send")) · ⇧↩ \(L("New line"))")
                .opacity(draft.isEmpty ? 0 : 1).accessibilityHidden(draft.isEmpty)
        }
    }

    private func press(_ key: WritingField.Key) -> Bool {
        switch key {
        case .interrupt: if session.activity == .working { session.interrupt() } else { draft = ""; recalled = nil }
        case .escape: if session.activity == .working { session.interrupt() }
        case .up: return recall(-1)
        case .down: return recall(1)
        case .letter(let letter):
            // The pause avoids answering with a key that was meant for the previous line.
            guard draft.isEmpty, session.request != nil, ["y", "n"].contains(letter), Date.now.timeIntervalSince(session.since) > 0.6 else { return false }
            session.decide(allow: letter == "y")
        }
        return true
    }

    private func recall(_ step: Int) -> Bool {
        let past = session.talk.turns.map(\.prompt).filter { !$0.isEmpty }
        // Inside a longer text the arrows move the cursor.
        guard !past.isEmpty, draft.isEmpty || recalled.map({ $0 < past.count && past[$0] == draft }) == true else { return false }
        let next = (draft.isEmpty ? past.count : recalled ?? past.count) + step
        guard next >= 0 else { return true }
        recalled = next < past.count ? next : nil
        draft = next < past.count ? past[next] : ""
        return true
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard session.reply(text) else { return }
        draft = ""
        recalled = nil
        // The commands of the agent draw their own menus.
        if text.hasPrefix("/") { session.lendTerminal() }
    }
}

extension TerminalStyle {
    func font(_ change: Int = 0) -> Font { Font(typeface.font(max(9, size + change)) as CTFont) }
    func ansi(_ index: Int) -> Color { Color(nsColor: NSColor(rgb: palette.ansi[index])) }
}

private struct StatusLine: View {
    let session: Session
    let work: Workspace
    let style: TerminalStyle

    var body: some View {
        // What does not fit disappears whole, from the least to the most important.
        ViewThatFits(in: .horizontal) {
            line(hints: true, words: true)
            line(hints: true, words: false)
            line(hints: false, words: false)
        }
        .font(style.font(-2)).lineLimit(1).padding(.horizontal, 20).frame(height: 26).background(style.palette.sidebar)
    }

    private func act(_ command: Command) {
        if work.selected != session.id { work.select(session) }
        work.perform(command)
    }

    private func line(hints: Bool, words: Bool) -> some View {
        func hint(_ keys: String, _ word: String, action: @escaping () -> Void) -> some View {
            Button(action: action) { Text(words ? "\(keys) \(word)" : word).frame(maxHeight: .infinity).contentShape(Rectangle()) }
                .buttonStyle(.plain).help(keys)
        }
        return HStack(spacing: 14) {
            Text(session.folder.lastPathComponent).foregroundStyle(style.palette.tint)
            Text(session.status).foregroundStyle(session.needsYou ? AnyShapeStyle(style.palette.signal) : AnyShapeStyle(.secondary))
            if let context = session.limits?.context {
                Text(L("Context {0}%", String(context))).foregroundStyle(context >= 85 ? AnyShapeStyle(style.palette.removed) : AnyShapeStyle(.secondary))
                    .help(L("How full the memory of this conversation is"))
            }
            Spacer(minLength: 0)
            Group {
                if session.activity == .working { hint("⌃C", L("Stop")) { session.interrupt() } }
                if hints {
                    hint(ShortcutStore.shared[.review].label, L("Changes")) { act(.review) }
                    hint(ShortcutStore.shared[.conversation].label, L("Original")) { act(.conversation) }
                }
            }.foregroundStyle(.secondary)
        }
    }
}

struct Spinner: View {
    let since: Date
    let style: TerminalStyle
    let visible: Bool
    @AppStorage(Companion.key) private var companion = Companion.dots
    @Environment(\.accessibilityReduceMotion) private var still
    private static let frames = Array("⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏")

    var body: some View {
        HStack(alignment: companion == .dots ? .firstTextBaseline : .bottom, spacing: companion == .dots ? 0 : 6) {
            if companion != .dots { CompanionView(companion: companion, palette: style.palette, height: CGFloat(style.size) * 2.8, paused: !visible) }
            label
        }.accessibilityElement(children: .ignore).accessibilityLabel(L("Working"))
    }

    private var label: some View {
        TimelineView(.animation(minimumInterval: still || companion != .dots ? 1 : 0.1, paused: !visible)) { context in
            let passed = max(0, context.date.timeIntervalSince(since))
            HStack(spacing: 0) {
                if companion == .dots {
                    Text(verbatim: still ? "● " : "\(Self.frames[Int(passed * 10) % Self.frames.count]) ").foregroundStyle(style.palette.tint)
                }
                Text("\(L("Working")) \(Duration.seconds(passed).formatted(.time(pattern: .minuteSecond)))").foregroundStyle(.secondary)
            }
        }
    }
}

private struct TurnLog: View {
    let turn: Turn
    let last: Bool
    let session: Session
    let work: Workspace
    let style: TerminalStyle
    let found: Talk.Place?
    @State private var hovered = false
    @State private var copied = false
    private var palette: Palette { style.palette }

    private var moment: Moment? {
        let line = turn.prompt.split(whereSeparator: \.isNewline).first.map { String($0.prefix(140)) }
        return session.history.moments.last { $0.label == line && !$0.returned }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if !turn.prompt.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: "❯ ").fontWeight(.bold).foregroundStyle(palette.tint)
                    Text(verbatim: turn.prompt).fontWeight(.semibold).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    if hovered, !turn.answer.isEmpty {
                        Button(copied ? "✓ \(L("Copied"))" : L("Copy answer")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(turn.answer, forType: .string)
                            copied = true
                        }.buttonStyle(.plain).foregroundStyle(palette.tint).padding(.horizontal, 14)
                    }
                    if hovered, let moment, session.activity != .working {
                        Button("↩ \(L("Go back to before"))") { work.goBack(session, to: moment) }
                            .buttonStyle(.plain).foregroundStyle(palette.tint).help(L("Leaves the files as they were before this message"))
                    } else {
                        Text(turn.date.formatted(.dateTime.hour().minute().locale(Localizer.shared.locale))).foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 6)
                .background(found.map { $0.part == nil } == true ? palette.tint.opacity(0.22) : palette.sidebar).padding(.horizontal, -20)
            }
            ForEach(turn.parts) { part in
                Group {
                    switch part {
                    case .text: RichText(text: part.text, style: style)
                    case .steps(let steps): StepLog(steps: steps, style: style)
                    }
                }
                .overlay(alignment: .leading) {
                    if found?.part == part.id { Rectangle().fill(palette.tint).frame(width: 3).offset(x: -12) }
                }
            }
            if !(last && session.activity == .working) {
                if !turn.edited.isEmpty { summary }
                if last { checks }
            }
        }
        .onHover { hovered = $0; if !$0 { copied = false } }
    }

    private var summary: some View {
        let lines = turn.steps.flatMap(\.changes)
        return Button { if !work.reviewing { work.perform(.review) } } label: {
            HStack(spacing: 12) {
                Text(turn.edited.count == 1 ? (turn.edited[0] as NSString).lastPathComponent : L("Changed files: {0}", String(turn.edited.count)))
                Text(verbatim: "+\(lines.count { $0.kind == .added })").foregroundStyle(palette.added)
                Text(verbatim: "−\(lines.count { $0.kind == .removed })").foregroundStyle(palette.removed)
                Text("\(ShortcutStore.shared[.review].label) \(Command.review.title)").foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    /// The agreement, as the output of its commands.
    @ViewBuilder private var checks: some View {
        let proof = session.verification
        if !proof.agreement.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(proof.agreement.criteria) { item in
                    let state = proof.state(item)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(verbatim: proof.running == item.id ? "… " : state == .passed ? "✓ " : state == .failed ? "✗ " : "○ ")
                            .foregroundStyle(state == .passed ? AnyShapeStyle(palette.added) : state == .failed ? AnyShapeStyle(palette.removed) : AnyShapeStyle(.secondary))
                        Text(verbatim: item.text)
                    }
                }
                if !proof.busy, session.examiner.places > 0 {
                    Button("→ \(L("To look at: {0}", String(session.examiner.places))) \(ShortcutStore.shared[.review].label)") { work.reviewing = true }
                        .buttonStyle(.plain).foregroundStyle(palette.tint)
                }
                if !proof.busy, !proof.agreement.proofs.isEmpty {
                    Button("→ \(L("Proof report…")) \(ShortcutStore.shared[.report].label)") { work.sheet = .report(session) }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                if proof.failures != nil, !proof.busy, session.acceptsReply {
                    Button("→ \(L("Ask the agent to fix it"))") { work.sendFailures(session) }.buttonStyle(.plain).foregroundStyle(palette.tint)
                }
            }
        }
    }
}

/// What the agent does, one line each, with its result right below.
private struct StepLog: View {
    let steps: [Step]
    let style: TerminalStyle
    @State private var all = false
    @State private var opened: Set<String> = []
    private static let few = 6
    private var palette: Palette { style.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if steps.count > Self.few {
                Button { all.toggle() } label: {
                    Text(all ? "▾ \(L("Show less"))" : "▸ \(L("Earlier actions: {0}", String(steps.count - Self.few)))").contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            ForEach(all ? steps : steps.suffix(Self.few)) { step in
                line(step)
                result(step)
            }
        }
    }

    private func line(_ step: Step) -> some View {
        Button { opened.formSymmetricDifference([step.id]) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: mark(step.state)).foregroundStyle(step.state == .failed ? AnyShapeStyle(palette.removed)
                    : step.state == .done ? AnyShapeStyle(palette.added) : AnyShapeStyle(.secondary))
                Text(verb(step) + " ").foregroundStyle(color(step.kind))
                Text(verbatim: step.detail.split(whereSeparator: \.isNewline).first.map(String.init) ?? "").lineLimit(1).truncationMode(.middle)
                let added = step.changes.count { $0.kind == .added }, removed = step.changes.count { $0.kind == .removed }
                if added + removed > 0 {
                    Text(verbatim: "  +\(added)").foregroundStyle(palette.added)
                    Text(verbatim: " −\(removed)").foregroundStyle(palette.removed)
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func result(_ step: Step) -> some View {
        let open = opened.contains(step.id)
        if !step.changes.isEmpty {
            let shown = open ? step.changes : Array(step.changes.prefix(12))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, change in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(verbatim: String(repeating: " ", count: max(0, 5 - String(change.number).count)) + "\(change.number) ").foregroundStyle(.tertiary)
                        Text(verbatim: (change.kind == .added ? "+ " : change.kind == .removed ? "- " : "  ") + change.text)
                            .foregroundStyle(change.kind == .added ? palette.added : change.kind == .removed ? palette.removed : palette.text.opacity(0.65))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 1)
                    .background(change.kind == .added ? palette.added.opacity(0.1) : change.kind == .removed ? palette.removed.opacity(0.1) : .clear)
                }
                if shown.count < step.changes.count { more(step, step.changes.count - shown.count) }
            }.font(style.font(-1)).textSelection(.enabled)
        } else if step.kind == .run || step.state == .failed || open {
            let lines = step.output.trimmingCharacters(in: .newlines).components(separatedBy: "\n").filter { open || !$0.isEmpty }
            let shown = open ? lines : Array(lines.suffix(step.state == .failed ? 10 : 4))
            if lines != [""], !lines.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    if shown.count < lines.count { more(step, lines.count - shown.count) }
                    if open, step.detail.contains("\n") { Text(verbatim: step.detail).padding(.bottom, 6) }
                    Text(verbatim: shown.joined(separator: "\n"))
                }
                .font(style.font(-1)).foregroundStyle(.secondary).textSelection(.enabled).padding(.leading, 18)
            }
        }
    }

    private func more(_ step: Step, _ count: Int) -> some View {
        Button("… \(L("More lines: {0}", String(count)))") { opened.insert(step.id) }.buttonStyle(.plain).foregroundStyle(palette.tint)
    }

    private func mark(_ state: Step.State) -> String {
        switch state {
        case .running: return "… "
        case .done: return "✓ "
        case .failed: return "✗ "
        case .stopped: return "– "
        }
    }

    private func color(_ kind: Step.Kind) -> Color {
        switch kind {
        case .read: return style.ansi(4)
        case .edit: return style.ansi(2)
        case .run: return style.ansi(3)
        case .search, .web: return style.ansi(6)
        case .agent, .other: return style.ansi(5)
        }
    }

    private func verb(_ step: Step) -> String {
        let word: String
        switch step.kind {
        case .read: word = L("Read")
        case .edit: word = L("Edit")
        case .run: word = L("Run")
        case .search: word = L("Search")
        case .web: word = L("Web")
        case .agent: word = L("Helper")
        case .other: word = step.tool.replacingOccurrences(of: "mcp__", with: "").replacingOccurrences(of: "__", with: ":")
        }
        // The names form a column, as in a table of the shell.
        return word.lowercased().padding(toLength: max(8, word.count), withPad: " ", startingAt: 0)
    }
}
