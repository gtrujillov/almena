//
//  LibraryTests.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import Foundation
import Testing
@testable import Almena

private func withFolder(_ check: (URL) throws -> Void) throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: folder) }
    try check(folder)
}

@Test func promptDiscoveryDoesNotRequireKnownNamesOrCycles() throws {
    try withFolder { folder in
        let store = FolderPromptStore()
        for name in ["Tarea 11.md", "Tarea 2.TXT", ".hidden.txt", "archivo.sh", "Notas.md"] {
            try "Trabajo".write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let prompts = try store.list(in: folder)
        #expect(prompts.map(\.name) == ["Notas", "Tarea 2", "Tarea 11"])
        #expect(try store.text(for: prompts[0]) == "Trabajo")
        #expect(try store.list(in: folder.appendingPathComponent("missing")).isEmpty)
    }
}

@Test func rejectsLinksEvenWhenSwappedAfterListing() throws {
    try withFolder { folder in
        let files = FileManager.default
        let library = folder.appendingPathComponent("library")
        try files.createDirectory(at: library, withIntermediateDirectories: false)
        let normal = library.appendingPathComponent("readme.md")
        let outside = folder.appendingPathComponent("other.txt")
        try Data("safe".utf8).write(to: normal)
        try Data("other".utf8).write(to: outside)
        let store = FolderPromptStore()
        let prompt = try #require(try store.list(in: library).first)
        try files.moveItem(at: normal, to: folder.appendingPathComponent("before.md"))
        try files.createSymbolicLink(at: normal, withDestinationURL: outside)
        #expect(throws: LocalTextFile.Issue.self) { try store.text(for: prompt) }
        try files.linkItem(at: outside, to: library.appendingPathComponent("hard.md"))
        #expect(try store.list(in: library).isEmpty)
        let linked = folder.appendingPathComponent("linked")
        try files.createSymbolicLink(at: linked, withDestinationURL: library)
        #expect(throws: LocalTextFile.Issue.self) { try store.list(in: linked) }
    }
}

@Test func rejectsInvalidOrOversizedText() throws {
    try withFolder { folder in
        let file = folder.appendingPathComponent("data.txt")
        for bytes in [Data([0xff]), Data([0]), Data(repeating: 65, count: 262145)] {
            try bytes.write(to: file)
            #expect(throws: LocalTextFile.Issue.self) { try FolderPromptStore().text(for: Prompt(file: file)) }
        }
        #expect(try FolderPromptStore().list(in: folder).isEmpty)
        try Data("texto\u{1b}oculto".utf8).write(to: file)
        #expect(throws: FolderPromptStore.Issue.self) { try FolderPromptStore().text(for: Prompt(file: file)) }
    }
}

@MainActor @Test func editorPreservesConcurrentChanges() throws {
    try withFolder { folder in
        let file = folder.appendingPathComponent("notes.txt")
        try Data("original".utf8).write(to: file)
        let doc = try Document(url: file)
        doc.text = "edited"
        try Data("external".utf8).write(to: file)
        #expect(throws: Document.Issue.self) { try doc.save() }
        #expect(try String(contentsOf: file, encoding: .utf8) == "external")
    }
}
