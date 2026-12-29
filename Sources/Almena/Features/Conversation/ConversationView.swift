import SwiftUI

/// The same session as the terminal, easier to read. The terminal keeps running underneath, one key away.
struct ConversationView: View {
    let session: Session
    let work: Workspace
    let style: TerminalStyle
    @State private var draft = ""
    @FocusState private var writing: Bool
    private var palette: Palette { style.palette }
    private static let bottom = "bottom"

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { area in ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 30) {
                        if session.talk.continued {
                            Label(L("The earlier messages are in the terminal."), systemImage: "clock").font(.callout).foregroundStyle(.secondary)
                        }
                        ForEach(session.talk.turns) { turn in
                            TurnView(turn: turn, last: turn.id == session.talk.turns.last?.id, session: session, work: work, palette: palette)
                        }
                        if session.activity == .working { Working(since: session.since, palette: palette) }
                        Color.clear.frame(height: 1).id(Self.bottom)
                    }
                    .frame(maxWidth: 720, alignment: .leading).padding(.horizontal, 26).padding(.vertical, 24)
                    .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .top)
                }
                .defaultScrollAnchor(.bottom)
                .overlay { if session.talk.turns.isEmpty, !session.activity.blocks, session.activity != .working { welcome } }
                .onChange(of: session.talk.turns.count) { withAnimation(.snappy) { reader.scrollTo(Self.bottom, anchor: .bottom) } }
            } }
            VStack(spacing: 10) {
                if session.activity.blocks { attention }
                if !session.ended { composer }
            }
            .frame(maxWidth: 760).padding(.horizontal, 20).padding(.bottom, 16).padding(.top, 6)
        }
        .background(palette.canvas)
        .contentShape(Rectangle()).simultaneousGesture(TapGesture().onEnded { if work.selected != session.id { work.select(session) } })
        .onChange(of: session.focusRequests, initial: true) { if session.active { writing = true } }
        .environment(\.openURL, OpenURLAction { url in TerminalPolicy.ask(toOpen: url.absoluteString); return .handled })
    }

    private var welcome: some View {
        VStack(spacing: 10) {
            AlmenaMark(color: palette.tint).frame(width: 52, height: 52)
            Text(session.greeted ? L("What do you want to do?") : L("Starting {0}…", session.program.name)).font(.title3.weight(.semibold))
            Text((session.folder.path as NSString).abbreviatingWithTildeInPath).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).padding(.horizontal, 26)
        }
    }

    private var attention: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(session.activity.title, systemImage: session.activity.symbol).font(.headline).foregroundStyle(palette.signal)
            if let request = session.request {
                Text(request.tool).font(.callout).foregroundStyle(.secondary)
                ScrollView {
                    Text(verbatim: request.detail).font(.system(size: 13, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 170).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(L("More options in the terminal")) { work.perform(.conversation) }.buttonStyle(.link)
                    Spacer()
                    Button(L("Deny")) { session.decide(allow: false) }
                    Button(L("Allow once")) { session.decide(allow: true) }.buttonStyle(.borderedProminent)
                }
            } else {
                Text(verbatim: session.reason).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Spacer()
                    Button(L("Answer in the terminal")) { work.perform(.conversation) }.buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(16).background(palette.signal.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(palette.signal.opacity(0.5)))
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard session.reply(text) else { return }
        draft = ""
        // The commands of the agent draw their own menus.
        if text.hasPrefix("/") { work.perform(.conversation) }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(session.activity.blocks ? L("Answer the agent first.") : L("Message for {0}…", session.program.name), text: $draft, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 14.5)).lineLimit(1...9).focused($writing).onSubmit(send)
                .onKeyPress(keys: [.return], phases: .down) { press in
                    guard press.modifiers.contains(.shift) else { return .ignored }
                    draft += "\n"
                    return .handled
                }
                .onKeyPress(.escape) {
                    guard session.activity == .working else { return .ignored }
                    session.interrupt()
                    return .handled
                }
                .padding(.vertical, 5)
            if session.activity == .working, draft.isEmpty {
                Button { session.interrupt() } label: { Image(systemName: "stop.fill").frame(width: 28, height: 28) }
                    .buttonStyle(.plain).background(.primary.opacity(0.1), in: Circle())
                    .accessibilityLabel(L("Stop the agent")).help(L("Stop the agent"))
            } else {
                Button(action: send) { Image(systemName: "arrow.up").fontWeight(.semibold).frame(width: 28, height: 28) }
                    .buttonStyle(.plain).foregroundStyle(palette.canvas)
                    .background(palette.tint.opacity(draft.isEmpty || !session.acceptsReply ? 0.35 : 1), in: Circle())
                    .disabled(draft.isEmpty || !session.acceptsReply).accessibilityLabel(L("Send")).help(L("Send"))
            }
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 8)
        .background(palette.sidebar, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(writing ? AnyShapeStyle(palette.tint.opacity(0.6)) : AnyShapeStyle(.separator)))
    }
}

private struct Working: View {
    let since: Date
    let palette: Palette
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "circle.dotted").foregroundStyle(palette.tint).symbolEffect(.pulse, options: .repeating, isActive: !still)
            Text(L("Working"))
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(Duration.seconds(max(0, context.date.timeIntervalSince(since))).formatted(.time(pattern: .minuteSecond))).monospacedDigit()
            }
        }.font(.callout).foregroundStyle(.secondary)
    }
}

