import SwiftUI

/// Up to three lines. It is an agreement, not a document.
struct AgreementEditor: View {
    @Binding var criteria: [Criterion]
    /// Text that has not been added yet. It counts when the task starts.
    @Binding var pending: String
    let folder: URL
    @State private var offers: [String] = []

    private var open: [String] { offers.filter { offer in !criteria.contains { $0.text == offer } } }

    private func add(_ text: String, runs: Bool? = nil) {
        let item = Criterion(text, runs: runs)
        guard !item.text.isEmpty, criteria.count < Agreement.limit, !criteria.contains(where: { $0.text == item.text }) else { return }
        criteria.append(item)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !criteria.isEmpty {
                Text(L("Done when…")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            }
            ForEach($criteria) { $item in
                HStack(spacing: 9) {
                    Image(systemName: item.runs ? "terminal" : "eye").foregroundStyle(.tint).frame(width: 20).accessibilityHidden(true)
                    Text(item.text).font(item.runs ? .system(.body, design: .monospaced) : .body).lineLimit(2).textSelection(.enabled)
                    Spacer(minLength: 8)
                    Button(item.runs ? L("Almena runs it") : L("You check it")) { item.runs.toggle() }
                        .buttonStyle(.plain).font(.callout).foregroundStyle(.secondary).help(L("Click to change who checks it"))
                    Button { criteria.removeAll { $0.id == item.id } } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("Remove {0}", item.text))
                }
            }
            if criteria.count < Agreement.limit {
                HStack(spacing: 9) {
                    Image(systemName: "checklist").foregroundStyle(.secondary).frame(width: 20).accessibilityHidden(true)
                    TextField(criteria.isEmpty ? L("Done when… a command or a sentence") : L("Something else?"), text: $pending)
                        .textFieldStyle(.plain).accessibilityLabel(L("Done when…"))
                        .onSubmit { add(pending); pending = "" }
                    ForEach(open.prefix(3), id: \.self) { offer in
                        Button { add(offer, runs: true) } label: {
                            Label(offer, systemImage: "plus").font(.system(.callout, design: .monospaced)).lineLimit(1)
                        }
                        .controlSize(.small).fixedSize().help(L("Found in this project"))
                    }
                }
            }
        }
        .task(id: folder) { offers = ProjectChecks.find(in: folder) }
    }
}
