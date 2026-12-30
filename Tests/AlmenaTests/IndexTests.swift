import CodeFacts
import Foundation
import Testing
@testable import Almena

private final class Here {}
private let helper = IndexHelper(program: Bundle(for: Here.self).bundleURL.deletingLastPathComponent().appendingPathComponent("almena-indexer"))

private func project(_ files: [String: String]) async throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("almena-index-\(UUID().uuidString)")
    for (path, text) in files {
        let file = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
    try await Git().run(["init", "-q"], in: folder)
    return folder
}

@Test func theIndexKnowsFunctionsAndTypesInEachLanguage() async throws {
    let folder = try await project([
        "Money.swift": "struct Money {\n    func format(_ value: Int) -> String { \"\" }\n}\nextension Money {\n    init() {}\n}\nprotocol Payable { func pay() }\n",
        "price.ts": "export class Cart {\n  total(): number { return 0 }\n}\nexport const formatPrice = (value: number) => `${value}`\ninterface Item { name: string }\n",
        "View.jsx": "export function Checkout() { return <p>Hi</p> }\n",
        "tax.py": "class Tax:\n    def rate(self):\n        return 1\n\ndef apply_tax(x):\n    return x\n"
    ])
    defer { try? FileManager.default.removeItem(at: folder) }
    let facts = try await helper.read(["Money.swift", "price.ts", "View.jsx", "tax.py"], in: folder)
    let names = facts.map { $0.symbols.map { "\($0.container).\($0.name):\($0.line)" } }
    #expect(names[0] == [".Money:1", "Money.format:2", "Money.init:5", ".Payable:7", "Payable.pay:7"])
    #expect(names[1] == [".Cart:1", "Cart.total:2", ".formatPrice:4", ".Item:5"])
    #expect(names[2] == [".Checkout:1"])
    #expect(names[3] == [".Tax:1", "Tax.rate:2", ".apply_tax:5"])
    #expect(facts[0].symbols[1].signature == "func format(_ value: Int) -> String")
    #expect(facts.allSatisfy { !$0.partial })
}

@Test func theIndexFollowsTheChangesAndWhatGitIgnores() async throws {
    let folder = try await project(["a.swift": "func one() {}", "secret.swift": "func hidden() {}", ".gitignore": "secret.swift"])
    defer { try? FileManager.default.removeItem(at: folder) }
    let index = CodeIndex(helper: helper)
    try await index.refresh(folder)
    var found = await index.search("one")
    #expect(found.map(\.title) == ["one"])
    found = await index.search("hidden")
    #expect(found.isEmpty)
    try Data("func second() {}\nfunc secondHand() {}".utf8).write(to: folder.appendingPathComponent("a.swift"))
    try await index.refresh(folder)
    found = await index.search("one")
    #expect(found.isEmpty)
    found = await index.search("SECOND")
    #expect(found.map(\.title) == ["second", "secondHand"])
    try FileManager.default.removeItem(at: folder.appendingPathComponent("a.swift"))
    try await index.refresh(folder)
    found = await index.search("second")
    #expect(found.isEmpty)
}

@Test func theIndexDoesNotLeaveTheProject() async throws {
    let outside = try await project(["outside.swift": "func outside() {}"])
    let folder = try await project(["ok.swift": "func ok() {}"])
    defer { [outside, folder].forEach { try? FileManager.default.removeItem(at: $0) } }
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("link.swift"), withDestinationURL: outside.appendingPathComponent("outside.swift"))
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("dir"), withDestinationURL: outside)
    #expect(mkfifo(folder.appendingPathComponent("pipe.swift").path, 0o600) == 0)
    try Data(String(repeating: "func big() {}\n", count: 100_000).utf8).write(to: folder.appendingPathComponent("huge.swift"))
    let asked = ["link.swift", "dir/outside.swift", "../\(outside.lastPathComponent)/outside.swift", outside.path + "/outside.swift", "pipe.swift", "huge.swift", "ok.swift"]
    let facts = try await helper.read(asked, in: folder)
    #expect(facts.map(\.path) == asked)
    #expect(facts.dropLast().allSatisfy { $0.symbols.isEmpty && $0.partial })
    #expect(facts.last?.symbols.map(\.name) == ["ok"])
}

/// The same limits, with ordinary programs trying to break them.
@Test func theSandboxClosesTheRest() async throws {
    let folder = try await project(["in.txt": "in"]), outside = try await project(["out.txt": "out"])
    defer { [outside, folder].forEach { try? FileManager.default.removeItem(at: $0) } }
    func attempt(_ program: String, _ arguments: [String]) throws -> Bool {
        let process = Process()
        let root = try #require(realpath(folder.path, nil))
        defer { free(root) }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.arguments = ["-D", "PROGRAM=\(program)", "-D", "ROOT=\(String(cString: root))", "-p", IndexHelper.sandbox, program] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
    #expect(try attempt("/bin/cat", [folder.path + "/in.txt"]))
    #expect(try !attempt("/bin/cat", [outside.path + "/out.txt"]))
    #expect(try !attempt("/usr/bin/touch", [folder.path + "/new.txt"]))
    #expect(try !attempt("/usr/bin/env", ["/bin/cat", folder.path + "/in.txt"]))
    #expect(try !attempt("/usr/bin/nc", ["-z", "-w", "2", "1.1.1.1", "443"]))
}

@Test func aHelperThatFailsDoesNotTakeTheAppWithIt() async throws {
    let folder = try await project(["a.swift": "func a() {}"])
    defer { try? FileManager.default.removeItem(at: folder) }
    await #expect(throws: (any Error).self) { try await IndexHelper(program: URL(fileURLWithPath: "/nowhere")).read(["a.swift"], in: folder) }
    await #expect(throws: (any Error).self) { try await IndexHelper(program: URL(fileURLWithPath: "/usr/bin/false")).read(["a.swift"], in: folder) }
}

@MainActor @Test func aFunctionOpensAtItsLine() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("almena-\(UUID().uuidString).swift")
    defer { try? FileManager.default.removeItem(at: file) }
    try Data("let a = \"ñ👋\"\r\n\nfunc go() {}\nlast".utf8).write(to: file)
    func text(_ line: Int?) throws -> String? {
        let document = try Document(url: file, line: line)
        return document.start.map { (document.text as NSString).substring(with: $0) }
    }
    #expect(try text(1) == "let a = \"ñ👋\"")
    #expect(try text(3) == "func go() {}")
    #expect(try text(4) == "last")
    #expect(try text(9) == nil)
    #expect(try text(nil) == nil)
}

@MainActor @Test func thePaletteOnlyShowsCodeWhenYouSearch() throws {
    let symbol = FileFacts.Symbol(name: "format", kind: .function, container: "Money", line: 12, end: 14, signature: "func format() -> String")
    let match = CodeMatch(file: URL(fileURLWithPath: "/p/Money.swift"), path: "Money.swift", symbol: symbol)
    let work = Workspace(agents: AgentCatalog(), library: PromptLibrary(), interaction: MacWorkspaceInteraction(),
                         defaults: try #require(UserDefaults(suiteName: "almena-\(UUID().uuidString)")))
    let items = PaletteItem.code([match], in: work)
    #expect(PaletteItem.ranked(items, query: "", recent: []).isEmpty)
    #expect(PaletteItem.ranked(items, query: "format", recent: []).map(\.title) == ["Money.format"])
}
