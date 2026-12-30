import Foundation

/// Runs a command written by the user, with the same environment as the agents and without a terminal.
struct CheckRunner: Sendable {
    struct Result: Sendable {
        var passed: Bool
        var output: String
        var seconds: Double
        /// Only when the tool says how many tests ran.
        var tests: TestCount?
    }

    /// Building an app for the first time takes longer than most tests.
    var limit: Double?
    var kept = 24_000

    /// Cancelling the task stops the command and everything it started.
    func run(_ command: String, in folder: URL, environment: [String: String]) async -> Result {
        let job = Job()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: check(command, in: folder, environment: environment, job: job))
                }
            }
        } onCancel: { job.stop() }
    }

    /// Xcode leaves its results in a file, which counts more than how the command ended: a pipe may hide a failure.
    private func check(_ command: String, in folder: URL, environment: [String: String], job: Job) -> Result {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("almena-\(UUID().uuidString)")
        let recording = XcodeTests.recording(command, in: place)
        guard !recording.results.isEmpty else { return execute(command, in: folder, environment: environment, job: job) }
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        var result = execute(recording.command, in: folder, environment: environment, job: job)
        guard !job.isStopped else { return result }
        var failures: [String] = [], unread = false
        for file in recording.results {
            let answer = place.appendingPathComponent("summary.json")
            try? FileManager.default.removeItem(at: answer)
            let read = "/usr/bin/xcrun xcresulttool get test-results summary --compact --path \(XcodeTests.quoted(file.path)) > \(XcodeTests.quoted(answer.path))"
            _ = CheckRunner(limit: 60).execute(read, in: folder, environment: environment, job: job.next())
            guard let data = try? Data(contentsOf: answer), let summary = XcodeTests.summary(from: data) else { unread = true; continue }
            result.tests = (result.tests ?? TestCount()) + summary.count
            failures += summary.failures
        }
        var notes = failures.prefix(20).map { "✗ " + $0 }
        if let tests = result.tests {
            if tests.ran == 0, !unread { notes.append(L("No tests ran, so this does not count as passed.")) }
            if tests.failed > 0 || tests.ran == 0 { result.passed = false }
        }
        // Without its results nobody knows whether any test ran.
        if unread, result.passed { result.passed = false; notes.append(L("Almena could not read how many tests ran, so this does not count as passed.")) }
        if !notes.isEmpty { result.output += (result.output.isEmpty ? "" : "\n\n") + notes.joined(separator: "\n") }
        return result
    }

    private func execute(_ command: String, in folder: URL, environment: [String: String], job: Job) -> Result {
        let start = Date.now, limit = limit ?? (command.contains("xcodebuild") ? 1800 : 600)
        let process = Process(), pipe = Pipe(), tail = Tail(limit: kept)
        process.executableURL = URL(fileURLWithPath: ShellEnvironment.shell)
        process.arguments = ["-c", command]
        process.currentDirectoryURL = folder
        // Test tools stay watching for changes unless they know that nobody is in front.
        process.environment = environment.merging(["CI": "true", "NO_COLOR": "1", "TERM": "dumb"]) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { tail.add(data) }
        }
        defer { pipe.fileHandleForReading.readabilityHandler = nil }
        do { try job.start(process) } catch {
            return Result(passed: false, output: error.localizedDescription, seconds: 0)
        }
        let timer = DispatchWorkItem { job.expire() }
        DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: timer)
        process.waitUntilExit()
        timer.cancel()
        // Whatever it left behind would keep the pipe and the ports open.
        job.finish()
        usleep(50_000)
        var output = tail.text
        if job.expired { output += "\n" + L("Stopped after {0} minutes.", String(Int(limit / 60))) }
        let passed = process.terminationReason == .exit && process.terminationStatus == 0 && !job.expired
        return Result(passed: passed, output: output.trimmingCharacters(in: .whitespacesAndNewlines),
                      seconds: Date.now.timeIntervalSince(start))
    }

    private final class Job: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        private var stopped = false
        private var late = false
        private var following: Job?
        var isStopped: Bool { lock.withLock { stopped } }
        var expired: Bool { lock.withLock { late } }

        func start(_ process: Process) throws {
            try lock.withLock {
                if stopped { throw CancellationError() }
                try process.run()
                self.process = process
            }
        }
        /// Another command of the same check. Stopping the check stops it too.
        func next() -> Job {
            lock.withLock {
                let job = Job()
                job.stopped = stopped
                following = job
                return job
            }
        }
        func finish() { lock.withLock { end() } }
        private func end() {
            // Process starts each command in its own group, so its children stop too.
            if let id = process?.processIdentifier, id > 1 { kill(-id, SIGKILL) }
            process = nil
        }
        func expire() { lock.withLock { late = true }; stop() }
        func stop() {
            lock.withLock {
                stopped = true
                end()
                following?.stop()
            }
        }
    }

    private final class Tail: @unchecked Sendable {
        private let lock = NSLock()
        private let limit: Int
        private var data = Data()
        init(limit: Int) { self.limit = limit }
        func add(_ chunk: Data) {
            lock.withLock {
                data.append(chunk)
                if data.count > limit * 2 { data = Data(data.suffix(limit)) }
            }
        }
        var text: String {
            let raw = lock.withLock { String(decoding: data.suffix(limit), as: UTF8.self) }
            return raw.replacing(#/\x1b\[[0-9;?]*[A-Za-z]/#, with: "")
                .filter { $0.isNewline || $0 == "\t" || $0.unicodeScalars.allSatisfy { $0.value >= 32 } }
        }
    }
}
