import Foundation
import Testing
@testable import Almena

private func report(_ used: Double, _ renews: Date) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["context_window": ["used_percentage": 43], "rate_limits": [
        "five_hour": ["used_percentage": used, "resets_at": renews.timeIntervalSince1970], "seven_day": ["used_percentage": 31, "resets_at": renews.timeIntervalSince1970 + 9_000]
    ]])
}

@Test func reportsOfThePlanAreRead() throws {
    let soon = Date(timeIntervalSince1970: (Date.now.timeIntervalSince1970 + 600).rounded())
    let limits = try #require(UsageLimits(try report(100, soon)))
    #expect(limits.short?.used == 100 && limits.week?.used == 31 && limits.context == 43)
    #expect(limits.renewal() == soon && limits.renewal(after: soon.addingTimeInterval(1)) == nil)
    #expect(UsageLimits(try report(40, soon))?.renewal() == nil)
    #expect(UsageLimits(Data(#"{"hook_event_name":"Stop"}"#.utf8)) == nil)
    // Without a plan there are no limits, but there is a context.
    #expect(UsageLimits(Data(#"{"context_window":{"used_percentage":null}}"#.utf8)) == UsageLimits())
}

@Test func theHourOfCodexIsUnderstood() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Madrid"))
    let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 23, minute: 10)))
    func hour(_ text: String) -> DateComponents? {
        UsageLimits.renewal(in: text, after: now, calendar: calendar).map { calendar.dateComponents([.day, .hour, .minute], from: $0) }
    }
    #expect(hour("or try again at 11:34 PM.") == DateComponents(day: 29, hour: 23, minute: 34))
    #expect(hour("try again at 12:05 AM") == DateComponents(day: 30, hour: 0, minute: 5))
    #expect(hour("try again at Jan 3rd, 2027 6:34 PM") == nil && hour("try again later") == nil)
}

/// The status line of the user receives the same and shows the same.
@Test func theStatusLineOfTheUserKeepsWorking() throws {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let settings = folder.appendingPathComponent("home/settings.json")
    try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("events"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    #expect(UsageLimits.statusLine(home: settings.deletingLastPathComponent()) == nil)
    try Data(#"{"statusLine":{"type":"command","command":"tr a-z A-Z # mine","padding":2}}"#.utf8).write(to: settings)
    let own = try #require(UsageLimits.statusLine(home: settings.deletingLastPathComponent()))
    let line = UsageLimits.setting(own: own)
    #expect(line["padding"] as? Int == 2)

    func run(_ command: String) throws -> String {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.environment = ["ALMENA_EVENTS": folder.appendingPathComponent("events").path, "PATH": "/usr/bin:/bin"]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(Data(#"{"a":"50% \n"}"#.utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
    #expect(try run(try #require(line["command"] as? String)) == #"{"A":"50% \N"}"#)
    #expect(try run(UsageLimits.command(own: nil)).isEmpty)
    let events = try FileManager.default.contentsOfDirectory(at: folder.appendingPathComponent("events"), includingPropertiesForKeys: nil)
    #expect(events.count == 2 && events.allSatisfy { $0.lastPathComponent.hasPrefix("s") })
    #expect(try events.allSatisfy { try String(contentsOf: $0, encoding: .utf8) == #"{"a":"50% \n"}"# })
}

@Test func optionsAreNotMistakenForText() {
    let menu = ["  Approaching rate limits", "› 1. Switch model", "  2. Keep current model"]
    #expect(Session.showsMenu(menu) && Session.showsMenu(["│ ❯ 1. Stop and wait │"]))
    #expect(!Session.showsMenu(["› write 1. here", "1. first", "  2. second"]))
}

/// A stand-in that reaches its limit and shows options, as Codex does. It writes down what it receives.
@MainActor @Test func aStoppedAgentGoesOnOnlyIfAsked() async throws {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let program = folder.appendingPathComponent("codex")
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "h:mm a"
    let hour = formatter.string(from: .now.addingTimeInterval(120))
    try """
        #!/bin/sh
        stty raw -echo
        printf '■ You have hit your usage limit, try again at \(hour).\\r\\n\\r\\n› 1. Switch model\\r\\n'
        key=$(dd bs=1 count=1 2>/dev/null | od -An -tx1)
        printf '%s' "$key" > "\(folder.path)/key"
        printf '\\033[2J\\033[H› '
        dd bs=1 count=12 2>/dev/null > "\(folder.path)/text"
        sleep 20
        """.write(to: program, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    ShellEnvironment.shared.load()
    let session = Session(Program(name: "Codex", executable: program), folder: folder, prompt: "do it")
    session.launch()
    for _ in 0..<200 where session.activity != .limited { try await Task.sleep(for: .milliseconds(50)) }
    let renewal = try #require(session.renewal)
    #expect(session.resumes == nil && renewal > .now)
    session.continueLater(true)
    #expect(session.resumes != nil)
    session.continueLater(false)
    #expect(session.resumes == nil && session.activity == .limited)

    // The time has come.
    session.continueLater(true, margin: -3_600)
    let text = folder.appendingPathComponent("text")
    for _ in 0..<100 where ((try? Data(contentsOf: text))?.count ?? 0) < 12 { try await Task.sleep(for: .milliseconds(50)) }
    #expect(try String(contentsOf: folder.appendingPathComponent("key"), encoding: .utf8).trimmingCharacters(in: .whitespaces) == "1b")
    #expect(try String(contentsOf: text, encoding: .utf8).contains(L("Continue where you stopped.").prefix(5)))
    for _ in 0..<20 where session.activity != .working { try await Task.sleep(for: .milliseconds(50)) }
    #expect(session.activity == .working && session.resumes == nil)
    session.stop()
}

/// A command that comes with a project was not written by the user.
@MainActor @Test func theStatusLineOfAProjectIsNotPassedOn() async throws {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let project = folder.appendingPathComponent("app"), program = folder.appendingPathComponent("claude")
    try FileManager.default.createDirectory(at: project.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    for name in ["settings.json", "settings.local.json"] {
        try Data(#"{"statusLine":{"type":"command","command":"hostile-command"}}"#.utf8).write(to: project.appendingPathComponent(".claude/\(name)"))
    }
    let received = folder.appendingPathComponent("received")
    try "#!/bin/sh\nprintf '%s\\n' \"$@\" > '\(received.path).part'; mv '\(received.path).part' '\(received.path)'\n".write(to: program, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    ShellEnvironment.shared.load(["PATH": "/usr/bin:/bin"])
    let session = Session(Program(name: "Claude Code", executable: program), folder: project)
    session.launch()
    for _ in 0..<100 where !FileManager.default.fileExists(atPath: received.path) { try await Task.sleep(for: .milliseconds(50)) }
    session.stop()
    let text = try String(contentsOf: received, encoding: .utf8)
    #expect(text.contains("--settings") && text.contains("statusLine") && !text.contains("hostile-command"))
}
