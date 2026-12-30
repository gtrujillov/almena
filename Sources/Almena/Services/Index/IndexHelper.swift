import CodeFacts
import Darwin
import Foundation

/// Runs the program that reads the code. That code may come from anyone, so the program can open the project and nothing
/// else: no network, no writing, no other programs. If it stops halfway, the app goes on.
struct IndexHelper: Sendable {
    struct Failure: Error {}
    private final class Mark {}

    var program = Self.installed
    var seconds = 60.0

    /// In the app, inside the bundle. While developing, next to the executable.
    static let installed: URL = {
        let packaged = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/almena-indexer")
        if Bundle.main.bundleURL.pathExtension == "app" { return packaged }
        // The tests run inside a program of Xcode, so what counts is where this code is.
        let own = Bundle(for: Mark.self).bundleURL
        return (own.pathExtension == "xctest" ? own.deletingLastPathComponent() : own).appendingPathComponent("almena-indexer")
    }()

    static let sandbox = """
    (version 1)
    (deny default)
    (import "system.sb")
    (deny network*)
    (deny file-write*)
    (allow process-exec (literal (param "PROGRAM")))
    (allow file-read-metadata)
    (allow file-read* (literal (param "PROGRAM")) (subpath (param "ROOT")))
    """

    /// One answer for each file. The ones that make the program stop come back empty.
    func read(_ files: [String], in root: URL, texts: [String: String] = [:]) async throws -> [FileFacts] {
        try await withCheckedThrowingContinuation { answer in
            Self.line.addOperation { answer.resume(with: Result { try readAll(files, in: root, texts) }) }
        }
    }

    private static let line: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()

    private func readAll(_ files: [String], in root: URL, _ texts: [String: String]) throws -> [FileFacts] {
        guard !files.isEmpty else { return [] }
        var found = try run(files, in: root, texts, inOrder: false)
        // One after another, the first without an answer is the one that stopped the program.
        for _ in 0..<5 {
            let missing = files.filter { found[$0] == nil }
            if missing.isEmpty { break }
            found.merge(try run(missing, in: root, texts, inOrder: true)) { old, _ in old }
            if let culprit = missing.first(where: { found[$0] == nil }) { found[culprit] = FileFacts(path: culprit, partial: true) }
        }
        return files.map { found[$0] ?? FileFacts(path: $0, partial: true) }
    }

    private func run(_ files: [String], in root: URL, _ texts: [String: String], inOrder: Bool) throws -> [String: FileFacts] {
        guard let folder = realpath(root.path, nil), let binary = realpath(program.path, nil) else { throw Failure() }
        defer { free(folder); free(binary) }
        let rootPath = String(cString: folder), programPath = String(cString: binary)
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.arguments = ["-D", "PROGRAM=\(programPath)", "-D", "ROOT=\(rootPath)", "-p", Self.sandbox, programPath]
        // The keys that the shell exports are none of its business.
        process.environment = [:]
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let order = try JSONEncoder().encode(IndexOrder(root: rootPath, files: files, texts: texts.filter { files.contains($0.key) }, inOrder: inOrder))
        // If the program is gone, writing to it must be an error and not the end of the app.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        let limit = DispatchWorkItem { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: limit)
        defer { limit.cancel() }
        try? input.fileHandleForWriting.write(contentsOf: order)
        try? input.fileHandleForWriting.close()

        let asked = Set(files), decoder = JSONDecoder()
        var found: [String: FileFacts] = [:], rest = Data()
        while let chunk = try output.fileHandleForReading.read(upToCount: 1 << 20), !chunk.isEmpty {
            rest.append(chunk)
            guard let last = rest.lastIndex(of: 10) else {
                if rest.count > 64_000_000 { process.terminate(); break }
                continue
            }
            for line in rest[..<last].split(separator: 10) {
                if let facts = try? decoder.decode(FileFacts.self, from: line), asked.contains(facts.path) { found[facts.path] = facts }
            }
            rest = Data(rest[(last + 1)...])
        }
        process.waitUntilExit()
        // A file can make it crash. Not being able to start is another matter.
        guard process.terminationReason == .uncaughtSignal || process.terminationStatus == 0 else { throw Failure() }
        return found
    }
}
