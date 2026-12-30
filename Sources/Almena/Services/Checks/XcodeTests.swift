import Foundation

/// Finds how to run the tests of an Xcode project, and reads from Apple's own results how many of them ran.
enum XcodeTests {
    struct Destination: Hashable, Sendable {
        var platform: String, name: String, system: String
        var argument: String {
            platform == "macOS" ? "platform=macOS" : "platform=\(platform),name=\(name)" + (system.isEmpty ? "" : ",OS=\(system)")
        }
    }

    /// The workspace or project, seen from the folder. It also looks one level down, as in `ios/App.xcworkspace`.
    static func container(in folder: URL) -> String? {
        func list(_ url: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted() }
        func pick(_ names: [String]) -> String? {
            names.first { $0.hasSuffix(".xcworkspace") } ?? names.first { $0.hasSuffix(".xcodeproj") && $0 != "Pods.xcodeproj" }
        }
        let names = list(folder)
        if let found = pick(names) { return found }
        let skipped: Set = ["Pods", "Carthage", "node_modules", "build", "DerivedData"]
        for name in names where !name.hasPrefix(".") && !name.contains(".") && !skipped.contains(name) {
            if let found = pick(list(folder.appendingPathComponent(name))) { return name + "/" + found }
        }
        return nil
    }

    private static func option(_ container: String) -> String {
        (container.hasSuffix(".xcworkspace") ? "-workspace " : "-project ") + quoted(container)
    }

    /// The schemes that Xcode shows. The one named like the project goes first.
    static func schemes(_ container: String, in folder: URL, environment: [String: String]) async throws -> [String] {
        let text = try await read("xcodebuild \(option(container)) -list -json", in: folder, environment: environment)
        return schemes(from: text, container: container)
    }

    static func schemes(from text: String, container: String) -> [String] {
        // Something may be written before the answer, such as the packages that it resolves.
        guard let start = text.firstIndex(of: "{"), let body = try? JSONSerialization.jsonObject(with: Data(text[start...].utf8)) as? [String: Any],
              let inside = (body["workspace"] ?? body["project"]) as? [String: Any] else { return [] }
        let all = inside["schemes"] as? [String] ?? []
        let name = ((container as NSString).lastPathComponent as NSString).deletingPathExtension
        return all.filter { $0 == name } + all.filter { $0 != name && !$0.hasPrefix("Pods") }
    }

    /// The whole command, so that the person can read it and change it.
    static func command(_ container: String, scheme: String, in folder: URL, environment: [String: String]) async throws -> String {
        let text = try await read("xcodebuild \(option(container)) -scheme \(quoted(scheme)) -showdestinations", in: folder, environment: environment)
        var command = "xcodebuild test \(option(container)) -scheme \(quoted(scheme))"
        if let place = destination(from: text) { command += " -destination \(quoted(place.argument))" }
        return command
    }

