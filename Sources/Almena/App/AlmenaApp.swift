import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let updates = UpdateChecker()
    let workspace: Workspace

    override init() {
        Self.importEarlierSettings()
        ShellEnvironment.shared.load()
        workspace = Workspace(agents: AgentCatalog(), library: PromptLibrary(), interaction: MacWorkspaceInteraction(),
                              store: FileWorkspaceStore(), notifier: SystemNotifier())
        super.init()
        ShellEnvironment.shared.whenReady { [workspace] in
            // The profile may reveal agents that Finder does not know about.
            if !workspace.agents.customized { workspace.agents.discover() }
        }
    }

    /// The app was called Nimbo until version 0.2. Keep what the user had configured.
    private static func importEarlierSettings(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: "importedNimbo") else { return }
        defaults.set(true, forKey: "importedNimbo")
        for (key, value) in defaults.persistentDomain(forName: "local.nimbo.Nimbo") ?? [:]
        where ["agentPaths", "workspace", "typeSize", "typeface", "metaKey", "compact", "appearance"].contains(key)
            || key.hasPrefix("prompts.") {
            if defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        Task { await updates.checkDaily() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let document = workspace.editing, document.dirty,
           !workspace.interaction.confirm(L("Discard changes?"),
                                          L("{0} has unsaved changes.", document.url.lastPathComponent), action: L("Discard")) {
            return .terminateCancel
        }
        let running = workspace.sessions.filter { $0.started && !$0.ended }
        if !running.isEmpty,
           !workspace.interaction.confirm(L("Quit Almena?"),
                                          L("Running processes will stop. Sessions, notes and layout come back when you open it again."),
                                          action: L("Quit")) {
            return .terminateCancel
        }
        workspace.save()
        workspace.sessions.forEach { $0.stop() }
        try? FileManager.default.removeItem(at: EventSpool.root)
        return .terminateNow
    }
}

@main
struct AlmenaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("language") private var language = ""

    var body: some Scene {
        Window("Almena", id: "workspace") {
            Desktop(work: delegate.workspace)
                .preferredColorScheme(appearance.scheme)
                .environment(\.locale, Localizer.shared.locale)
                .frame(minWidth: 720, minHeight: 470)
        }
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .commands { WorkspaceCommands(work: delegate.workspace, updates: delegate.updates, language: language) }

        Settings {
            PreferencesView(agents: delegate.workspace.agents, updates: delegate.updates).preferredColorScheme(appearance.scheme)
        }
    }
}
