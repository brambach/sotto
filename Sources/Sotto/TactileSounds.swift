import AVFoundation
import Observation

@MainActor @Observable
final class TactileSounds {
    enum Cue: String, CaseIterable {
        case start, stop, paste
    }

    var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "tactileSounds")
            if !enabled { Task { await output.stop() } }
        }
    }

    var volume: Double {
        didSet {
            defaults.set(volume, forKey: "tactileVolume")
            Task { await output.adjust(volume) }
        }
    }

    var audible: Bool { enabled && volume > 0 }

    private let defaults: UserDefaults
    private let directory: URL?
    private let output = Output()

    init(defaults: UserDefaults = .standard,
         directory: URL? = Bundle.main.resourceURL?.appending(path: "Sounds")) {
        self.defaults = defaults
        self.directory = directory
        enabled = defaults.object(forKey: "tactileSounds") as? Bool ?? true
        let level = defaults.object(forKey: "tactileVolume") as? Double ?? 0.45
        volume = min(1, max(0, level))
    }

    @discardableResult
    func play(_ cue: Cue) async -> Bool {
        guard audible, let directory else { return false }
        return await output.play(cue, from: directory, volume: volume)
    }

    // Opening the output device can take time. Keep it off the event tap's main thread.
    private actor Output {
        private var players: [Cue: AVAudioPlayer] = [:]

        func play(_ cue: Cue, from directory: URL, volume: Double) -> Bool {
            if players[cue] == nil {
                let url = directory.appending(path: cue.rawValue + ".wav")
                players[cue] = try? AVAudioPlayer(contentsOf: url)
            }
            guard let player = players[cue] else { return false }
            player.volume = Float(volume)
            player.currentTime = 0
            return player.play()
        }

        func adjust(_ volume: Double) {
            for player in players.values { player.volume = Float(volume) }
        }

        func stop() {
            for player in players.values { player.stop() }
        }
    }
}