private struct TurnView: View {
    let turn: Turn
    let last: Bool
    let session: Session
    let work: Workspace
    let palette: Palette
    @State private var hovered = false

    private var moment: Moment? {
        let line = turn.prompt.split(whereSeparator: \.isNewline).first.map { String($0.prefix(140)) }
        return session.history.moments.last { $0.label == line && !$0.returned }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !turn.prompt.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(turn.prompt).font(.system(size: 16, weight: .semibold)).lineSpacing(3).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let moment, session.activity != .working {
                        Button { work.goBack(session, to: moment) } label: { Image(systemName: "arrow.uturn.backward") }
                            .buttonStyle(.borderless).opacity(hovered ? 1 : 0)
                            .accessibilityLabel(L("Go back to before")).help(L("Leaves the files as they were before this message"))
                    }
                }
                .padding(.leading, 14)
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(palette.tint).frame(width: 3) }
            }
            ForEach(turn.parts) { part in
                switch part {
                case .text: RichText(text: part.text, palette: palette)
                case .steps(let steps): StepsView(steps: steps, palette: palette)
                }
            }
            if !(last && session.activity == .working) {
                if !turn.edited.isEmpty { files }
                if last, !session.verification.agreement.isEmpty {
                    AgreementSection(session: session, work: work, palette: palette)
                        .background(palette.sidebar, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .onHover { hovered = $0 }
    }

    private var files: some View {
        Button { if !work.reviewing { work.perform(.review) } } label: {
            HStack(spacing: 9) {
                Image(systemName: Command.review.symbol).foregroundStyle(palette.tint)
                Text(turn.edited.prefix(3).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
                     + (turn.edited.count > 3 ? " +\(turn.edited.count - 3)" : "")).lineLimit(1)
                Spacer()
                Text(Command.review.title).foregroundStyle(.secondary)
                ShortcutHint(ShortcutStore.shared[.review].label)
            }
            .font(.callout).padding(.horizontal, 14).frame(height: 38).contentShape(Rectangle())
            .background(palette.sidebar, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
    }
}

/// The work between two messages, folded: what matters is there, the detail is one click away.
private struct StepsView: View {
    let steps: [Step]
    let palette: Palette
    @State private var open = false
    @State private var opened: Set<String> = []

    private var summary: String {
        func count(_ kind: Step.Kind) -> Int { steps.count { $0.kind == kind } }
        let parts = [(Step.Kind.read, L("Files read: {0}", String(count(.read)))), (.search, L("Searches: {0}", String(count(.search)))),
                     (.edit, L("Edits: {0}", String(count(.edit)))), (.run, L("Commands: {0}", String(count(.run)))),
                     (.web, L("Web pages: {0}", String(count(.web)))), (.agent, L("Helpers: {0}", String(count(.agent)))),
                     (.other, L("Other tools: {0}", String(count(.other))))]
        return parts.filter { count($0.0) > 0 }.map(\.1).joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if steps.count > 1 {
                Button { open.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold)).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 18)
                        Text(summary)
                        if steps.contains(where: { $0.state == .failed }) { Image(systemName: "xmark.circle.fill").foregroundStyle(palette.removed) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.vertical, 3)
            }
            if open || steps.count == 1 { ForEach(steps) { row($0) } }
            else if let current = steps.last, current.state == .running { row(current) }
        }.font(.callout)
    }

    @ViewBuilder private func row(_ step: Step) -> some View {
        let shown = opened.contains(step.id)
        Button { opened.formSymmetricDifference([step.id]) } label: {
            HStack(spacing: 8) {
                Group {
                    if step.state == .running { ProgressView().controlSize(.mini) }
                    else { Image(systemName: step.state == .failed ? "xmark.circle.fill" : step.state == .stopped ? "minus.circle" : symbol(step.kind))
                        .foregroundStyle(step.state == .failed ? AnyShapeStyle(palette.removed) : AnyShapeStyle(.secondary)) }
                }.frame(width: 18)
                Text(verb(step)).foregroundStyle(.secondary)
                Text(verbatim: step.detail.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
                    .font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(step.output.isEmpty && !step.detail.contains("\n")).padding(.vertical, 3)
        if shown {
            ScrollView {
                Text(verbatim: (step.detail.contains("\n") ? step.detail + "\n\n" : "") + step.output)
                    .font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }.frame(maxHeight: 220).fixedSize(horizontal: false, vertical: true)
                .background(palette.sidebar, in: RoundedRectangle(cornerRadius: 8)).padding(.leading, 26)
        }
    }

    private func symbol(_ kind: Step.Kind) -> String {
        switch kind {
        case .read: return "doc.text"
        case .edit: return "pencil"
        case .run: return "terminal"
        case .search: return "magnifyingglass"
        case .web: return "globe"
        case .agent: return "person.2"
        case .other: return "wrench.and.screwdriver"
        }
    }

    private func verb(_ step: Step) -> String {
        switch step.kind {
        case .read: return L("Read")
        case .edit: return L("Edit")
        case .run: return L("Run")
        case .search: return L("Search")
        case .web: return L("Web")
        case .agent: return L("Helper")
        case .other: return step.tool.replacingOccurrences(of: "mcp__", with: "").replacingOccurrences(of: "__", with: " · ")
        }
    }
}
