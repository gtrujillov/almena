//
//  PromptLibrary.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import AppKit
import Observation

@MainActor @Observable
final class PromptLibrary {
    private let store: any PromptStore
    private let defaults: UserDefaults
    private var project: URL?
    private var loadTask: Task<Void, Never>?
    private(set) var prompts: [Prompt] = []
    private(set) var issue: String?

    init(store: any PromptStore = FolderPromptStore(), defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
    }

    func directory(for project: URL) -> URL {
        defaults.url(forKey: "prompts.\(project.path)") ?? project.appendingPathComponent("launch")
    }

    func load(for folder: URL) {
        loadTask?.cancel()
        if project != folder { prompts = [] }
        project = folder
        issue = nil
        let directory = directory(for: folder)
        loadTask = Task { [weak self, store] in
            let scan = Task.detached(priority: .utility) { try store.list(in: directory) }
            let result = await withTaskCancellationHandler { await scan.result } onCancel: { scan.cancel() }
            guard !Task.isCancelled, let self else { return }
            switch result {
            case .success(let files): self.prompts = files
            case .failure(let error):
                self.prompts = []
                self.issue = error.localizedDescription
            }
        }
    }

    func chooseDirectory(for project: URL) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = project
        panel.prompt = L("Use for prompts")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaults.set(url.resolvingSymlinksInPath(), forKey: "prompts.\(project.path)")
        load(for: project)
    }

    func text(for prompt: Prompt) throws -> String { try store.text(for: prompt) }
}
