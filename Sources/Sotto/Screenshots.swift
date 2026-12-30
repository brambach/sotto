#if SCREENSHOTS
import AppKit
import ScreenCaptureKit
import SwiftUI
import SottoCore

extension AppDelegate {
    func screenshots() async {
        do {
            // Keep clicks and shortcuts from triggering real actions during the preview.
            let monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { _ in nil }
            defer { if let monitor { NSEvent.removeMonitor(monitor) } }
            let environment = ProcessInfo.processInfo.environment
            if let scheme = environment["SOTTO_SCHEME"] {
                NSApp.appearance = NSAppearance(named: scheme == "dark" ? .darkAqua : .aqua)
            }
            model.glassStyle = environment["SOTTO_GLASS"].flatMap(GlassStyle.init) ?? .system
            model.installed = false
            model.launch = false
            if environment["SOTTO_PREVIEW"] == "pill" {
                try await pillPreviews()
                NSApp.terminate(nil)
                return
            }
            if environment["SOTTO_PREVIEW"] == "learning" {
                model.installed = true
                model.access = DictationAccess(microphone: .authorized, accessibility: true, listening: true)
                model.history.insert("Let’s move the design review to Thursday afternoon.")
                model.history.insert("I’ll call rose after lunch.")
                model.history.insert("Call rose and bring a rose.")
                showSettings()
                try await capture(settingsWindow, "settings")
                settingsWindow?.close()
                try await learningPreview()
                NSApp.terminate(nil)
                return
            }
            showSetup()
            try await capture(window, "permissions")
            model.access.microphone = .authorized
            model.access.accessibility = true
            try await capture(window, "shortcut-unavailable")
            model.access.listening = true
            try await capture(window, "allowed")
            model.step = 2
            try await capture(window, "model")
            model.downloading = 0.63
            try await capture(window, "download")
            model.downloading = nil
            model.installed = true
            model.step = 3
            try await capture(window, "test")
            guard model.shouldTest else { throw Problem("Setup didn't receive keyboard focus.") }
            model.showTestTranscript("Let’s move the design review to Thursday afternoon.")
            try await capture(window, "test-complete")
            showSettings()
            guard !model.shouldTest else { throw Problem("Setup captured a shortcut intended for Settings.") }
            settingsWindow?.close()
            window?.close()
            for phase in [Dictation.Phase.idle, .recording, .processing] {
                model.phase = phase
                status()
                try await captureStatus("status-" + phase.rawValue.lowercased())
            }
            model.phase = .idle
            status()
            openMenu()
            try await capture(popover.contentViewController?.view.window, "empty-menu")
            popover.animates = false
            popover.close()
            model.history.insert("Let’s move the design review to Thursday afternoon.")
            model.history.insert("I’ll call rose after lunch.")
            model.history.insert("Call rose and bring a rose.")
            openMenu()
            try await capture(popover.contentViewController?.view.window, "menu")
            model.message = "Couldn’t paste safely. Click the transcript to copy it."
            try await captureStatus("status-notice")
            try await capture(popover.contentViewController?.view.window, "notice")
            model.message = nil
            showSettings()
            try await capture(settingsWindow, "settings")
            model.access = DictationAccess(microphone: .authorized)
            try await capture(settingsWindow, "settings-permissions")
            model.access = DictationAccess(microphone: .authorized, accessibility: true, listening: true)
            settingsWindow?.close()
            showCorrections()
            try await capture(correctionWindow, "empty-library")
            correctionWindow?.close()
            let entries = model.history.entries
            let draft = CorrectionDraft(entries: entries, source: entries.first)
            draft.heard = "rose"
            draft.replacement = "Rose"
            guard draft.lesson.examples.count == 3 else { throw Problem("Missing correction examples.") }
            draft.change(draft.lesson.examples[1], to: false)
            guard draft.preview(model.corrections.rules) == "Call Rose and bring a rose." else {
                throw Problem("The correction changed the wrong word.")
            }
            showCorrections(draft: draft)
            try await capture(correctionWindow, "corrections")
            correctionWindow?.close()
            guard let rule = draft.candidate else { throw Problem("Missing correction.") }
            model.corrections.save(rule)
            showCorrections()
            try await capture(correctionWindow, "library")
            correctionWindow?.close()
            showCorrections(draft: CorrectionDraft(entries: entries, rule: rule))
            try await capture(correctionWindow, "edit")
            correctionWindow?.close()
            model.corrections.remove(rule)
            try await learningPreview()
            try await pillPreviews()
        } catch {
            print(error)
            exit(1)
        }
        NSApp.terminate(nil)
    }

