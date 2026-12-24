import AVFoundation
import Testing
@testable import Sotto

@Test func stereoCaptureAndMeter() throws {
    let input = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
    let capture = try Capture(input: input)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: input, frameCapacity: 960))
    buffer.frameLength = 960
    for channel in 0..<2 {
        buffer.floatChannelData![channel].update(repeating: 0.125, count: 960)
    }
    for _ in 0..<50 { capture.receive(buffer) }
    #expect(abs(capture.rms() - 0.125) < 0.001)
    #expect((63_500...64_000).contains(capture.read().count))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SOTTO_MODEL_DIR"] != nil))
func offlineReleaseEngine() async throws {
    let root = URL(filePath: FileManager.default.currentDirectoryPath)
    let directory = try #require(ProcessInfo.processInfo.environment["SOTTO_MODEL_DIR"])
    let worker = Recognizer(executable: root.appending(path: "dist/Sotto.app/Contents/Helpers/SottoEngine"),
                            modelDirectory: URL(filePath: directory))
    let file = try AVAudioFile(forReading: root.appending(path:
        ".build/checkouts/FluidAudio/Tests/FluidAudioTests/ASR/Parakeet/SlidingWindow/Fixtures/02-release-readiness-19.8s.wav"))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024))
    let capture = try Capture(input: file.processingFormat)
    while file.framePosition < 48_000 {
        try file.read(into: buffer, frameCount: min(1024, AVAudioFrameCount(48_000 - file.framePosition)))
        capture.receive(buffer)
    }
    for _ in 0..<2 {
        let text = try await worker.request(capture.read())
        #expect(text.lowercased().contains("improvements"))
        await worker.unload()
    }
}

import AppKit
import SottoCore

@Test @MainActor func globeChordCancelsInsteadOfLatching() throws {
    let keys = KeyListener()
    keys.toggle = true
    var actions: [KeyGesture.Action] = []
    keys.handle = { actions.append($0) }
    let globe = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 63, keyDown: true))
    globe.flags = .maskSecondaryFn
    #expect(keys.receive(.flagsChanged, globe))
    let delete = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 51, keyDown: true))
    #expect(!keys.receive(.keyDown, delete))
    globe.flags = []
    #expect(keys.receive(.flagsChanged, globe))
    #expect(actions == [.start, .cancel])
}

@Test @MainActor func customKeyEatsRepeatsAfterCancellation() throws {
    let keys = KeyListener()
    keys.shortcut = Shortcut(code: 2, flags: CGEventFlags.maskAlternate.rawValue, label: "⌥D")
    let key = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 2, keyDown: true))
    key.flags = .maskAlternate
    #expect(keys.receive(.keyDown, key))
    keys.reset()
    key.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
    #expect(keys.receive(.keyDown, key))
    #expect(keys.receive(.keyUp, key))
    #expect(!keys.receive(.keyDown, key))
}

@Test @MainActor func onboardingOnlyCountsCompletedDictation() {
    let model = Dictation()
    model.testing = true
    model.testText = "Typed in the editor"
    #expect(!model.didTestDictation)
    model.showTestTranscript("Spoken words")
    #expect(model.didTestDictation)
    #expect(model.testText == "Spoken words")
    model.testing = false
    model.showTestTranscript("Late result")
    #expect(model.testText.isEmpty)
    #expect(!model.didTestDictation)
}
