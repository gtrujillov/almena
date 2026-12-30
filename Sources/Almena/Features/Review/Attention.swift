import Foundation

/// Why a file deserves a look before the others. Simple rules that anyone can check: no score and no model.
enum Attention: Int, Comparable {
    case secret, tests, data, automation, dependencies

    static func < (one: Attention, other: Attention) -> Bool { one.rawValue < other.rawValue }

    var title: String {
        switch self {
        case .secret: return L("May contain a password or a key")
        case .tests: return L("Removes or skips tests")
        case .data: return L("Changes the database")
        case .automation: return L("Changes permissions or automation")
        case .dependencies: return L("Changes the dependencies")
        }
    }

    init?(_ change: FileChange) {
        let path = change.path.lowercased(), name = (path as NSString).lastPathComponent
        let folders = path.split(separator: "/").dropLast().map(String.init)
        let added = change.lines.lazy.filter { $0.kind == .added }.map(\.text)
        let removed = change.lines.lazy.filter { $0.kind == .removed }.map(\.text)

        if change.kind != .deleted, Self.isPrivate(name) || added.contains(where: Self.looksSecret) { self = .secret; return }
        if Self.isTest(name, folders) {
            let fewer = removed.filter(Self.asserts).count > added.filter(Self.asserts).count
            if change.kind == .deleted || fewer || added.contains(where: Self.skips) { self = .tests; return }
        }
        if folders.contains(where: { ["migrations", "migrate"].contains($0) }) || name.hasSuffix(".sql") { self = .data; return }
        if path.hasPrefix(".github/workflows/") || name == ".gitlab-ci.yml" || name == "dockerfile" || name.hasSuffix(".entitlements")
            || name == "androidmanifest.xml" || folders.contains(".husky") { self = .automation; return }
        if Self.manifests.contains(name) { self = .dependencies; return }
        return nil
    }

    private static let manifests: Set = ["package.json", "package.swift", "podfile", "cartfile", "cargo.toml", "go.mod", "gemfile", "pyproject.toml",
                                         "requirements.txt", "pipfile", "composer.json", "build.gradle", "build.gradle.kts", "libs.versions.toml", "pom.xml", "pubspec.yaml"]

    private static func isPrivate(_ name: String) -> Bool {
        if name.hasPrefix(".env") { return ![".example", ".sample", ".template"].contains { name.hasSuffix($0) } }
        return [".pem", ".p12", ".key", ".keystore"].contains { name.hasSuffix($0) } || name == "id_rsa" || name == "id_ed25519"
    }

    private static func looksSecret(_ line: String) -> Bool {
        line.contains(#/AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|\bgh[pousr]_[A-Za-z0-9]{36}|\bsk-[A-Za-z0-9_\-]{24,}|\bxox[baprs]-[A-Za-z0-9\-]{10,}/#)
    }

    private static func isTest(_ name: String, _ folders: [String]) -> Bool {
        folders.contains { ["test", "tests", "__tests__", "spec", "specs"].contains($0) || $0.hasSuffix("tests") }
            || name.contains(".test.") || name.contains(".spec.") || name.contains("_test.") || name.contains("_spec.") || name.hasPrefix("test_")
            || (name as NSString).deletingPathExtension.hasSuffix("tests")
    }

    private static func asserts(_ line: String) -> Bool {
        let text = line.lowercased()
        return ["expect(", "assert", ".should", "#require("].contains { text.contains($0) }
    }

    private static func skips(_ line: String) -> Bool {
        ["it.skip(", "test.skip(", "describe.skip(", "xit(", "xdescribe(", "it.only(", "test.only(", "describe.only(", "XCTSkip", ".disabled(",
         "@Disabled", "@Ignore", "pytest.mark.skip", "t.Skip("].contains { line.contains($0) }
    }
}