    private func pillPreviews() async throws {
        var scales = Set<CGFloat>()
        for screen in NSScreen.screens where scales.insert(screen.backingScaleFactor).inserted {
            let suffix = scales.count == 1 ? "" : "-\(Int(screen.backingScaleFactor))x"
            let pill = Pill()
            pill.panel.orderFrontRegardless()
            try await capture(pill.panel, "idle" + suffix)
            pill.show(on: screen, style: model.glassStyle) { 0 }
            try await capture(pill.panel, "quiet" + suffix)
            pill.show(on: screen, style: model.glassStyle) {
                0.078 + 0.069 * sin(Float(ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: 5)) * 24)
            }
            try await capture(pill.panel, "recording" + suffix)
            pill.transcribing()
            pill.awaitConfirmation()
            pill.pasted()
            try await Task.sleep(for: .milliseconds(550))
            guard !pill.panel.isVisible else { throw Problem("Fast paste showed the pill again.") }
            pill.show(on: screen, style: model.glassStyle) { 0.1 }
            pill.previewSlowTranscription()
            try await capture(pill.panel, "transcribing" + suffix)
            pill.hide(failure: "Copy from Recent")
            try await capture(pill.panel, "blocked" + suffix)
            pill.hide(failure: "Check Sotto")
            try await capture(pill.panel, "error" + suffix)
            pill.previewAccessibility()
            pill.show(on: screen, style: model.glassStyle) { 0.1 }
            try await capture(pill.panel, "reduced" + suffix)
            pill.hide()
            try await Task.sleep(for: .milliseconds(260))
            guard !pill.panel.isVisible else { throw Problem("Idle pill is still visible.") }
        }
    }

    private func learningPreview() async throws {
        func editName() {
            model.observeEdit(original: "Call rose and bring a rose.", edited: "Call Rose and bring a rose.", session: UUID())
        }
        editName()
        guard model.learnedNotice == nil else { throw Problem("Showed a mark for a single edit.") }
        editName()
        guard let learned = model.learnedNotice, learned.replacement == "Rose",
              model.corrections.apply("Call rose and bring a rose.") == "Call Rose and bring a rose." else {
            throw Problem("Repeated edits didn’t teach Rose.")
        }
        try await captureStatus("status-learned")
        openMenu()
        try await capture(popover.contentViewController?.view.window, "learned-menu")
        showCorrections()
        try await capture(correctionWindow, "learned-library")
        guard model.learnedNotice == nil else { throw Problem("The learned mark stayed on after review.") }
        model.forget(learned)
        guard model.corrections.apply("Call rose.") == "Call rose." else { throw Problem("Undo kept the spelling.") }
        correctionWindow?.close()
    }

    // Draw only our button. The system menu bar can contain private information.
    private func captureStatus(_ name: String) async throws {
        try await Task.sleep(for: .milliseconds(100))
        guard let button = item.button else { throw Problem("No status button.") }
        button.appearance = NSApp.appearance
        button.layoutSubtreeIfNeeded()
        guard let bitmap = button.bitmapImageRepForCachingDisplay(in: button.bounds) else {
            throw Problem("Can’t render \(name).")
        }
        button.cacheDisplay(in: button.bounds, to: bitmap)
        try write(bitmap, name)
    }

    private func capture(_ window: NSWindow?, _ name: String, delay: Int = 520) async throws {
        try await Task.sleep(for: .milliseconds(delay))
        let content = try await SCShareableContent.currentProcess
        guard let window, let source = content.windows.first(where: { $0.windowID == window.windowNumber }) else {
            throw Problem("Missing window for \(name)")
        }
        if window.styleMask.contains(.titled), !window.isKeyWindow {
            throw Problem("The \(name) window is inactive.")
        }
        let filter = SCContentFilter(desktopIndependentWindow: source)
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * window.backingScaleFactor)
        config.height = Int(window.frame.height * window.backingScaleFactor)
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.shouldBeOpaque = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let bitmap = NSBitmapImageRep(cgImage: image)
        for x in [0, image.width - 1] {
            for y in [0, image.height - 1] {
                guard bitmap.colorAt(x: x, y: y)?.alphaComponent == 0 else {
                    throw Problem("Unexpected square corner in \(name) at (\(x), \(y)).")
                }
            }
        }
        if window === popover.contentViewController?.view.window,
           let button = item.button, let bar = button.window {
            let anchor = bar.convertToScreen(button.convert(button.bounds, to: nil))
            // Allow for the transparent margin around AppKit’s arrow.
            guard abs(anchor.minY - window.frame.maxY) < 12 else {
                throw Problem("The \(name) popover detached from the status button.")
            }
        }
        try write(bitmap, name)
    }

    private func write(_ bitmap: NSBitmapImageRep, _ name: String) throws {
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw Problem("Can’t encode \(name).")
        }
        try data.write(to: URL(filePath: CommandLine.arguments[2]).appending(path: name + ".png"))
        print(name, bitmap.pixelsWide, bitmap.pixelsHigh)
    }
}
#endif
