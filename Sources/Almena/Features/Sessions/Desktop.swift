import SwiftUI

struct Desktop: View {
    @Bindable var work: Workspace
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage("theme") private var theme = Theme.almena
    @AppStorage("typeSize") private var size = 14
    @AppStorage("typeface") private var typeface = Typeface.system
    @AppStorage("sidebarMode") private var sidebar = SidebarMode.automatic
    @AppStorage("metaKey") private var metaKey = false
    @AppStorage("compact") private var compact = false
    @AppStorage("welcomed") private var welcomed = false
    @AppStorage("filesWidth") private var filesWidth = Double(WorkspaceLayout.filesWidth)
    @AppStorage("sidebarWidth") private var sidebarWidth = Double(WorkspaceLayout.sidebarWidth)
    @AppStorage("reviewWidth") private var reviewWidth = Double(WorkspaceLayout.reviewWidth)
    private static let terminal = 380.0, sidebarLimits = 180.0...420.0, filesLimits = 180.0...600.0

    private var palette: Palette { theme.palette(scheme) }
    private var style: TerminalStyle {
        TerminalStyle(palette: palette, typeface: typeface, size: size, metaKey: metaKey)
    }

    /// What is left without the review and the files themselves.
    private func room(in width: CGFloat) -> Double { width - (work.reviewing ? PanelDivider.fit(reviewWidth, reviewLimits(in: width)) : 0) }
    private func reviewLimits(in width: CGFloat) -> ClosedRange<Double> { PanelDivider.limits(min(320, width * 0.5), width * 0.7) }

    var body: some View {
        GeometryReader { proxy in
            let sheet = WorkspaceLayout.sheetSize(in: proxy.size)
            HStack(spacing: 0) {
                if work.showsSidebar(sidebar) {
                    SessionList(work: work, palette: palette)
                        .frame(width: PanelDivider.fit(sidebarWidth, Self.sidebarLimits))
                        .background(palette.sidebar)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    PanelDivider(size: $sidebarWidth, usual: WorkspaceLayout.sidebarWidth, limits: Self.sidebarLimits)
                }
                if work.showsFiles, let session = work.current {
                    FilesPanel(files: work.files(of: session), session: session, work: work, palette: palette, knowledge: work.knowledge(of: session))
                        .id(session.id)
                        .frame(width: filesWidth).background(palette.sidebar)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    PanelDivider(size: $filesWidth, usual: WorkspaceLayout.filesWidth, limits: Self.filesLimits)
                }
                ZStack {
                    if work.sessions.isEmpty { EmptyDesk(work: work, palette: palette) }
                    PaneArea(work: work, style: style, compact: compact)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.canvas)
                if work.reviewing, let session = work.current {
                    PanelDivider(size: $reviewWidth, usual: WorkspaceLayout.reviewWidth, limits: reviewLimits(in: proxy.size.width), side: .right)
                    ReviewPanel(session: session, work: work, style: style)
                        .id(session.id)
                        .frame(width: PanelDivider.fit(reviewWidth, reviewLimits(in: proxy.size.width)))
                        .background(palette.sidebar)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(still ? nil : .snappy(duration: 0.2), value: work.showsSidebar(sidebar))
            .animation(still ? nil : .snappy(duration: 0.2), value: work.reviewing)
            .animation(still ? nil : .snappy(duration: 0.2), value: work.showsFiles)
            // Dragging a line must not make another panel disappear under the pointer, so only the window decides.
            .onChange(of: "\(proxy.size.width) \(work.reviewing) \(size) \(compact)", initial: true) {
                let room = room(in: proxy.size.width)
                work.filesFit = room >= filesWidth + Self.terminal
                work.filesLeaveRoom = room >= filesWidth + Self.terminal + sidebarWidth
                work.sidebarFits = style.fitsSidebar(in: proxy.size.width, compact: compact, sidebar: sidebarWidth)
            }
            .toolbar { WorkspaceToolbar(work: work, palette: palette, narrow: proxy.size.width < 900) }
            .toolbarBackground(palette.canvas, for: .windowToolbar)
            .sheet(item: $work.sheet, onDismiss: work.finishSheet) { item in
                content(item, size: sheet, editor: WorkspaceLayout.editorSize(in: proxy.size))
                    .background(palette.canvas).tint(palette.tint)
                    .environment(\.locale, Localizer.shared.locale)
            }
        }
        .overlay {
            if work.touring {
                TourView(work: work, tour: Tour()) {
                    welcomed = true
                    work.touring = false
                    work.focusCurrent()
                }
            }
        }
        .toolbar(work.touring ? .hidden : .automatic, for: .windowToolbar)
        .tint(palette.tint)
        .onAppear {
            work.library.load(for: work.folder)
            if !welcomed { work.touring = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            work.library.load(for: work.folder)
            work.seeCurrent()
        }
        .alert("Almena", isPresented: Binding(get: { work.error != nil }, set: { if !$0 { work.error = nil } })) {
            Button(L("OK")) { work.error = nil }
        } message: { Text(work.error ?? "") }
    }

    @ViewBuilder private func content(_ item: Workspace.Sheet, size: CGSize, editor: CGSize) -> some View {
        switch item {
        case .palette:
            CommandPalette(work: work, palette: palette).frame(width: min(600, size.width), height: min(460, size.height))
        case .inbox:
            InboxView(work: work, style: style).frame(width: size.width, height: min(520, size.height))
        case .task(let draft):
            TaskComposer(work: work, draft: draft, style: style).frame(width: min(660, size.width))
        case .shortcuts:
            ShortcutSheet().frame(width: min(700, size.width), height: size.height)
        case .project(let folder):
            ProjectDetails(folder: folder, work: work)
        case .details(let session):
            SessionDetails(session: session, save: work.save)
        case .report(let session):
            ReportView(session: session, work: work, style: style).frame(width: min(640, size.width), height: min(460, size.height))
        case .editor(let document):
            Editor(document: document, style: style, past: work.explanations(of: document.url)).frame(width: editor.width, height: editor.height)
        }
    }
}

private struct EmptyDesk: View {
    let work: Workspace
    let palette: Palette

    var body: some View {
        VStack(spacing: 20) {
            AlmenaMark(color: palette.tint).frame(width: 72, height: 72)
            Text(L("What are we working on?")).font(.title.weight(.semibold))
            VStack(spacing: 4) {
                ForEach([Command.newTask, .openFolder, .newTerminal, .palette]) { command in
                    Button { work.perform(command) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: command.symbol).frame(width: 20).foregroundStyle(.tint)
                            Text(command.title)
                            Spacer()
                            ShortcutHint(ShortcutStore.shared[command].label)
                        }
                        .padding(.horizontal, 12).frame(width: 300, height: 36).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        .zIndex(1)
    }
}
