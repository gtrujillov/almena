import Foundation

/// Runs a command written by the user, with the same environment as the agents and without a terminal.
struct CheckRunner: Sendable {
    struct Result: Sendable {
        var passed: Bool
        var output: String
        var seconds: Double
    }

    var limit: Double = 600
    private static let kept = 24_000

    /// Cancelling the task stops the command and everything it started.
    func run(_ command: String, in folder: URL, environment: [String: String]) async -> Result {
        let job = Job()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: execute(command, in: folder, environment: environment, job: job))
                }
            }
        } onCancel: { job.stop() }
    }

    private func execute(_ command: String, in folder: URL, environment: [String: String], job: Job) -> Result {
        let start = Date.now
        let process = Process(), pipe = Pipe(), tail = Tail(limit: Self.kept)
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
        job.stop()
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
        var expired: Bool { lock.withLock { late } }

        func start(_ process: Process) throws {
            try lock.withLock {
                if stopped { throw CancellationError() }
                try process.run()
                self.process = process
            }
        }
        func expire() { lock.withLock { late = true }; stop() }
        func stop() {
            lock.withLock {
                stopped = true
                // Process starts each command in its own group, so its children stop too.
                if let id = process?.processIdentifier, id > 1 { kill(-id, SIGKILL) }
                process = nil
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
