import AppKit

@MainActor
protocol WorkspaceInteraction {
    func selectFolder(startingAt folder: URL) -> URL?
    func selectDocument(startingAt folder: URL) -> URL?
    func confirm(_ title: String, _ detail: String, action: String) -> Bool
}

@MainActor
struct MacWorkspaceInteraction: WorkspaceInteraction {
    func selectFolder(startingAt folder: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        return panel.runModal() == .OK ? panel.url?.resolvingSymlinksInPath() : nil
    }

    func selectDocument(startingAt folder: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.resolvesAliases = false
        panel.directoryURL = folder
        return panel.runModal() == .OK ? panel.url : nil
    }

    func confirm(_ title: String, _ detail: String, action: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: L("Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }
}
