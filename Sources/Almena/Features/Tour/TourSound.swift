import AVFoundation
import Observation

/// A few quiet notes, calculated when they are needed. There are no audio files.
@MainActor @Observable
final class TourSound {
    enum Cue: CaseIterable { case rise, lamp, step, tick, pass, fail }
    var muted = UserDefaults.standard.bool(forKey: "tourMuted") {
        didSet {
            UserDefaults.standard.set(muted, forKey: "tourMuted")
            if muted { player?.stop() }
        }
    }
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var player: AVAudioPlayerNode?
    @ObservationIgnored private var known: [Cue: AVAudioPCMBuffer] = [:]
    private static let rate = 44_100.0
    private static let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!

    func start() {
        guard engine == nil else { return }
        let engine = AVAudioEngine(), player = AVAudioPlayerNode(), room = AVAudioUnitReverb()
        room.loadFactoryPreset(.largeHall2)
        room.wetDryMix = 38
        engine.attach(player)
        engine.attach(room)
        engine.connect(player, to: room, format: Self.format)
        engine.connect(room, to: engine.mainMixerNode, format: Self.format)
        engine.mainMixerNode.outputVolume = 0.42
        // Without a sound device, the welcome is silent.
        guard (try? engine.start()) != nil else { return }
        self.engine = engine
        self.player = player
    }

    func stop() {
        player?.stop()
        engine?.stop()
        engine = nil
        player = nil
    }

    func play(_ cue: Cue) {
        guard !muted, let player, engine?.isRunning == true else { return }
        let buffer = known[cue] ?? Self.buffer(cue)
        known[cue] = buffer
        guard let buffer else { return }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        player.play()
    }

    /// Notes: frequency, when it starts, how long it lasts and how loud it is.
    private static func notes(_ cue: Cue) -> [(Double, Double, Double, Double)] {
        switch cue {
        case .rise: return [(110, 0, 3.2, 0.30), (164.81, 0.15, 3, 0.22), (220, 0.35, 2.8, 0.20), (329.63, 0.7, 2.4, 0.15), (493.88, 1.05, 2, 0.10)]
        case .lamp: return [(659.26, 0, 1.6, 0.20), (987.77, 0.11, 1.7, 0.15)]
        case .step: return [(293.66, 0, 1.2, 0.18), (440, 0.07, 1.2, 0.13)]
        case .tick: return [(880, 0, 0.12, 0.10), (880, 0.24, 0.12, 0.10), (880, 0.48, 0.12, 0.10)]
        case .pass: return [(440, 0, 1.6, 0.18), (554.37, 0.09, 1.6, 0.16), (659.26, 0.18, 1.8, 0.16), (880, 0.30, 2, 0.12)]
        case .fail: return [(65.41, 0, 1.5, 0.55), (69.30, 0, 1.3, 0.35), (155.56, 0.02, 0.8, 0.16)]
        }
    }

    static func buffer(_ cue: Cue) -> AVAudioPCMBuffer? {
        let notes = notes(cue), length = notes.map { $0.1 + $0.2 }.max() ?? 0
        let frames = Int(length * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)), let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        for side in 0..<2 {
            let out = channels[side]
            for index in 0..<frames { out[index] = 0 }
            for (frequency, start, time, volume) in notes {
                // Each ear hears it a little different, so it sounds wide.
                let pitch = 2 * Double.pi * frequency * (side == 0 ? 0.9988 : 1.0012) / rate
                let first = Int(start * rate), count = Int(time * rate)
                for index in 0..<count where first + index < frames {
                    let at = Double(index) / rate, phase = pitch * Double(index)
                    let shape = min(1, at / (cue == .rise ? 0.5 : 0.006)) * exp(-at * 3.4 / time) * min(1, (time - at) / 0.03)
                    out[first + index] += Float((sin(phase) + 0.28 * sin(2 * phase) + 0.10 * sin(3 * phase)) * shape * volume)
                }
            }
        }
        return buffer
    }
}
