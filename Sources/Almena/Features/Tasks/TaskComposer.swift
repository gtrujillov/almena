import SwiftUI

struct TaskComposer: View {
    let work: Workspace
    @State var draft: TaskDraft
    let style: TerminalStyle
    @State private var working = false
    @State private var issue: String?
    @State private var repository = false
    @State private var included: [String] = []
    @State private var job: Task<Void, Never>?
    @FocusState private var writing: Bool

    private func launch() {
        guard !working else { return }
        working = true
        issue = nil
        work.remember(agent: draft.program)
        job = Task {
            do {
                try await work.start(draft)
                work.sheet = nil
            } catch is CancellationError {} catch { issue = error.localizedDescription }
            working = false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeading(title: L("New task"), symbol: Command.newTask.symbol, detail: work.projectName(draft.folder))
            Divider()
            ZStack(alignment: .topLeading) {
                if draft.prompt.isEmpty {
                    Text(L("What should the agent do?")).foregroundStyle(.secondary)
                        .padding(.leading, 5).accessibilityHidden(true)
                }
                TextEditor(text: $draft.prompt)
                    .scrollContentBackground(.hidden).focused($writing)
                    .accessibilityLabel(L("What should the agent do?"))
            }
            .font(.system(size: 15)).lineSpacing(3).frame(height: 150).padding(18)
            Divider()
            AgreementEditor(criteria: $draft.criteria, pending: $draft.pendingCriterion, folder: draft.folder)
                .padding(.horizontal, 18).padding(.vertical, 13)
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Picker(L("Agent"), selection: $draft.program) {
                        ForEach(work.agents.agents) { Text($0.name).tag($0) }
                    }.fixedSize()
                    if !work.library.prompts.isEmpty {
                        Menu(L("Use a prompt")) {
                            ForEach(work.library.prompts) { prompt in
                                Button(prompt.name) {
                                    do { draft.prompt = try work.library.text(for: prompt) } catch { issue = error.localizedDescription }
                                }
                            }
                        }.fixedSize()
                    }
                    Spacer()
                    TextField(draft.title, text: $draft.name).textFieldStyle(.roundedBorder).frame(width: 190)
                        .accessibilityLabel(L("Session name"))
                }
                Toggle(isOn: $draft.separate) {
                    Text(L("Work in a separate copy"))
                    Text(repository ? L("Creates a branch and a Git worktree, so several agents do not step on each other.")
                                    : L("Available in Git repositories."))
                }.disabled(!repository)
                if draft.separate {
                    VStack(alignment: .leading, spacing: 5) {
                        TextField(L("Command that prepares it, such as npm install"), text: $draft.setup)
                            .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
                            .accessibilityLabel(L("Command that prepares it, such as npm install"))
                        Text(included.isEmpty ? L("To take files that Git ignores, such as .env, list them in a .worktreeinclude file.")
                                              : L("It also takes: {0}", included.prefix(4).joined(separator: ", ") + (included.count > 4 ? "…" : "")))
                            .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }.padding(.leading, 20)
                }
                if let issue {
                    Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(style.palette.removed)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    if draft.program.kind == .other && !draft.prompt.isEmpty {
                        Text(L("This agent opens first. Then insert the prompt from the toolbar.")).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: launch) {
                        HStack(spacing: 6) {
                            if working { ProgressView().controlSize(.small) }
                            Text(working && draft.separate ? L("Preparing…") : L("Start"))
                            Text("⌘↩").opacity(0.7)
                        }
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut(.return, modifiers: .command).disabled(working)
                }
            }.padding(18)
        }
        .onAppear { writing = true }
        .task {
            let root = await Git().root(of: draft.folder)
            repository = root != nil
            if let root { included = await Git().included(in: root) }
        }
        // Closing the sheet stops the preparation.
        .onDisappear { job?.cancel() }
    }
}
