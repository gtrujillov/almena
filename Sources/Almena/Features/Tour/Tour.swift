import AppKit
import Observation

/// The story of the welcome. Each step waits for the user, who learns the real keys by using them.
@MainActor @Observable
final class Tour {
    enum Step: Int, CaseIterable {
        case night, mark, light, permission, claim, failed, proven, flow, shield, ready

        /// Points at the bottom: some steps belong to the same idea.
        var chapter: Int {
            switch self {
            case .night, .mark: return 0
            case .light, .permission: return 1
            case .claim, .failed, .proven: return 2
            case .flow: return 3
            case .shield: return 4
            case .ready: return 5
            }
        }
        static let chapters = 6
        /// The command that the user learns here. The others go on with Return.
        var teaches: Command? {
            switch self {
            case .light: return .answerNext
            case .claim: return .check
            case .flow: return .flow
            default: return nil
            }
        }
    }

    private(set) var step = Step.night
    /// The checks take a moment, as the real ones.
    private(set) var checking = false
    private(set) var facts: [SecurityFact] = []
    let stage: TourStage?
    let sound: TourSound
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored var pause: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    init(stage: TourStage?, sound: TourSound) {
        self.stage = stage
        self.sound = sound
    }

    convenience init() { self.init(stage: TourStage(), sound: TourSound()) }

    func begin() {
        sound.start()
        after(.milliseconds(2_600)) { $0.go(.mark) }
        Task { facts = await SecurityFact.gather() }
    }

    func end() {
        clock?.cancel()
        sound.stop()
    }

    private func after(_ time: Duration, _ action: @escaping (Tour) -> Void) {
        clock?.cancel()
        clock = Task { [weak self, pause] in
            guard (try? await pause(time)) != nil, !Task.isCancelled, let self else { return }
            action(self)
        }
    }

    /// Goes on, if this step does not ask for something else.
    func next() {
        guard !checking else { return }
        switch step {
        case .night: go(.mark)
        case .mark: go(.light)
        case .light: go(.permission)
        case .permission: go(.claim)
        case .claim, .failed:
            let result: Step = step == .claim ? .failed : .proven
            checking = true
            sound.play(.tick)
            after(.milliseconds(950)) { $0.checking = false; $0.go(result) }
        case .proven: go(.flow)
        case .flow: go(.shield)
        case .shield: go(.ready)
        case .ready: break
        }
    }

    func back() {
        guard !checking, let before = Step(rawValue: step.rawValue - 1), before != .night else { return }
        go(before)
    }

    private func go(_ next: Step) {
        clock?.cancel()
        step = next
        switch next {
        case .night: stage?.show(.dust)
        case .mark:
            stage?.show(.mark(lit: true), light: 1)
            sound.play(.rise)
        case .light:
            stage?.show(.towers(lit: 1), light: 1)
            sound.play(.lamp)
        case .permission:
            stage?.show(.mark(lit: true), light: 1)
            sound.play(.step)
        case .claim:
            stage?.show(.mark(lit: false))
            sound.play(.pass)
        case .failed:
            stage?.show(.cross, mood: .bad)
            stage?.shock(62)
            sound.play(.fail)
        case .proven:
            stage?.show(.check, mood: .good)
            sound.play(.pass)
        case .flow:
            stage?.show(.towers(lit: nil))
            sound.play(.step)
        case .shield:
            stage?.show(.shield)
            sound.play(.step)
        case .ready:
            stage?.show(.wall, dawn: 1)
            sound.play(.rise)
        }
        // The trackpad also tells it.
        NSHapticFeedbackManager.defaultPerformer.perform(next == .failed ? .levelChange : .alignment, performanceTime: .now)
    }
}
