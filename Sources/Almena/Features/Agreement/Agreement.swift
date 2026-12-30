import Foundation

/// One line of what "done" means: a command that Almena runs, or a sentence that a person checks.
struct Criterion: Codable, Hashable, Identifiable {
    var id = UUID()
    var text: String
    var runs: Bool

    init(_ text: String, runs: Bool? = nil) {
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.runs = runs ?? Self.looksLikeCommand(self.text)
    }

    /// Only proposes. The kind is visible before starting and one click changes it.
    static func looksLikeCommand(_ text: String) -> Bool {
        let words = text.split(separator: " ").map(String.init)
        guard let first = words.first else { return false }
        if first.hasPrefix("./") || first.contains("=") { return true }
        // These are also ordinary words: "make sure it works", "go back to the list".
        if ["make", "go", "just", "swift", "node"].contains(first) {
            return words.count == 2 || words.dropFirst().contains { $0.hasPrefix("-") || $0.contains("/") || $0.contains(".") }
        }
        return ["npm", "npx", "pnpm", "yarn", "bun", "deno", "cargo", "pytest", "python", "python3", "uv", "ruff", "mypy", "tox",
                "xcodebuild", "gradle", "mvn", "bundle", "rake", "rspec", "rails", "composer", "phpunit", "dotnet", "mix",
                "flutter", "dart", "eslint", "tsc", "vitest", "jest", "playwright", "docker", "bazel", "zig", "git"].contains(first)
    }
}

/// What happened when a criterion was checked, and with which code.
struct Proof: Codable, Equatable {
    var passed: Bool
    /// Identifies the content of the code. Any other content makes this proof outdated.
    var version: String
    var date = Date.now
    var seconds = 0.0
    /// Last lines of the command.
    var output = ""
    var tests: TestCount?
}

struct Agreement: Codable, Equatable {
    static let limit = 3
    enum State: Equatable { case unchecked, outdated, passed, failed }
    struct Score: Equatable { let passed: Int, failed: Int, total: Int }

    var criteria: [Criterion] = []
    private(set) var proofs: [UUID: Proof] = [:]
    var isEmpty: Bool { criteria.isEmpty }
    var commands: [Criterion] { criteria.filter(\.runs) }

    init(_ criteria: [Criterion] = []) { self.criteria = criteria }

    func state(_ criterion: Criterion, version: String?) -> State {
        guard let proof = proofs[criterion.id] else { return .unchecked }
        guard proof.version == version else { return .outdated }
        return proof.passed ? .passed : .failed
    }

    func score(version: String?) -> Score {
        let states = criteria.map { state($0, version: version) }
        return Score(passed: states.count { $0 == .passed }, failed: states.count { $0 == .failed }, total: states.count)
    }

    mutating func record(_ proof: Proof?, for criterion: Criterion) {
        // It may have been edited or removed while its command was running.
        guard criteria.contains(criterion) else { return }
        proofs[criterion.id] = proof
    }

    mutating func replace(_ next: [Criterion]) {
        let same = Set(criteria).intersection(next).map(\.id)
        proofs = proofs.filter { same.contains($0.key) }
        criteria = next
    }

    /// Added to the request, so the agent works towards the same thing that will be checked.
    static func request(_ prompt: String, criteria: [Criterion]) -> String {
        guard !prompt.isEmpty, !criteria.isEmpty else { return prompt }
        let lines = criteria.map { "- " + ($0.runs ? L("`{0}` finishes without errors", $0.text) : $0.text) }
        return ([prompt, "", L("It is done when:")] + lines).joined(separator: "\n")
    }

    /// What the agent receives when its commands fail.
    func failures(version: String?) -> String? {
        let failed = criteria.filter { $0.runs && state($0, version: version) == .failed }
        guard !failed.isEmpty else { return nil }
        return ([L("These checks do not pass yet. Fix the cause without weakening the checks:")] + failed.map { item in
            let output = String((proofs[item.id]?.output ?? "").suffix(4000))
            return "\n`\(item.text)`\n" + output
        }).joined(separator: "\n")
    }
}
