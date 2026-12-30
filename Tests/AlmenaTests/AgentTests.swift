//
//  AgentTests.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import Foundation
import Testing
@testable import Almena

private final class MemoryAgentStore: AgentStoring {
    var paths: [String]?
    func load() -> [String]? { paths }
    func save(_ paths: [String]) { self.paths = paths }
    private var values: [String: String] = [:]
    func options() -> [String: String] { values }
    func save(options: [String: String]) { values = options }
}

@MainActor @Test func agentsAreConfigurableWithoutLaunchingCommands() throws {
    let store = MemoryAgentStore()
    let catalog = AgentCatalog(store: store, presets: [])
    let tool = URL(fileURLWithPath: "/usr/bin/true")
    #expect(catalog.programs == [.shell])
    try catalog.add(tool)
    #expect(catalog.agents.first?.executable == tool)
    #expect(throws: AgentIssue.self) { try catalog.add(tool) }
    let reloaded = AgentCatalog(store: store, presets: [])
    let saved = try #require(reloaded.agents.first)
    reloaded.remove(saved)
    #expect(AgentCatalog(store: store, presets: []).programs == [.shell])
}

@MainActor @Test func directoryAndRelativeCommandsAreNotAgents() {
    #expect(throws: AgentIssue.self) { try ExecutablePolicy.checked(URL(fileURLWithPath: "/bin")) }
    #expect(ExecutablePolicy.installed("../bin/example") == nil)
    #expect(ExecutablePolicy.installed("") == nil)
}

@MainActor @Test func onlyWebLinksWithoutCredentialsAreEligible() {
    #expect(TerminalPolicy.webLink("https://example.org/a")?.host == "example.org")
    #expect(TerminalPolicy.webLink("http://localhost:3000")?.port == 3000)
    for rejected in ["file:///tmp/other", "custom://open", "https://user@example.org", "../document", "https://"] {
        #expect(TerminalPolicy.webLink(rejected) == nil)
    }
}

/// Without both, macOS denies the microphone to the agents and says nothing.
@Test func theAppMayAskForTheMicrophone() throws {
    let packaging = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Packaging").standardizedFileURL
    func plist(_ name: String) throws -> [String: Any] {
        try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: packaging.appendingPathComponent(name)), format: nil) as? [String: Any])
    }
    let info = try plist("Info.plist")
    let texts = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: packaging.appendingPathComponent("Microphone.json")))
    #expect(try plist("Almena.entitlements").keys.sorted() == ["com.apple.security.device.audio-input"])
    #expect(info["NSMicrophoneUsageDescription"] as? String == texts["en"])
    #expect(Set(texts.keys) == Set(try #require(info["CFBundleLocalizations"] as? [String])))
}
