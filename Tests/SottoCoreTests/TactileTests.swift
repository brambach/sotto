import AVFoundation
import CoreAudio
import Testing
@testable import Sotto

private let soundsFolder = URL(filePath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources/Sounds")

@Test @MainActor func tactileResources() throws {
    for cue in TactileSounds.Cue.allCases {
        let file = try AVAudioFile(forReading: soundsFolder.appending(path: cue.rawValue + ".wav"))
        #expect(file.fileFormat.sampleRate == 48_000)
        #expect(file.fileFormat.channelCount == 1)
        #expect((2400...12000).contains(file.length))
    }
}

@Test @MainActor func tactilePreferences() async throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let sounds = TactileSounds(defaults: defaults, directory: soundsFolder)
    #expect(sounds.enabled)
    #expect(sounds.volume == 0.45)
    sounds.enabled = false
    sounds.volume = 0.27
    #expect(await !sounds.play(.start))
    let restored = TactileSounds(defaults: defaults, directory: soundsFolder)
    #expect(!restored.enabled)
    #expect(restored.volume == 0.27)
    restored.enabled = true
    restored.volume = 0
    #expect(await !restored.play(.paste))
}

@Test @MainActor func pasteFeedbackRequiresCaretMovement() {
    #expect(Paste.caretAdvanced(CFRange(location: 5, length: 0), from: 2, by: "a😀"))
    #expect(!Paste.caretAdvanced(CFRange(location: 2, length: 0), from: 2, by: "abc"))
    #expect(!Paste.caretAdvanced(CFRange(location: 4, length: 0), from: 2, by: "abc"))
    #expect(!Paste.caretAdvanced(CFRange(location: 5, length: 1), from: 2, by: "abc"))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SOTTO_CHECK_SOUNDS"] == "1"))
@MainActor func tactilePlaybackRoute() async throws {
    let system = AudioHardwareSystem.shared
    let device = try #require(try system.defaultOutputDevice)
    let rate = try device.nominalSampleRate
    let channels = try device.outputStreamConfiguration.map(\.mNumberChannels)
    let bluetooth = AudioInput.available().filter(\.bluetooth).map { AudioHardwareDevice(id: $0.deviceID) }
    let directory = URL(filePath: FileManager.default.currentDirectoryPath)
        .appending(path: "dist/Sotto.app/Contents/Resources/Sounds")
    let sounds = TactileSounds(directory: directory)
    for cue in TactileSounds.Cue.allCases {
        try #require(await sounds.play(cue))
        for _ in 0..<16 {
            try await Task.sleep(for: .milliseconds(25))
            #expect(try system.defaultOutputDevice?.id == device.id)
            #expect(try device.nominalSampleRate == rate)
            #expect(try device.outputStreamConfiguration.map(\.mNumberChannels) == channels)
            for mic in bluetooth { #expect(try !mic.isRunningInAProcess) }
        }
        print("\(cue.rawValue) on \(try device.name), \(rate) Hz, channels \(channels)")
    }
}
