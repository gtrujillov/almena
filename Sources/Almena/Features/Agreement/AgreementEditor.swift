import SwiftUI

/// Up to three lines. It is an agreement, not a document.
struct AgreementEditor: View {
    @Binding var criteria: [Criterion]
    /// Text that has not been added yet. It counts when the task starts.
    @Binding var pending: String
    let folder: URL
    @State private var offers: [String] = []
    @State private var container: String?
    @State private var schemes: [String] = []
    @State private var asking: Task<Void, Never>?
    @State private var trouble: String?

    private var open: [String] { offers.filter { offer in !criteria.contains { $0.text == offer } } }

    private func add(_ text: String, runs: Bool? = nil) {
        let item = Criterion(text, runs: runs)
        guard !item.text.isEmpty, criteria.count < Agreement.limit, !criteria.contains(where: { $0.text == item.text }) else { return }
        criteria.append(item)
    }

    /// Nothing runs until it is asked for: Xcode may need a while and download packages.
    private func ask(_ scheme: String? = nil) {
        guard let container else { return }
        let folder = folder
        trouble = nil
        asking = Task {
            defer { asking = nil }
            do {
                let environment = await ShellEnvironment.shared.forChecks()
                var scheme = scheme
                if scheme == nil {
                    let found = try await XcodeTests.schemes(container, in: folder, environment: environment)
                    guard !found.isEmpty else { trouble = L("This Xcode project has no schemes to test."); return }
                    if found.count > 1 { schemes = found; return }
                    scheme = found[0]
                }
                guard let scheme else { return }
                let command = try await XcodeTests.command(container, scheme: scheme, in: folder, environment: environment)
                try Task.checkCancellation()
                pending = command
            } catch is CancellationError {} catch { trouble = error.localizedDescription }
        }
    }

    @ViewBuilder private var xcode: some View {
        if asking != nil {
            ProgressView().controlSize(.small).accessibilityLabel(L("Asking Xcode…")).help(L("Asking Xcode…"))
            Button(L("Stop")) { asking?.cancel() }.controlSize(.small).fixedSize()
        } else if schemes.isEmpty {
            Button { ask() } label: { Label(L("Xcode tests"), systemImage: "plus").font(.callout) }
                .controlSize(.small).fixedSize().help(L("Asks Xcode how to test this project"))
        } else {
            Menu(L("Choose a scheme")) { ForEach(schemes, id: \.self) { name in Button(name) { ask(name) } } }
                .controlSize(.small).fixedSize()
        }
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
                    TextField(criteria.isEmpty ? L("Done when… a command or a sentence") : L("Something else?"), text: $pending, axis: .vertical)
                        .lineLimit(1...4).textFieldStyle(.plain).accessibilityLabel(L("Done when…"))
                        .onSubmit { add(pending); pending = "" }
                    if container != nil, pending.isEmpty, !criteria.contains(where: { $0.text.contains("xcodebuild") }) { xcode }
                    ForEach(open.prefix(3), id: \.self) { offer in
                        Button { add(offer, runs: true) } label: {
                            Label(offer, systemImage: "plus").font(.system(.callout, design: .monospaced)).lineLimit(1)
                        }
                        .controlSize(.small).fixedSize().help(L("Found in this project"))
                    }
                }
                if let trouble { Text(trouble).font(.callout).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled).padding(.leading, 29) }
            }
        }
        .task(id: folder) {
            asking?.cancel()
            schemes = []
            trouble = nil
            offers = ProjectChecks.find(in: folder)
            container = XcodeTests.container(in: folder)
        }
        .onDisappear { asking?.cancel() }
    }
}
