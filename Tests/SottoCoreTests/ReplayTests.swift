import AppKit
import AVFoundation
import SottoCore
import Testing
@testable import Sotto

// Replay human speech through the production converter, helper, formatter and paste logic.
// Only the audio device, system event tap and destination are substituted.
private actor RecordedSpeech: Recording {
    let file: URL
    var capture: Capture?
    init(file: URL) { self.file = file }

    func start(uid: String?, changed: @escaping @Sendable () -> Void) throws -> Capture {
        let audio = try AVAudioFile(forReading: file)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 1024))
        let capture = try Capture(input: audio.processingFormat)
        while audio.framePosition < audio.length {
            try audio.read(into: buffer)
            capture.receive(buffer)
        }
        self.capture = capture
        return capture
    }

    func stop() -> Data {
        defer { capture = nil }
        return capture?.read() ?? Data()
    }
}

@MainActor private final class LocalEditor: PasteDestination {
    let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
    let board = NSPasteboard.withUniqueName()
    var current = true
    var allowsHistory = true
    var screen: NSScreen? { nil }
    var selection: CFRange? { CFRange(location: editor.selectedRange().location, length: 0) }
    var confirmed = false
    var pastes = 0

    func inserted(_ text: String, at start: Int) -> Bool {
        confirmed = Paste.caretAdvanced(selection!, from: start, by: text) && editor.string == text
        return confirmed
    }

    func receive(_ event: CGEvent) {
        guard event.type == .keyDown, event.flags.contains(.maskCommand),
              event.getIntegerValueField(.keyboardEventKeycode) == Paste.pasteKey(),
              event.getIntegerValueField(.eventSourceUserData) == Paste.eventTag else { return }
        pastes += 1
        _ = editor.readSelection(from: board, type: .string)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SOTTO_MODEL_DIR"] != nil))
@MainActor func offlineShortcutToEditor() async throws {
    _ = NSApplication.shared
    let root = URL(filePath: FileManager.default.currentDirectoryPath)
    let directory = try #require(ProcessInfo.processInfo.environment["SOTTO_MODEL_DIR"])
    let worker = Recognizer(executable: root.appending(path: "dist/Sotto.app/Contents/Helpers/SottoEngine"),
                            modelDirectory: URL(filePath: directory))
    let file = root.appending(path:
        ".build/checkouts/FluidAudio/Tests/FluidAudioTests/ASR/Parakeet/SlidingWindow/Fixtures/Vocabulary/solanki.wav")
    let editor = LocalEditor()
    let keys = KeyListener()
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defaults.set(false, forKey: "tactileSounds")
    let model = Dictation(defaults: defaults, keys: keys, mic: RecordedSpeech(file: file), recognizer: worker,
                          paste: Paste(board: editor.board, send: editor.receive), destination: { _ in editor })
    defer {
        model.shutdown()
        editor.board.releaseGlobally()
        defaults.removePersistentDomain(forName: suite)
    }
    model.installed = true
    model.access = DictationAccess(microphone: .authorized, accessibility: true, listening: true)
    editor.board.setString("Previous copy", forType: .string)

    func waitFor(_ check: () -> Bool) async throws {
        let until = ContinuousClock.now + .seconds(20)
        while !check(), ContinuousClock.now < until { try await Task.sleep(for: .milliseconds(10)) }
        try #require(check())
    }

    func dictate(cancel: Bool = false) async throws {
        let globe = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 63, keyDown: true))
        globe.flags = .maskSecondaryFn
        try #require(keys.receive(.flagsChanged, globe))
        try await waitFor { model.phase == .recording }
        try await Task.sleep(for: .milliseconds(450))
        if cancel {
            let escape = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true))
            try #require(keys.receive(.keyDown, escape))
        }
        globe.flags = []
        try #require(keys.receive(.flagsChanged, globe))
        try await waitFor { model.phase == .idle }
    }

    try await dictate()
    try await waitFor { editor.confirmed }
    let first = try #require(model.history.entries.first)
    print("Before correction:", first.text)
    #expect(editor.editor.string == first.text)
    #expect(first.text.contains("Shanra Shankhar Solansky"))
    try await waitFor { editor.board.string(forType: .string) == "Previous copy" }

    let draft = CorrectionDraft(entries: [first], source: first)
    draft.heard = "Shanra Shankhar Solansky"
    draft.replacement = "Chandra Shekhar Solanki"
    try #require(draft.addException("Another Shanra Shankhar Solansky."))
    let rule = try #require(draft.candidate)
    model.corrections.save(rule)
    editor.editor.string = ""
    editor.confirmed = false
    try await dictate()
    try await waitFor { editor.confirmed }
    let expected = first.source.replacingOccurrences(of: draft.heard, with: draft.replacement)
    print("After correction:", editor.editor.string)
    #expect(editor.editor.string == expected)
    #expect(editor.pastes == 2)
    #expect(model.history.entries.first?.source == first.source)
    #expect(model.corrections.apply("Another Shanra Shankhar Solansky.") == "Another Shanra Shankhar Solansky.")
    editor.current = false
    try await dictate()
    #expect(model.history.entries.count == 3)
    #expect(model.history.entries.first?.text == expected)
    #expect(editor.pastes == 2)
    #expect(editor.board.string(forType: .string) == "Previous copy")
    try await dictate(cancel: true)
    #expect(editor.pastes == 2)
    #expect(model.history.entries.count == 3)
    editor.allowsHistory = false
    let previous = model.history.entries.map(\.id)
    try await dictate()
    #expect(model.history.entries.map(\.id) == previous)
    #expect(editor.pastes == 2)
    #expect(model.message?.contains("didn’t save") == true)
    editor.current = true
    editor.editor.string = ""
    try await dictate()
    #expect(editor.pastes == 3)
    #expect(editor.editor.string == expected)
    #expect(model.history.entries.map(\.id) == previous)
    await worker.unload()
}
