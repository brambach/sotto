import AppKit
import AVFoundation
import ServiceManagement
import SottoCore
import SwiftUI

@Observable @MainActor
final class Dictation {
    enum Phase: String { case idle = "Ready", recording = "Listening", processing = "Transcribing" }

    var phase: Phase = .idle
    var sounds: TactileSounds
    var glassStyle: GlassStyle {
        didSet { defaults.set(glassStyle.rawValue, forKey: "glassStyle") }
    }
    var history = History()
    let corrections: CorrectionStore
    var excludedApps: Set<String> {
        didSet {
            stopObserving()
            corrections.discardPending()
            defaults.set(excludedApps.sorted(), forKey: "excludedApps")
        }
    }
    var learningEnabled: Bool {
        get { corrections.learningEnabled }
        set {
            stopObserving()
            corrections.learningEnabled = newValue
            acknowledgeLearning()
        }
    }
    private var noticeID: UUID?
    @ObservationIgnored private var lastNotice: Date?
    var learnedNotice: Correction? {
        guard learningEnabled, let noticeID else { return nil }
        return corrections.learned.first { $0.id == noticeID }
    }

    func observeEdit(original: String, edited: String, session: UUID, source: String? = nil, now: Date = Date()) {
        guard learningEnabled else { return }
        guard let newRule = corrections.observe(original: original, edited: edited, session: session, source: source) else {
            if noticeID != nil && learnedNotice == nil { acknowledgeLearning() }
            return
        }
        // Coalesce new spellings into an unread mark. Once opened, give it half an hour.
        if learnedNotice == nil, let lastNotice, now.timeIntervalSince(lastNotice) < 1800 { return }
        lastNotice = now
        noticeID = newRule.id
        updateStatus()
    }

    func acknowledgeLearning() {
        noticeID = nil
        updateStatus()
    }

    func forget(_ rule: Correction) {
        corrections.forget(rule)
        if noticeID == rule.id { acknowledgeLearning() }
    }

    @ObservationIgnored var teach: (History.Entry?) -> Void = { _ in }
    var message: String? { didSet { updateStatus() } }
    var access = DictationAccess()
    var microphoneUID: String? {
        didSet { defaults.set(microphoneUID, forKey: "microphoneUID") }
    }
    var installed = FileManager.default.fileExists(atPath: Recognizer.marker.path)
    var downloading: Double?
    var loaded = false
    var step = 1
    var testing = false {
        didSet {
            if !testing {
                testText = ""
                didTestDictation = false
            }
        }
    }
    @ObservationIgnored var setupIsKey: @MainActor () -> Bool = { false }
    var shouldTest: Bool { testing && step == 3 && setupIsKey() }
    var testText = ""
    private(set) var didTestDictation = false
    var picking = false { didSet { keys.paused = picking } }
    var launch = SMAppService.mainApp.status == .enabled
    var shortcut: Shortcut {
        didSet {
            keys.reset()
            keys.shortcut = shortcut
            defaults.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut")
        }
    }
    var toggle: Bool {
        didSet {
            keys.toggle = toggle
            defaults.set(toggle, forKey: "toggle")
        }
    }
    var timeout: IdleTimeout {
        didSet {
            defaults.set(timeout.rawValue, forKey: "timeout")
            scheduleUnload()
        }
    }
    var cleanup: Cleanup {
        didSet { defaults.set(cleanup.rawValue, forKey: "cleanup") }
    }

