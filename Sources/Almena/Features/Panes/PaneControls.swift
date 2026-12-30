import SwiftUI

/// The name of a pane and what can be done with it, without knowing any key.
struct PaneHeading: View {
    let session: Session
    let work: Workspace
    let palette: Palette
    private var selected: Bool { session.id == work.selected }

    var body: some View {
        HStack(spacing: 7) {
            StateIcon(session: session, palette: palette)
            Text(session.name).fontWeight(selected ? .semibold : .regular)
            if session.needsYou { Text(session.activity.title).foregroundStyle(palette.signal) }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                button(work.zoomed ? "arrow.down.right.and.arrow.up.left" : Command.zoomPane.symbol,
                       work.zoomed ? L("Show all the panes") : Command.zoomPane.title, .zoomPane) { work.perform(.zoomPane) }
                if !work.zoomed { button("minus", L("Hide pane. Its session keeps running."), .hidePane) { work.perform(.hidePane) } }
                button("xmark", Command.close.title, .close) { work.close(session) }
            }.foregroundStyle(.secondary)
        }
        .font(.callout).lineLimit(1).foregroundStyle(selected ? .primary : .secondary)
        .padding(.leading, 12).padding(.trailing, 6).frame(height: 30)
        .background(selected ? palette.tint.opacity(0.1) : .clear)
        .contentShape(Rectangle()).onTapGesture { work.select(session) }
    }

    private func button(_ symbol: String, _ title: String, _ command: Command, action: @escaping () -> Void) -> some View {
        Button {
            if !selected { work.select(session) }
            action()
        } label: { Image(systemName: symbol).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(title).help("\(title) · \(ShortcutStore.shared[command].label)")
    }
}

/// An ordinary terminal does not get the readable view, so it offers the way to it.
struct AgentBar: View {
    let session: Session
    let work: Workspace

    var body: some View {
        if session.guest != nil, let agent = work.agents.agents.first(where: { $0.kind == .claude }) {
            bar {
                Text(L("{0} is running in an ordinary terminal.", agent.name))
                Text(L("The button starts a new conversation. This one stays open.")).foregroundStyle(.secondary)
            } actions: {
                Button(L("Open with the Almena view")) { work.openGuest(of: session, with: agent) }.buttonStyle(.borderedProminent)
                Button { session.dismissGuest(); work.focusCurrent() } label: { Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("Close")).help(L("Close"))
            }
        } else if session.untouched, !work.agents.agents.isEmpty {
            bar {
                Text(L("Write a command, or start with an agent:")).foregroundStyle(.secondary)
            } actions: {
                ForEach(work.agents.agents.prefix(3)) { agent in Button(agent.name) { work.swap(session, for: agent) } }
            }
        }
    }

    private func bar(@ViewBuilder text: () -> some View, @ViewBuilder actions: () -> some View) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2, content: text).font(.callout).lineLimit(2)
                Spacer(minLength: 4)
                actions().fixedSize()
            }.padding(.horizontal, 16).padding(.vertical, 9)
        }
    }
}
