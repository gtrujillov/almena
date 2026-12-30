import Foundation

/// Apps opened from Finder miss what the user's profile exports: nvm, Homebrew, API keys.
/// Ask the login shell once and give agents that same environment.
@MainActor
final class ShellEnvironment {
    static let shared = ShellEnvironment()
    private(set) var values: [String: String]?
    private var waiting: [() -> Void] = []

    nonisolated static var shell: String {
        guard let entry = getpwuid(getuid()), let raw = entry.pointee.pw_shell else { return "/bin/zsh" }
        let path = String(cString: raw)
        return FileManager.default.isExecutableFile(atPath: path) ? path : "/bin/zsh"
    }

    func load(_ known: [String: String]? = nil) {
        Task {
            let found: [String: String]
            if let known { found = known } else { found = await Task.detached(priority: .userInitiated) { Self.capture() }.value }
            values = found
            ExecutablePolicy.profilePaths = (found["PATH"] ?? "").split(separator: ":").map(String.init)
            let ready = waiting
            waiting = []
            ready.forEach { $0() }
        }
    }

    func whenReady(_ action: @escaping () -> Void) {
        if values == nil { waiting.append(action) } else { action() }
    }

    func forAgents(adding extra: [String: String]) -> [String] {
        Self.merged(values ?? [:], paths: ExecutablePolicy.searchPaths, extra: extra)
    }

    func forChecks() async -> [String: String] {
        await withCheckedContinuation { ready in whenReady { ready.resume() } }
        let pairs = forAgents(adding: [:]).compactMap { entry in
            entry.firstIndex(of: "=").map { (String(entry[..<$0]), String(entry[entry.index(after: $0)...])) }
        }
        return Dictionary(pairs) { _, last in last }
    }

    nonisolated static func merged(_ base: [String: String], paths: [String], extra: [String: String]) -> [String] {
        var result = base
        for name in ["PWD", "OLDPWD", "SHLVL", "_", "TERM_SESSION_ID", "CLAUDECODE"] { result[name] = nil }
        result["TERM"] = "xterm-256color"
        result["COLORTERM"] = "truecolor"
        result["TERM_PROGRAM"] = "Almena"
        result["HOME"] = result["HOME"] ?? NSHomeDirectory()
        result["USER"] = result["USER"] ?? NSUserName()
        result["LANG"] = result["LANG"] ?? "en_US.UTF-8"
        result["SHELL"] = result["SHELL"] ?? shell
        result["PATH"] = (paths + ["/usr/sbin", "/sbin"]).joined(separator: ":")
        result.merge(extra) { _, new in new }
        return result.map { "\($0.key)=\($0.value)" }.sorted()
    }

    nonisolated static func parse(_ data: Data, marker: String) -> [String: String] {
        guard let start = data.range(of: Data((marker + "\0").utf8)) else { return [:] }
        var result: [String: String] = [:]
        for entry in data[start.upperBound...].split(separator: 0) {
            let text = String(decoding: entry, as: UTF8.self)
            guard let equals = text.firstIndex(of: "="), equals != text.startIndex else { continue }
            result[String(text[..<equals])] = String(text[text.index(after: equals)...])
        }
        return result
    }

    nonisolated private static func capture() -> [String: String] {
        let marker = "ALMENA_\(UUID().uuidString)"
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-ilc", "printf '\(marker)\\0'; /usr/bin/env -0"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let fallback = ProcessInfo.processInfo.environment
        do { try process.run() } catch { return fallback }
        // A profile that waits for input must not hold the app.
        let pid = process.processIdentifier
        let limit = DispatchWorkItem { if process.isRunning { kill(pid, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 6, execute: limit)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        limit.cancel()
        let found = parse(data, marker: marker)
        return found["PATH"] == nil ? fallback : found
    }
}
