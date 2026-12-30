import SwiftUI

struct InboxView: View {
    let work: Workspace
    let style: TerminalStyle
    @State private var selectedID: UUID?
    @State private var reply = ""
    @FocusState private var writing: Bool

    private var selected: Session? { work.inbox.first { $0.id == selectedID } ?? work.inbox.first }

    private func move(_ delta: Int) -> KeyPress.Result {
        let items = work.inbox
        guard !items.isEmpty else { return .handled }
        let index = items.firstIndex { $0.id == selected?.id } ?? 0
        selectedID = items[(index + delta + items.count) % items.count].id
        reply = ""
        return .handled
    }

    private func open(_ session: Session) {
        work.pendingAction = { work.select(session) }
        work.sheet = nil
    }

    private func submit(_ session: Session) {
        guard !reply.isEmpty, session.acceptsReply else { open(session); return }
        if session.reply(reply) {
            session.seen()
            work.seeCurrent()
            reply = ""
            selectedID = nil
        }
    }

    @AppStorage("inboxWidth") private var listWidth = 250.0

    var body: some View {
        VStack(spacing: 0) {
            SheetHeading(title: L("Inbox"), symbol: "tray",
                         detail: work.inbox.isEmpty ? "" : L("Waiting for you: {0}", String(work.inbox.count)))
            Divider()
            if let selected {
                HStack(spacing: 0) {
                    ScrollView { list(selected) }.frame(width: listWidth).background(style.palette.sidebar)
                    PanelDivider(size: $listWidth, usual: 250, limits: 180...420)
                    detail(selected)
                }
            } else {
                ContentUnavailableView(L("Nobody needs you"), systemImage: "checkmark.circle",
                                       description: Text(L("When an agent asks for something or finishes, it will appear here.")))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { writing = true }
    }

    private func list(_ selected: Session) -> some View {
        LazyVStack(spacing: 3) {
            ForEach(work.inbox) { session in
                Button { selectedID = session.id; reply = ""; writing = true } label: {
                    HStack(spacing: 9) {
                        Image(systemName: session.symbol).foregroundStyle(style.palette.signal).frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.name).fontWeight(.medium)
                            let look = work.look(work.project(session))
                            HStack(spacing: 5) {
                                if !look.emoji.isEmpty || look.color != nil { ProjectBadge(look: look, size: 15) }
                                Text(work.projectName(work.project(session))).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 2)
                        WaitingTime(since: session.since).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).padding(9)
                    .background(session.id == selected.id ? style.palette.tint.opacity(0.16) : .clear,
                                in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false)
                .accessibilityAddTraits(session.id == selected.id ? .isSelected : [])
            }
        }.padding(10)
    }

    private func detail(_ session: Session) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(session.headline, systemImage: session.symbol)
                .font(.headline).foregroundStyle(style.palette.signal).padding(.horizontal, 20).padding(.top, 18)
            ScrollView {
                Text(verbatim: session.reason.isEmpty ? L("Open the session to see the details.") : session.reason)
                    .font(session.activity == .permission ? Font(style.typeface.font(style.size)) : .body)
                    .lineSpacing(3).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }
            ContinueLater(session: session, palette: style.palette).padding(.horizontal, 20).padding(.bottom, 14)
            if session.activity == .finished, !session.verification.agreement.isEmpty {
                Divider()
                AgreementSection(session: session, work: work, palette: style.palette)
            }
            Divider()
            HStack(spacing: 10) {
                TextField(session.acceptsReply ? L("Reply to {0}…", session.name) : L("Press Return to answer in the terminal"), text: $reply)
                    .textFieldStyle(.plain).focused($writing)
                    .onSubmit { submit(session) }
                    .onKeyPress(.downArrow) { move(1) }
                    .onKeyPress(.upArrow) { move(-1) }
                Button(reply.isEmpty || !session.acceptsReply ? L("Open session") : L("Send")) { submit(session) }
                    .buttonStyle(.borderedProminent)
            }.padding(.horizontal, 20).frame(height: 56)
        }
    }
}
