import Foundation
import SwiftUI
import Testing
@testable import Almena

private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Sources/Almena")

@Test func everyTextIsTranslatedInEveryLanguage() throws {
    var keys = Set<String>()
    let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    let pattern = try Regex(#"\bL\("((?:[^"\\]|\\.)*)""#)
    for case let file as URL in files where file.pathExtension == "swift" {
        for match in try String(contentsOf: file, encoding: .utf8).matches(of: pattern) {
            if let key = match.output[1].substring { keys.insert(String(key)) }
        }
    }
    #expect(keys.count > 150)
    let languages = try FileManager.default.contentsOfDirectory(at: sources.appendingPathComponent("Resources/Languages"),
                                                                includingPropertiesForKeys: nil)
    for language in languages where language.lastPathComponent != "en.json" {
        let table = Localizer.read(language)
        #expect(keys.subtracting(table.keys).isEmpty, "Missing in \(language.lastPathComponent)")
        #expect(Set(table.keys).subtracting(keys).isEmpty, "Unused in \(language.lastPathComponent)")
        for (key, value) in table {
            for mark in ["{0}", "{1}"] { #expect(key.contains(mark) == value.contains(mark), "\(key)") }
        }
    }
}

@Test func languageFollowsTheChoiceAndThenTheSystem() {
    let folder = sources.appendingPathComponent("Resources/Languages")
    #expect(Localizer(folder: folder, preferred: ["es-MX"], choice: nil).code == "es")
    #expect(Localizer(folder: folder, preferred: ["ko-KR"], choice: nil).code == "en")
    #expect(Localizer(folder: folder, preferred: ["es-ES"], choice: "en").code == "en")
    #expect(Localizer(folder: folder, preferred: ["es-ES"], choice: "xx").code == "es")
    // Dates speak the chosen language, not the one of the Mac.
    let friday = Date(timeIntervalSince1970: 0).addingTimeInterval(86_400)
    #expect(friday.formatted(.dateTime.weekday(.wide).locale(Localizer(folder: folder, choice: "fr").locale)) == "vendredi")
}

@MainActor @Test func shortcutsStartUniqueAndRejectConflicts() {
    #expect(Set(Command.allCases.map(\.standard)).count == Command.allCases.count)
    #expect(Command.allCases.allSatisfy { !$0.standard.reserved })
    let store = ShortcutStore(defaults: UserDefaults(suiteName: "almena.tests.\(UUID().uuidString)")!)
    #expect(store.set(Shortcut("k"), for: .review) == .used(.palette))
    #expect(store.set(Shortcut("q"), for: .review) == .reserved)
    #expect(store.set(Shortcut("g"), for: .review) == nil)
    #expect(store[.review].label == "⌘G")
    store.reset()
    #expect(store[.review] == Command.review.standard)
}

@Test func searchForgivesAbbreviationsAndAccents() throws {
    #expect(FuzzyMatch.score("sesion", in: "Cerrar sesión") != nil)
    #expect(FuzzyMatch.score("nt", in: "New terminal") != nil)
    #expect(FuzzyMatch.score("zx", in: "New terminal") == nil)
    let exact = try #require(FuzzyMatch.score("rev", in: "Review changes"))
    let loose = try #require(FuzzyMatch.score("rev", in: "Remove everything"))
    #expect(exact > loose)
}

@Test func versionsCompareByNumber() {
    #expect(UpdateChecker.isNewer("v0.10.0", than: "0.9.1"))
    #expect(!UpdateChecker.isNewer("v0.3.0", than: "0.3.0"))
    #expect(!UpdateChecker.isNewer("v0.3", than: "0.3.1"))
}
