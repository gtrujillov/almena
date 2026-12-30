import AppKit

@MainActor
protocol WorkspaceInteraction {
    func selectFolder(startingAt folder: URL) -> URL?
    func selectDocument(startingAt folder: URL) -> URL?
    func confirm(_ title: String, _ detail: String, action: String) -> Bool
    /// For what may be dangerous: Return does not accept it.
    func warn(_ title: String, _ detail: String, action: String) -> Bool
}

extension WorkspaceInteraction {
    func warn(_ title: String, _ detail: String, action: String) -> Bool { confirm(title, detail, action: action) }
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

    func warn(_ title: String, _ detail: String, action: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: L("Cancel"))
        alert.addButton(withTitle: action)
        return alert.runModal() == .alertSecondButtonReturn
    }
}