    /// A simulator with the latest system, and an iPhone if there is one. Without simulators, this Mac.
    static func destination(from text: String) -> Destination? {
        // The ones that cannot be used come afterwards.
        let usable = text.components(separatedBy: "Ineligible destinations").first ?? text
        var all: [Destination] = []
        for match in usable.matches(of: #/\{ (platform:[^\n]*) \}/#) {
            var values: [String: String] = [:]
            // A name may contain commas, but not a comma followed by a known key.
            for part in String(match.1).replacing(#/, (?=(arch|variant|id|OS|name|error):)/#, with: "\n").split(separator: "\n") {
                guard let colon = part.firstIndex(of: ":") else { continue }
                values[String(part[..<colon])] = String(part[part.index(after: colon)...])
            }
            guard let platform = values["platform"], values["error"] == nil, values["variant"] == nil,
                  platform == "macOS" || platform.hasSuffix("Simulator"), values["id"]?.contains("placeholder") != true else { continue }
            all.append(Destination(platform: platform, name: values["name"] ?? "", system: values["OS"] ?? ""))
        }
        func newer(_ one: String, _ other: String) -> Bool { one.compare(other, options: .numeric) == .orderedDescending }
        let phones = all.filter { $0.platform == "iOS Simulator" }
        let simulators = phones.isEmpty ? all.filter { $0.platform != "macOS" } : phones
        guard let system = simulators.map(\.system).max(by: { newer($1, $0) }) else { return all.first }
        let latest = simulators.filter { $0.system == system }
        // The plain model of the newest generation.
        let plain = latest.filter { $0.name.contains(#/^iPhone \d+$/#) }.max { newer($1.name, $0.name) }
        return plain ?? latest.first { $0.name.hasPrefix("iPhone") } ?? latest.first
    }

    // MARK: Results

    /// The same command, asking Xcode to leave its results in `folder`. Without tests in it, nothing changes.
    static func recording(_ command: String, in folder: URL) -> (command: String, results: [URL]) {
        var result = "", results: [URL] = []
        for part in parts(of: command) {
            let words = part.text.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let place = words.firstIndex(where: { $0 == "xcodebuild" || $0.hasSuffix("/xcodebuild") }),
                  words[place...].contains(where: { ["test", "test-without-building"].contains($0) }),
                  !words.contains("-resultBundlePath"), let name = part.text.firstRange(of: "xcodebuild") else {
                result += part.text + part.mark
                continue
            }
            let file = folder.appendingPathComponent("\(results.count + 1).xcresult")
            results.append(file)
            result += part.text[..<name.upperBound] + " -resultBundlePath " + quoted(file.path) + part.text[name.upperBound...] + part.mark
        }
        return (result, results)
    }

    /// Splits by `&&`, `;`, `|` and new lines that are not inside quotes.
    private static func parts(of command: String) -> [(text: String, mark: String)] {
        var all: [(String, String)] = [], text = "", quote: Character?, escaped = false
        for letter in command {
            if escaped { escaped = false; text.append(letter); continue }
            if letter == "\\", quote != "'" { escaped = true; text.append(letter); continue }
            if let open = quote { if letter == open { quote = nil } } else if letter == "'" || letter == "\"" { quote = letter }
            if quote == nil, "&;|\n".contains(letter) { all.append((text, String(letter))); text = "" } else { text.append(letter) }
        }
        return all + [(text, "")]
    }

    struct Summary: Equatable, Sendable {
        var count: TestCount
        var failures: [String]
    }

    static func summary(from data: Data) -> Summary? {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let passed = body["passedTests"] as? Int, let failed = body["failedTests"] as? Int else { return nil }
        // A failure that was expected ran and did what it had to.
        let count = TestCount(passed: passed + (body["expectedFailures"] as? Int ?? 0), failed: failed, skipped: body["skippedTests"] as? Int ?? 0)
        let failures = (body["testFailures"] as? [[String: Any]] ?? []).map { item in
            [item["testIdentifierString"] as? String ?? item["testName"] as? String, item["failureText"] as? String].compactMap { $0 }.joined(separator: ": ")
        }
        return Summary(count: count, failures: failures)
    }

    static func quoted(_ text: String) -> String {
        text.contains(#/[^A-Za-z0-9_\-.\/]/#) ? "'" + text.replacing("'", with: "'\\''") + "'" : text
    }

    private static func read(_ command: String, in folder: URL, environment: [String: String]) async throws -> String {
        let result = await CheckRunner(limit: 180, kept: 400_000).run(command, in: folder, environment: environment)
        try Task.checkCancellation()
        guard result.passed else { throw Git.Failure(message: String(result.output.suffix(400))) }
        return result.output
    }
}

/// How many tests ran. A command may finish well without running any.
struct TestCount: Codable, Equatable, Sendable {
    var passed = 0, failed = 0, skipped = 0
    var ran: Int { passed + failed }

    static func + (one: TestCount, other: TestCount) -> TestCount {
        TestCount(passed: one.passed + other.passed, failed: one.failed + other.failed, skipped: one.skipped + other.skipped)
    }

    var text: String {
        var parts = [L("Passed: {0}", String(passed))]
        if failed > 0 { parts.append(L("Failed: {0}", String(failed))) }
        if skipped > 0 { parts.append(L("Skipped: {0}", String(skipped))) }
        return parts.joined(separator: " · ")
    }
}
