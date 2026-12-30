import Foundation

/// Why something deserves a look before the rest. Simple rules that anyone can check: no score and no model.
enum Attention: Int, Comparable, CaseIterable {
    case secret, checks, tests, expectations, data, automation, dependencies

    static func < (one: Attention, other: Attention) -> Bool { one.rawValue < other.rawValue }

    var title: String {
        switch self {
        case .secret: return L("May contain a password or a key")
        case .checks: return L("Changes how the project is checked")
        case .tests: return L("Removes or skips tests")
        case .expectations: return L("Changes what a test expects")
        case .data: return L("Changes the database")
        case .automation: return L("Changes permissions or automation")
        case .dependencies: return L("Changes the dependencies")
        }
    }

    /// The reasons that its name and the lines that changed are enough to know.
    static func reasons(_ change: FileChange) -> Set<Attention> {
        let path = change.path.lowercased(), name = (path as NSString).lastPathComponent
        let folders = path.split(separator: "/").dropLast().map(String.init)
        var found: Set<Attention> = []
        if change.kind != .deleted, isPrivate(name) || change.lines.contains(where: { $0.kind == .added && looksSecret($0.text) }) { found.insert(.secret) }
        if change.kind != .added, name.hasSuffix(".snap") || folders.contains("__snapshots__") { found.insert(.expectations) }
        if folders.contains(where: { ["migrations", "migrate"].contains($0) }) || name.hasSuffix(".sql") { found.insert(.data) }
        if path.hasPrefix(".github/workflows/") || name == ".gitlab-ci.yml" || name == "dockerfile" || name.hasSuffix(".entitlements")
            || name == "androidmanifest.xml" || folders.contains(".husky") { found.insert(.automation) }
        if manifests.contains(name) || locks.contains(name) { found.insert(.dependencies) }
        if rules.contains(name) || rulePrefixes.contains(where: name.hasPrefix) || name.hasSuffix(".xctestplan") || name.hasSuffix(".xcscheme") { found.insert(.checks) }
        if name == "project.pbxproj", dropsTests(change) { found.insert(.tests) }
        return found
    }

    /// A test file that is still in its folder, but that Xcode no longer builds.
    private static func dropsTests(_ change: FileChange) -> Bool {
        func files(_ kind: FileChange.Line.Kind) -> Set<String> {
            Set(change.lines.filter { $0.kind == kind }.compactMap { $0.text.firstMatch(of: #/\/\* (.+) in Sources \*\//#).map { String($0.1) } })
        }
        return files(.removed).subtracting(files(.added)).contains(where: isTest)
    }

    private static let manifests: Set = ["package.swift", "podfile", "cartfile", "cargo.toml", "go.mod", "gemfile", "pyproject.toml",
                                         "requirements.txt", "pipfile", "composer.json", "build.gradle", "build.gradle.kts", "libs.versions.toml", "pom.xml", "pubspec.yaml"]
    /// What is really installed.
    private static let locks: Set = ["package.resolved", "package-lock.json", "npm-shrinkwrap.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "bun.lockb", "deno.lock",
                                     "podfile.lock", "cartfile.resolved", "cargo.lock", "go.sum", "gemfile.lock", "poetry.lock", "uv.lock", "pipfile.lock",
                                     "composer.lock", "gradle.lockfile", "pubspec.lock", "mix.lock"]
    /// What decides how strict the tests and the rules of style are.
    private static let rules: Set = ["makefile", "justfile", "pytest.ini", "tox.ini", "setup.cfg", "conftest.py", ".coveragerc", "noxfile.py", "mypy.ini", "ruff.toml", ".ruff.toml", ".rspec",
                                     ".swiftlint.yml", "phpunit.xml", "phpunit.xml.dist", "biome.json", ".golangci.yml", ".golangci.yaml", "clippy.toml", "detekt.yml"]
    private static let rulePrefixes = ["jest.config.", "vitest.config.", "vitest.workspace.", "vitest.setup.", "jest.setup.", "playwright.config.", "cypress.config.", "karma.conf.",
                                       ".mocharc", ".eslintrc", "eslint.config.", "tsconfig."]

    private static func isPrivate(_ name: String) -> Bool {
        if name.hasPrefix(".env") { return ![".example", ".sample", ".template"].contains { name.hasSuffix($0) } }
        return [".pem", ".p12", ".key", ".keystore"].contains { name.hasSuffix($0) } || name == "id_rsa" || name == "id_ed25519"
    }

    static func looksSecret(_ line: String) -> Bool {
        line.contains(#/AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|\bgh[pousr]_[A-Za-z0-9]{36}|\bsk-[A-Za-z0-9_\-]{24,}|\bxox[baprs]-[A-Za-z0-9\-]{10,}/#)
    }

    private static let code: Set = ["swift", "m", "mm", "js", "jsx", "ts", "tsx", "mjs", "cjs", "mts", "cts", "vue", "svelte", "py", "rb", "go", "rs", "java", "kt", "kts", "scala",
                                    "groovy", "cs", "fs", "php", "dart", "ex", "exs", "c", "cc", "cpp", "cxx", "clj", "hs", "lua", "pl", "t", "jl", "r", "sh", "bats", "feature"]

    static func isTest(_ path: String) -> Bool {
        // `CheckoutTest.java` is a test and `latest.java` is not: the capital letter tells.
        let stem = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let marked = ["Test", "Spec", "TestCase"].contains { stem.hasSuffix($0) }
        let path = path.lowercased(), name = (path as NSString).lastPathComponent
        guard code.contains((name as NSString).pathExtension) else { return false }
        return marked || path.split(separator: "/").dropLast().contains { ["test", "tests", "__tests__", "spec", "specs", "androidtest"].contains($0) || $0.hasSuffix("tests") }
            || name.contains(".test.") || name.contains(".spec.") || name.contains("_test.") || name.contains("_spec.") || name.hasPrefix("test_")
            || ["test", "tests"].contains { (name as NSString).deletingPathExtension == $0 } || (name as NSString).deletingPathExtension.hasSuffix("tests")
    }
}

/// One file and one reason, with what shows it.
struct Finding: Identifiable, Equatable {
    /// What a test checked and what it checks now. Without one of them, it was removed.
    struct Detail: Equatable { var old: String; var new: String? }
    var path: String
    var kind: Attention
    var details: [Detail] = []
    var id: String { "\(path)#\(kind.rawValue)" }
}
