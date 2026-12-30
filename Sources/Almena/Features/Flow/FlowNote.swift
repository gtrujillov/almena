import SwiftUI

/// What the task has changed, in one line, when it ends. It does not ask for anything and it does not stop anybody.
struct FlowNote: View {
    let session: Session
    let work: Workspace
    let style: TerminalStyle
    /// The last request changed something.
    var fresh = true

    private var chart: FlowChart { session.flow.chart }
    private var waiting: Int { let knowledge = work.knowledge(of: session); return chart.changes.count { knowledge.waits($0) } }

    static func parts(_ chart: FlowChart) -> [String] {
        var seen = Set<String>()
        return chart.layers.flatMap(\.pieces).filter { !$0.files.isEmpty && $0.seat.part != .test }.map(\.seat.part.name).filter { seen.insert($0).inserted }
    }

    private static func names(_ list: [String]) -> String {
        let shown = list.prefix(2).joined(separator: ", ")
        return list.count > 2 ? L("{0} and {1} more", shown, String(list.count - 2)) : shown
    }

    var body: some View {
        let waiting = waiting, parts = Self.parts(chart), reach = Array(Set(chart.flows.flatMap(\.reach))).sorted()
        if session.activity == .finished, session.flow.state == .done, !chart.changes.isEmpty, fresh || waiting > 0 {
            VStack(alignment: .leading, spacing: 3) {
                Button { open(guessing: false) } label: {
                    (Text(verbatim: waiting > 0 ? "◆ " : "✓ ").foregroundStyle(waiting > 0 ? palette.signal : palette.added)
                     + Text(L("Changes in {0}", parts.isEmpty ? Self.names(chart.changes.map(\.title)) : Self.names(parts)))
                     + Text(verbatim: reach.isEmpty ? "" : " · " + L("It can be noticed in {0}", Self.names(reach))).foregroundStyle(.secondary)
                     + Text(verbatim: " · " + (waiting > 0 ? L("Not looked at yet: {0}", String(waiting)) : L("You have looked at all of it"))).foregroundStyle(waiting > 0 ? AnyShapeStyle(palette.signal) : AnyShapeStyle(.secondary))
                     + Text(verbatim: "  \(ShortcutStore.shared[.flow].label)").foregroundStyle(palette.tint))
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).contentShape(Rectangle())
                }.help(L("Everything that changed since the task began. It is read from the code on this Mac and does not use tokens."))
                if waiting > 0, chart.flows.contains(where: \.guessable) {
                    Button { open(guessing: true) } label: { Text(verbatim: "→ \(L("Guess first where the change is"))").contentShape(Rectangle()) }.foregroundStyle(.secondary)
                }
            }.buttonStyle(.plain)
        }
    }

    private var palette: Palette { style.palette }

    private func open(guessing: Bool) {
        if work.selected != session.id { work.select(session) }
        session.flow.guessing = guessing
        session.flowing = true
    }
}
