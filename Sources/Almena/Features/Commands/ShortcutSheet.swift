import SwiftUI

struct ShortcutSheet: View {
    var body: some View {
        VStack(spacing: 0) {
            SheetHeading(title: L("Keyboard shortcuts"), symbol: "keyboard")
            Divider()
            ScrollView {
                HStack(alignment: .top, spacing: 36) {
                    column([.agents, .panes])
                    column([.sessions, .view])
                }.padding(24)
            }
        }
    }

    private func column(_ groups: [Command.Group]) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(groups, id: \.self) { group in
                VStack(alignment: .leading, spacing: 9) {
                    Text(group.title).font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(Command.allCases.filter { $0.group == group }) { command in
                        row(command.title, ShortcutStore.shared[command].label)
                    }
                    if group == .sessions { row(L("Go to session"), "⌘1–9") }
                    if group == .view { row(L("Text size"), "⌘+ ⌘−") }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ title: String, _ keys: String) -> some View {
        HStack { Text(title); Spacer(minLength: 8); Text(keys).monospaced().foregroundStyle(.secondary) }
            .accessibilityElement(children: .combine)
    }
}
