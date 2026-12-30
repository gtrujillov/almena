import SwiftUI

struct PaneArea: View {
    let work: Workspace
    let style: TerminalStyle
    let compact: Bool

    var body: some View {
        GeometryReader { proxy in
            let area = CGRect(origin: .zero, size: proxy.size)
            let layout = work.visiblePanes?.frames(in: area) ?? (panes: [:], dividers: [])
            let several = layout.panes.count > 1
            ZStack(alignment: .topLeading) {
                ForEach(work.sessions) { session in
                    let frame = layout.panes[session.id]
                    pane(session, visible: frame != nil, several: several)
                        .frame(width: (frame ?? area).width, height: (frame ?? area).height)
                        .offset(x: (frame ?? area).minX, y: (frame ?? area).minY)
                        .opacity(frame == nil ? 0 : 1)
                        .allowsHitTesting(frame != nil)
                        .accessibilityHidden(frame == nil)
                }
                ForEach(layout.dividers) { DividerHandle(divider: $0, work: work) }
            }
            .coordinateSpace(name: "panes")
        }
    }

    private func pane(_ session: Session, visible: Bool, several: Bool) -> some View {
        let selected = session.id == work.selected
        return VStack(spacing: 0) {
            if several {
                HStack(spacing: 7) {
                    StateIcon(session: session, palette: style.palette)
                    Text(session.name).fontWeight(selected ? .semibold : .regular)
                    if session.needsYou { Text(session.activity.title).foregroundStyle(style.palette.signal) }
                    Spacer(minLength: 0)
                }
                .font(.callout).lineLimit(1).foregroundStyle(selected ? .primary : .secondary)
                .padding(.horizontal, 12).frame(height: 28)
                .background(selected ? style.palette.tint.opacity(0.1) : .clear)
                .contentShape(Rectangle()).onTapGesture { work.select(session) }
            }
            ZStack {
                TerminalPane(session: session, visible: visible, selected: selected, style: style)
                    .padding(.horizontal, compact ? 8 : (several ? 12 : 20))
                    .padding(.vertical, compact ? 6 : (several ? 8 : 14))
                    .opacity(session.friendly ? 0 : 1).allowsHitTesting(!session.friendly).accessibilityHidden(session.friendly)
                if session.friendly { ConsoleView(session: session, work: work, style: style, visible: visible) }
            }
            if session.ended { EndedBar(session: session, work: work) }
        }
    }
}

private struct DividerHandle: View {
    let divider: PaneLayout.Divider
    let work: Workspace
    @State private var hovered = false

    var body: some View {
        let horizontal = divider.axis == .horizontal
        Rectangle().fill(hovered ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator))
            .frame(width: horizontal ? 1 : nil, height: horizontal ? nil : 1)
            .frame(width: divider.frame.width, height: divider.frame.height)
            .contentShape(Rectangle())
            .onHover { over in
                hovered = over
                if over { (horizontal ? NSCursor.resizeLeftRight : .resizeUpDown).push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("panes")).onChanged { value in
                let area = divider.area
                work.resize(divider.id, to: horizontal ? (value.location.x - area.minX) / max(1, area.width)
                                                       : (value.location.y - area.minY) / max(1, area.height))
            }.onEnded { _ in work.save() })
            .onTapGesture(count: 2) { work.resize(divider.id, to: 0.5); work.save() }
            .offset(x: divider.frame.minX, y: divider.frame.minY)
            .accessibilityHidden(true)
    }
}

private struct EndedBar: View {
    let session: Session
    let work: Workspace

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Label(session.status, systemImage: session.launchIssue == nil ? "stop.circle" : "exclamationmark.triangle")
                    .foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 4)
                Button(L("Close")) { work.close(session) }
                Button { work.reopen(session) } label: {
                    Label(session.conversation == nil ? L("Reopen") : L("Resume"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
    }
}

struct StateIcon: View {
    let session: Session
    let palette: Palette
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group {
            if session.needsYou {
                Image(systemName: session.symbol).foregroundStyle(palette.signal)
            } else if session.ended {
                Image(systemName: "stop.circle").foregroundStyle(.secondary)
            } else if session.activity == .working {
                Image(systemName: "circle.dotted").foregroundStyle(palette.tint)
                    .symbolEffect(.pulse, options: .repeating, isActive: !still)
            } else { ProgramGlyph(program: session.program).foregroundStyle(.secondary) }
        }
        .frame(width: 20, height: 20)
        .accessibilityLabel(session.status)
    }
}
