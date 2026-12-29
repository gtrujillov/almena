//
//  AgentCatalog.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import Foundation
import Observation

enum AgentKind: String {
    case claude, codex, other

    init(executable: URL?) {
        self = executable.flatMap { AgentKind(rawValue: $0.lastPathComponent) } ?? .other
    }
}

struct Program: Identifiable, Hashable {
    let name: String
    let executable: URL?
    var options: [String] = []
    var kind: AgentKind { AgentKind(executable: executable) }
    var id: String { executable?.path ?? "shell" }
    var symbol: String { executable == nil ? "terminal" : "command" }
    static let shell = Program(name: "Terminal", executable: nil)
}

protocol AgentStoring {
    func load() -> [String]?
    func save(_ paths: [String])
    func options() -> [String: String]
    func save(options: [String: String])
}

struct AgentPreferences: AgentStoring {
    var defaults = UserDefaults.standard
    func load() -> [String]? { defaults.stringArray(forKey: "agentPaths") }
    func save(_ paths: [String]) { defaults.set(paths, forKey: "agentPaths") }
    func options() -> [String: String] { defaults.dictionary(forKey: "agentOptions") as? [String: String] ?? [:] }
    func save(options: [String: String]) { defaults.set(options, forKey: "agentOptions") }
}

struct AgentPreset: Decodable {
    let name: String
    let executable: String

    static func bundled() -> [Self] {
        let resource = Resources.bundle.url(forResource: "Agents", withExtension: "json")
        guard let resource, let data = try? Data(contentsOf: resource) else { return [] }
        return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
    }
}

struct ExecutablePolicy {
    /// PATH from the user's own profile. It goes first, so version managers win as they do in a terminal.
    @MainActor static var profilePaths: [String] = []

    @MainActor static var searchPaths: [String] {
        let usual = [NSHomeDirectory() + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        var seen = Set<String>()
        return (profilePaths + usual).filter { $0.hasPrefix("/") && seen.insert($0).inserted }
    }

    static func checked(_ url: URL) throws -> URL {
        let target = url.resolvingSymlinksInPath()
        guard url.isFileURL, target.path.hasPrefix("/"),
              FileManager.default.isExecutableFile(atPath: target.path),
              let attributes = try? FileManager.default.attributesOfItem(atPath: target.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let owner = attributes[.ownerAccountID] as? NSNumber,
              owner.uint32Value == getuid() || owner.uint32Value == 0,
              let mode = attributes[.posixPermissions] as? NSNumber,
              mode.intValue & 0o6022 == 0 else { throw AgentIssue.invalid }
        return target
    }

    @MainActor static func installed(_ name: String) -> URL? {
        guard !name.contains("/"), !name.isEmpty else { return nil }
        return searchPaths.lazy.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
            .first { (try? checked($0)) != nil }
    }
}

enum AgentIssue: LocalizedError {
    case invalid, duplicate
    var errorDescription: String? {
        switch self {
        case .invalid: return L("Choose a trusted local program that belongs to you or the system and that other users cannot modify.")
        case .duplicate: return L("This agent is already in the list.")
        }
    }
}

@MainActor @Observable
final class AgentCatalog {
    private let store: any AgentStoring
    private let presets: [AgentPreset]
    private(set) var agents: [Program] = []
    var programs: [Program] { [.shell] + agents }

    init(store: any AgentStoring = AgentPreferences(), presets: [AgentPreset] = AgentPreset.bundled()) {
        self.store = store
        self.presets = presets
        if let paths = store.load() {
            var seen = Set<String>()
            agents = paths.filter { $0.hasPrefix("/") && seen.insert($0).inserted }.map { program(URL(fileURLWithPath: $0)) }
        } else { discover() }
    }

    var customized: Bool { store.load() != nil }

    private func program(_ url: URL) -> Program {
        let label = presets.first { $0.executable == url.lastPathComponent }?.name ?? url.lastPathComponent
        return Program(name: label, executable: url, options: AgentLaunch.split(store.options()[url.path] ?? ""))
    }

    /// Adds the known agents installed on this Mac and returns how many were new.
    @discardableResult
    func discover() -> Int {
        let found = presets.compactMap { ExecutablePolicy.installed($0.executable) }.filter { url in
            !agents.contains { $0.executable?.lastPathComponent == url.lastPathComponent }
        }
        agents += found.map(program)
        return found.count
    }

    func add(_ url: URL) throws {
        let target = try ExecutablePolicy.checked(url)
        guard !agents.contains(where: { $0.executable?.resolvingSymlinksInPath() == target }) else {
            throw AgentIssue.duplicate
        }
        agents.append(program(url))
        persist()
    }

    func remove(_ agent: Program) {
        agents.removeAll { $0.id == agent.id }
        persist()
    }

    func options(for agent: Program) -> String { store.options()[agent.id] ?? "" }

    func set(options: String, for agent: Program) {
        var all = store.options()
        all[agent.id] = options.isEmpty ? nil : options
        store.save(options: all)
        guard let index = agents.firstIndex(where: { $0.id == agent.id }) else { return }
        agents[index].options = AgentLaunch.split(options)
    }

    func persist() { store.save(agents.compactMap { $0.executable?.path }) }
}