    @ObservationIgnored var updateStatus: () -> Void = {}
    @ObservationIgnored var setup: () -> Void = {}
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keys: KeyListener
    @ObservationIgnored private let mic: any Recording
    @ObservationIgnored private let recognizer: Recognizer
    @ObservationIgnored private let paste: Paste
    @ObservationIgnored private let destination: (Set<String>) -> (any PasteDestination)?
    @ObservationIgnored private let watch = EditWatch()
    @ObservationIgnored private var observingAllowed = false
    @ObservationIgnored private lazy var pill = Pill()
    @ObservationIgnored private var target: (any PasteDestination)?
    @ObservationIgnored private var isTest = false
    @ObservationIgnored private var failed = false
    @ObservationIgnored private var posted = false
    @ObservationIgnored private var blocked = false
    @ObservationIgnored private var startup: Task<Capture, Error>?
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var capture: Capture?
    @ObservationIgnored private var session = UUID()
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var unloadTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, keys: KeyListener = KeyListener(),
         mic: any Recording = Microphone(), recognizer: Recognizer = Recognizer(),
         paste: Paste = Paste(), destination: @escaping (Set<String>) -> (any PasteDestination)? = { Destination(excluding: $0) }) {
        self.defaults = defaults
        excludedApps = Set(defaults.stringArray(forKey: "excludedApps") ?? [])
        self.keys = keys
        self.mic = mic
        self.recognizer = recognizer
        self.paste = paste
        self.destination = destination
        glassStyle = defaults.string(forKey: "glassStyle").flatMap(GlassStyle.init) ?? .system
        sounds = TactileSounds(defaults: defaults)
        corrections = CorrectionStore(defaults: defaults)
        microphoneUID = defaults.string(forKey: "microphoneUID")
        shortcut = defaults.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .globe
        toggle = defaults.bool(forKey: "toggle")
        timeout = (defaults.object(forKey: "timeout") as? Int).flatMap(IdleTimeout.init) ?? .five
        cleanup = defaults.string(forKey: "cleanup").flatMap(Cleanup.init) ?? .off
        keys.shortcut = shortcut
        keys.toggle = toggle
        keys.handle = { [weak self] action in
            DispatchQueue.main.async { self?.perform(action) }
        }
    }

    var ready: Bool { access.ready && installed }
    var status: String {
        if phase != .idle { return phase.rawValue }
        if downloading != nil { return "Setting up Parakeet" }
        return ready ? "Ready" : "Finish setup"
    }

    func refresh() {
        refreshPermissions()
        launch = SMAppService.mainApp.status == .enabled
    }

    func refreshPermissions() {
        let next = DictationAccess.check(microphone: AVCaptureDevice.authorizationStatus(for: .audio),
                                         accessibility: AXIsProcessTrusted(), start: keys.start, stop: keys.stop)
        guard access != next else { return }
        access = next
        if !next.ready { stopObserving() }
        if testing && !access.ready { step = 1 }
        updateStatus()
    }

    func requestMic() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                refresh()
            }
        } else { privacy("Microphone") }
    }

    func requestAccessibility() {
        if !access.accessibility {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        privacy("Accessibility")
    }

    private func privacy(_ pane: String) {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)")!
        if !NSWorkspace.shared.open(url) {
            message = "Open System Settings, then Privacy & Security → \(pane)."
        }
    }

    func setLogin(_ value: Bool) {
        do {
            if value { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { message = error.localizedDescription }
        launch = SMAppService.mainApp.status == .enabled
    }

    func install() {
        guard downloading == nil, phase == .idle else { return }
        downloading = 0
        message = nil
        unloadTask?.cancel()
        Task {
            defer {
                downloading = nil
                scheduleUnload()
                updateStatus()
            }
            do {
                await recognizer.unload()
                loaded = false
                _ = try await recognizer.request(nil) { [weak self] fraction in
                    Task { @MainActor in
                        guard let self, let old = self.downloading else { return }
                        self.downloading = max(old, fraction)
                    }
                }
                loaded = true
                try Data().write(to: Recognizer.marker, options: .atomic)
                installed = true
                if step == 2 { step = 3 }
            } catch { message = "Couldn’t load Parakeet. \(error.localizedDescription)" }
        }
    }

    private func scheduleUnload() {
        unloadTask?.cancel()
        guard loaded, timeout != .never, phase == .idle, downloading == nil else { return }
        unloadTask = Task {
            try? await Task.sleep(for: .seconds(timeout.rawValue))
            guard !Task.isCancelled else { return }
            unload()
        }
    }

    func unload() {
        guard phase == .idle, downloading == nil else { return }
        unloadTask?.cancel()
        loaded = false
        Task { await recognizer.unload() }
    }

    private func perform(_ action: KeyGesture.Action) {
        switch action {
        case .start:
            guard phase == .idle, downloading == nil else { keys.reset(); return }
            guard ready else { keys.reset(); setup(); return }
            stopObserving()
            message = nil
            failed = false
            posted = false
            blocked = false
            isTest = shouldTest
            unloadTask?.cancel()
            phase = .recording
            let id = UUID()
            session = id
            // Let the audio actor start while the main thread resolves the editor.
            let changed: @Sendable () -> Void = { [weak self] in
                Task { @MainActor in
                    guard let self, self.session == id, self.phase == .recording else { return }
                    self.message = "The microphone changed. Sotto stopped recording."
                    self.perform(.stop)
                    self.keys.reset()
                }
            }
            let task = Task.detached(priority: .userInitiated) { [mic, microphoneUID] in
                try await mic.start(uid: microphoneUID, changed: changed)
            }
            startup = task
            if !loaded {
                preparation = Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled, session == id, phase == .recording else { return }
                    // A failed preload gets another chance on release with the complete recording.
                    loaded = true
                    do { try await recognizer.prepare() }
                    catch { if session == id { loaded = false } }
                }
            }
            target = isTest ? nil : destination(excludedApps)
            observingAllowed = !isTest && learningEnabled
            pill.show(on: target?.screen, style: glassStyle) { [weak self] in self?.capture?.rms() ?? 0 }
            Task {
                do {
                    let value = try await task.value
                    if session == id, phase == .recording {
                        capture = value
                        await sounds.play(.start)
                    }
                } catch {
                    guard session == id, phase == .recording else { return }
                    failed = true
                    message = error.localizedDescription
                    keys.reset()
                }
            }
            watchdog = Task {
                try? await Task.sleep(for: .seconds(600))
                guard !Task.isCancelled else { return }
                perform(.stop)
                keys.reset()
            }
        case .cancel, .stop:
            guard phase == .recording else { return }
            watchdog?.cancel()
            preparation?.cancel()
            phase = .processing
            if action == .stop { pill.transcribing() }
            Task {
                do { _ = try await startup?.value } catch {
                    failed = true
                    message = error.localizedDescription
                }
                startup = nil
                let audio = await mic.stop()
                if action == .stop, capture != nil { Task { await sounds.play(.stop) } }
                capture = nil
                guard action == .stop, audio.count >= 19_200 else {
                    preparation = nil
                    finish()
                    return
                }
                await preparation?.value
                preparation = nil
                await transcribe(audio)
            }
        }
        updateStatus()
    }

    func showTestTranscript(_ text: String) {
        guard testing else { return }
        testText = text
        didTestDictation = true
    }

    private func transcribe(_ audio: Data) async {
        defer { finish() }
        do {
            let raw = try await recognizer.request(audio).trimmingCharacters(in: .whitespacesAndNewlines)
            loaded = true
            let (source, fallback) = await recognizer.clean(raw, mode: cleanup)
            let text = corrections.apply(source)
            guard !text.isEmpty else {
                failed = true
                message = "I didn’t hear anything. Try again."
                return
            }
            if fallback { message = "Sotto skipped Apple cleanup and kept your wording." }
            if isTest {
                showTestTranscript(text)
            } else {
                let id = session
                if let target {
                    posted = paste.insert(text, into: target) { [weak self] start in
                        guard let self, self.session == id else { return }
                        self.pill.pasted()
                        if self.sounds.audible { Task { await self.sounds.play(.paste) } }
                        guard self.observingAllowed, self.learningEnabled,
                              let target = target as? Destination else { return }
                        self.watch.start(target, text: text, start: start) { [weak self] edited in
                            guard let self, self.session == id, self.observingAllowed else { return }
                            self.observeEdit(original: text, edited: edited, session: id, source: source)
                        }
                    }
                }
                let remember = target?.allowsHistory == true
                if remember { history.insert(text, source: source) }
                else { stopObserving() }
                if posted { return }
                blocked = remember
                failed = true
                guard remember else {
                    message = "Couldn’t paste here. Sotto didn’t save this dictation."
                    return
                }
                message = NSPasteboard.general.accessBehavior == .alwaysDeny
                    ? "Allow Sotto in System Settings under Privacy & Security, then Paste from Other Apps."
                    : "Couldn’t paste safely. Click the transcript to copy it."
            }
        } catch {
            failed = true
            loaded = false
            message = "Couldn’t transcribe. \(error.localizedDescription)"
        }
    }

    private func finish() {
        target = nil
        phase = .idle
        if posted { pill.awaitConfirmation() }
        else if blocked { pill.hide(failure: "Copy from Recent") }
        else { pill.hide(failure: failed && !isTest ? "Check Sotto" : nil) }
        scheduleUnload()
        updateStatus()
    }

    func cancelTest() { if isTest { cancel() } }
    private func stopObserving() {
        observingAllowed = false
        watch.stop()
    }

    func appChanged(to pid: pid_t?) {
        stopObserving()
        // Changing apps mid-take breaks the connection to the original field.
        if let original = target as? Destination, original.pid != pid { target = nil }
    }

    func clearRecent() {
        stopObserving()
        corrections.discardPending()
        history = History()
    }

    func cancel() { stopObserving(); keys.reset() }
    func shutdown() {
        stopObserving()
        keys.stop()
        paste.restore()
    }
}
