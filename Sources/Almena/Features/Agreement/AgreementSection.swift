import SwiftUI

/// What was agreed and what has been proven, for the code as it is now.
struct AgreementSection: View {
    let session: Session
    let work: Workspace
    let palette: Palette
    @State private var opened: Set<UUID> = []

    private var proof: Verification { session.verification }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(L("Done when…")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                Spacer()
                if proof.busy {
                    Button(L("Stop")) { proof.stop() }
                } else {
                    Button(L("Report")) { work.sheet = .report(session) }
                        .help("\(Command.report.title) · \(ShortcutStore.shared[.report].label)")
                }
                if !proof.busy, !proof.agreement.commands.isEmpty {
                    Button(L("Check now")) { work.check(session) }
                        .help("\(Command.check.title) · \(ShortcutStore.shared[.check].label)")
                }
            }
            .buttonStyle(.borderless).controlSize(.small).frame(height: 22)
            ForEach(proof.agreement.criteria) { row($0) }
            if session.examiner.places > 0 {
                Label(L("To look at: {0}", String(session.examiner.places)), systemImage: "eye")
                    .font(.callout.weight(.medium)).foregroundStyle(palette.tint).padding(.vertical, 4)
            }
            if proof.failures != nil, !proof.busy {
                HStack {
                    if let obstacle = session.replyObstacle { Text(obstacle).font(.callout).foregroundStyle(.secondary) }
                    Spacer()
                    Button(L("Ask the agent to fix it")) { work.sendFailures(session) }.disabled(!session.acceptsReply)
                }.padding(.top, 4)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    @ViewBuilder private func row(_ item: Criterion) -> some View {
        let state = proof.state(item), result = proof.agreement.proofs[item.id]
        let output = result?.output ?? ""
        let expanded = opened.contains(item.id)
        Button {
            if !item.runs { proof.mark(item, state != .passed) }
            else if !output.isEmpty { opened.formSymmetricDifference([item.id]) }
        } label: {
            HStack(spacing: 8) {
                icon(item, state).frame(width: 20, height: 20)
                Text(item.text).font(item.runs ? .system(.callout, design: .monospaced) : .callout)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Text(note(item, state, result)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                if item.runs, !output.isEmpty {
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.text).accessibilityValue("\(title(state)) \(note(item, state, result))")
        .help(item.runs ? "" : L("Click when you have checked it"))
        if expanded, item.runs {
            ScrollView {
                Text(verbatim: output).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            .defaultScrollAnchor(.bottom).frame(height: 150)
            .background(palette.canvas, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder private func icon(_ item: Criterion, _ state: Agreement.State) -> some View {
        if proof.running == item.id { ProgressView().controlSize(.small) }
        else {
            switch state {
            case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.added)
            case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(palette.removed)
            case .outdated: Image(systemName: "clock.arrow.circlepath").foregroundStyle(.secondary)
            case .unchecked: Image(systemName: item.runs ? "circle.dashed" : "circle").foregroundStyle(.secondary)
            }
        }
    }

    private func title(_ state: Agreement.State) -> String {
        switch state {
        case .passed: return L("Passed")
        case .failed: return L("Failed")
        case .outdated: return L("Outdated")
        case .unchecked: return L("Not checked")
        }
    }

    private func note(_ item: Criterion, _ state: Agreement.State, _ result: Proof?) -> String {
        if proof.running == item.id { return L("Checking…") }
        switch state {
        case .outdated: return L("The code has changed")
        case .unchecked: return item.runs ? "" : L("You check it")
        case .passed, .failed: 
            guard item.runs else { return "" }
            return [result?.tests?.text, "\(max(1, Int((result?.seconds ?? 0).rounded()))) s"].compactMap { $0 }.joined(separator: " · ")
        }
    }
}

/// Something to look at, even if everything passes.
struct LookBadge: View {
    let places: Int
    let palette: Palette

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "eye").font(.caption2)
            Text(verbatim: String(places)).font(.caption.weight(.medium)).monospacedDigit()
        }
        .foregroundStyle(palette.tint).fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel(L("To look at: {0}", String(places)))
        .help(L("To look at: {0}", String(places)))
    }
}

/// "2/3" next to the session. It says how many checks passed, never that the code is right.
struct ScoreBadge: View {
    let verification: Verification
    let palette: Palette

    var body: some View {
        let score = verification.score
        if verification.busy {
            ProgressView().controlSize(.mini).accessibilityLabel(L("Checking…"))
        } else {
            Text("\(score.passed)/\(score.total)").font(.caption.weight(.medium)).monospacedDigit()
                .foregroundStyle(score.failed > 0 ? palette.removed : score.passed == score.total ? palette.added : .secondary)
                .accessibilityLabel(L("{0} of {1} checks", String(score.passed), String(score.total)))
        }
    }
}
