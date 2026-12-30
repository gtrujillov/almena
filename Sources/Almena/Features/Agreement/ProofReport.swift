import SwiftUI

/// What was agreed and what was proven, ready for a pull request. It never says that the code is right.
struct ProofReport: Equatable {
    static let site = "https://github.com/gtrujillov/almena"
    /// The code that was checked, for a person: its commit and whether something is missing from it.
    struct Code: Equatable {
        var commit: String
        var complete: Bool
    }

    let agreement: Agreement
    let version: String?
    var code: Code?

    @MainActor static func make(for session: Session) async -> ProofReport {
        let proof = session.verification
        await proof.refresh()
        let code = await Git().code(in: session.folder, version: proof.version)
        return ProofReport(agreement: proof.agreement, version: proof.version, code: code)
    }

    var markdown: String {
        let score = agreement.score(version: version)
        var lines = ["## " + L("Checks"), "", "**\(L("{0} of {1} checks", String(score.passed), String(score.total)))**"]
        if let code {
            lines[2] += " · " + (code.complete ? L("Commit {0}", "`\(code.commit)`") : L("Commit {0} with changes that are not committed", "`\(code.commit)`"))
        }
        func section(_ title: String, _ items: [Criterion], _ note: (Criterion) -> String) {
            guard !items.isEmpty else { return }
            lines += ["", "### " + title] + items.map { item in
                let extra = note(item)
                return "- " + (item.runs ? Self.quoted(item.text) : item.text) + (extra.isEmpty ? "" : " · " + extra)
            }
        }
        func items(_ state: Agreement.State, runs: Bool? = nil) -> [Criterion] {
            agreement.criteria.filter { agreement.state($0, version: version) == state && (runs == nil || $0.runs == runs) }
        }
        func time(_ item: Criterion) -> String { "\(max(1, Int((agreement.proofs[item.id]?.seconds ?? 0).rounded()))) s" }
        section(L("Failed"), items(.failed)) { $0.runs ? time($0) : "" }
        section(L("Passed when run"), items(.passed, runs: true), time)
        section(L("Checked by a person"), items(.passed, runs: false)) { _ in "" }
        section(L("Not checked"), items(.outdated) + items(.unchecked)) { item in
            agreement.state(item, version: version) == .outdated ? L("The code has changed") : ""
        }
        lines += ["", L("Run on a Mac with {0}. It covers only these checks.", "[Almena](\(Self.site))")]
        return lines.joined(separator: "\n") + "\n"
    }

    /// A command may contain the same mark that surrounds it.
    static func quoted(_ text: String) -> String {
        let longest = text.split { $0 != "`" }.map(\.count).max() ?? 0
        let mark = String(repeating: "`", count: longest + 1)
        return longest == 0 ? mark + text + mark : "\(mark) \(text) \(mark)"
    }
}

struct ReportView: View {
    let session: Session
    let work: Workspace
    let style: TerminalStyle
    @State private var text = ""
    @State private var made: ProofReport?
    @State private var version: String?

    private var outdated: Bool { made != nil && session.verification.version != version }

    private func make() async {
        let report = await ProofReport.make(for: session)
        made = report
        version = report.version
        text = report.markdown
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L("Proof report")).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(L("Edit it and paste it in your pull request. Almena does not send it anywhere.")).font(.callout).foregroundStyle(.secondary)
            }
            TextEditor(text: $text).font(style.font(-1)).scrollContentBackground(.hidden).padding(10)
                .background(style.palette.canvas, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
                .accessibilityLabel(L("Proof report"))
            HStack(spacing: 12) {
                if outdated {
                    Label(L("The code has changed"), systemImage: "clock.arrow.circlepath").foregroundStyle(.secondary)
                    Button(L("Write it again")) { Task { await make() } }.disabled(session.verification.busy)
                }
                Spacer()
                Button(L("Cancel")) { work.sheet = nil }.keyboardShortcut(.cancelAction)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    work.sheet = nil
                } label: { HStack(spacing: 6) { Text(L("Copy")); Text("⌘↩").opacity(0.7) } }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command).disabled(text.isEmpty)
            }
        }
        .padding(18)
        .task { await make() }
    }
}
