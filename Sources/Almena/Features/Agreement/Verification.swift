import Foundation
import Observation

/// Checks the agreement of one session and knows which results still describe the current code.
@MainActor @Observable
final class Verification {
    let folder: URL
    private(set) var agreement: Agreement
    private(set) var version: String?
    private(set) var running: UUID?
    /// True from the moment a check is requested until its result is known.
    private(set) var busy = false

    @ObservationIgnored var changed: (() -> Void)?
    @ObservationIgnored private var task: Task<Bool, Never>?
    @ObservationIgnored private var latest = 0
    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var wanted = false
    /// Without Git there is no way to compare the code, so each turn of the agent expires the results.
    @ObservationIgnored private var turn = UUID().uuidString

    init(folder: URL, agreement: Agreement = Agreement()) {
        self.folder = folder
        self.agreement = agreement
    }

    var score: Agreement.Score { agreement.score(version: version) }
    var failures: String? { agreement.failures(version: version) }
    func state(_ criterion: Criterion) -> Agreement.State { agreement.state(criterion, version: version) }

    private func read() async -> String { await Git().version(of: folder) ?? "turn/\(turn)" }

    /// Several requests in a row become one more reading, not a queue. All of them wait for the latest result.
    func refresh() async {
        guard !agreement.isEmpty else { return }
        wanted = true
        if reader == nil {
            reader = Task {
                while wanted {
                    wanted = false
                    version = await read()
                }
                reader = nil
            }
        }
        await reader?.value
    }

    func workStarted() {
        turn = UUID().uuidString
        stop()
    }

    func stop() { task?.cancel() }

    func replace(_ criteria: [Criterion]) {
        guard criteria != agreement.criteria else { return }
        stop()
        agreement.replace(criteria)
        changed?()
        Task { await refresh() }
    }

    func mark(_ criterion: Criterion, _ passed: Bool) {
        Task {
            let now = await read()
            agreement.record(passed ? Proof(passed: true, version: now) : nil, for: criterion)
            version = now
            changed?()
        }
    }

    /// Runs the commands in order. It is busy from this very moment, so nobody sees a turn without its result.
    /// A failure is always tried again: it may depend on files that Git ignores, such as installed packages.
    /// The task returns false if something stopped it.
    @discardableResult
    func check(onlyPending: Bool = false) -> Task<Bool, Never> {
        let previous = task
        previous?.cancel()
        busy = true
        latest += 1
        let number = latest
        let next = Task {
            _ = await previous?.value
            let environment = await ShellEnvironment.shared.forChecks()
            var now = await read()
            version = now
            for item in agreement.commands where !onlyPending || state(item) != .passed {
                guard !Task.isCancelled else { break }
                running = item.id
                let result = await CheckRunner().run(item.text, in: folder, environment: environment)
                guard !Task.isCancelled else { break }
                // The proof belongs to the code as it was before running: a change in between makes it outdated.
                agreement.record(Proof(passed: result.passed, version: now, seconds: result.seconds, output: result.output, tests: result.tests), for: item)
                now = await read()
                version = now
            }
            running = nil
            if number == latest { busy = false }
            changed?()
            return !Task.isCancelled
        }
        task = next
        return next
    }
}
