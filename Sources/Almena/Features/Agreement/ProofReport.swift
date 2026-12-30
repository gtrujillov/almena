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
    var findings: [Finding] = []
    var examined = Examiner.State.pending
    var skipsEarlierWork = false

    @MainActor static func make(for session: Session) async -> ProofReport {
        let proof = session.verification
        async let review: Void = session.examine()
        await proof.refresh()
        await review
        let code = await Git().code(in: session.folder, version: proof.version)
        return ProofReport(agreement: proof.agreement, version: proof.version, code: code,
                           findings: session.examiner.findings, examined: session.examiner.state,
                           skipsEarlierWork: session.examiner.skipsEarlierWork)
    }

    var markdown: String {
        let score = agreement.score(version: version)
        var lines = ["## " + L("Checks"), "", "**\(L("{0} of {1} checks", String(score.passed), String(score.total)))**"]
        let places = Set(findings.map(\.path)).count
        if places > 0 { lines[2] += " · **\(L("To look at: {0}", String(places)))**" }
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
        func time(_ item: Criterion) -> String {
            let proof = agreement.proofs[item.id]
            return [proof?.tests?.text, "\(max(1, Int((proof?.seconds ?? 0).rounded()))) s"].compactMap { $0 }.joined(separator: " · ")
        }
        lines += look
        section(L("Failed"), items(.failed)) { $0.runs ? time($0) : "" }
        section(L("Passed when run"), items(.passed, runs: true), time)
        section(L("Checked by a person"), items(.passed, runs: false)) { _ in "" }
        section(L("Not checked"), items(.outdated) + items(.unchecked)) { item in
            agreement.state(item, version: version) == .outdated ? L("The code has changed") : ""
        }
        lines += ["", L("Run on a Mac with {0}. It covers only these checks.", "[Almena](\(Self.site))")]
        return lines.joined(separator: "\n") + "\n"
    }

    /// What makes the result less trustworthy. If it could not be looked at, it says so.
    private var look: [String] {
        var lines = ["", "### " + L("To look at")]
        if case .done = examined {} else { return lines + ["- " + L("The changes could not be reviewed.")] }
        if examined == .done(partial: true) { lines.append("- " + L("Part of the changes could not be reviewed.")) }
        let files = Dictionary(grouping: findings, by: \.path)
        var paths: [String] = []
        for item in findings where !paths.contains(item.path) { paths.append(item.path) }
        for path in paths.prefix(Self.most) {
            let items = files[path] ?? []
            lines.append("- \(Self.quoted(Self.line(path))) · " + items.map(\.kind.title).joined(separator: " · "))
            // A file with a possible key is only named.
            guard !items.contains(where: { $0.kind == .secret }) else { continue }
            let details = items.flatMap(\.details).filter { !Attention.looksSecret($0.old + ($0.new ?? "")) }
            for detail in details.prefix(5) {
                let old = Self.quoted(Self.line(detail.old))
                lines.append("  - " + (detail.new.map { L("Before: {0} Now: {1}", old, Self.quoted(Self.line($0))) } ?? L("No longer there: {0}", old)))
            }
            if details.count > 5 { lines.append("  - " + L("{0} more", String(details.count - 5))) }
        }
        if paths.count > Self.most { lines.append("- " + L("{0} more", String(paths.count - Self.most))) }
        if paths.isEmpty, examined == .done(partial: false) { lines.append("- " + L("Our rules found nothing in what changed since the task began.")) }
        if skipsEarlierWork { lines.append("- " + L("There were changes without a commit before the task began. They are not reviewed here.")) }
        return lines
    }
    private static let most = 20

    /// In one line, and not too long.
    private static func line(_ text: String) -> String {
        let text = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return text.count > 160 ? text.prefix(159) + "…" : text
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
            TextEditor(text: $text).overlay { if made == nil { ProgressView().controlSize(.small) } }.font(style.font(-1)).scrollContentBackground(.hidden).padding(10)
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
