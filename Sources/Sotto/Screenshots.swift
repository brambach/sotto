#if SCREENSHOTS
import AppKit
import ScreenCaptureKit
import SwiftUI
import SottoCore

extension AppDelegate {
    func screenshots() async {
        do {
            showSetup()
            try await capture(window, "permissions")
            model.step = 2
            model.downloading = 0.63
            try await capture(window, "download")
            model.downloading = nil
            model.step = 3
            try await capture(window, "test")
            model.showTestTranscript("Let’s move the design review to Thursday afternoon.")
            try await capture(window, "test-complete")
            window?.close()
            model.microphoneAllowed = true
            model.accessible = true
            model.installed = true
            model.listening = true
            model.history.insert("Let’s move the design review to Thursday afternoon.")
            model.history.insert("I’ll call rose after lunch.")
            model.history.insert("Call rose and bring a rose.")
            openMenu()
            try await capture(popover.contentViewController?.view.window, "menu")
            popover.contentViewController = NSHostingController(rootView: MenuContent(model: model, settings: true))
            try await capture(popover.contentViewController?.view.window, "settings")
            popover.performClose(nil)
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
            var scales = Set<CGFloat>()
            for screen in NSScreen.screens where scales.insert(screen.backingScaleFactor).inserted {
                let suffix = scales.count == 1 ? "" : "-\(Int(screen.backingScaleFactor))x"
                let pill = Pill()
                pill.panel.orderFrontRegardless()
                try await capture(pill.panel, "idle" + suffix)
                pill.show(on: screen) { 0 }
                try await capture(pill.panel, "quiet" + suffix)
                pill.show(on: screen) {
                    0.078 + 0.069 * sin(Float(ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: 5)) * 24)
                }
                try await capture(pill.panel, "recording" + suffix)
                pill.transcribing()
                try await capture(pill.panel, "transcribing" + suffix)
                pill.pasted()
                try await capture(pill.panel, "pasted" + suffix, delay: 360)
                pill.hide(failure: "Copy from Recent")
                try await capture(pill.panel, "blocked" + suffix)
                pill.hide(failure: "Check Sotto")
                try await capture(pill.panel, "error" + suffix)
                pill.previewAccessibility()
                pill.show(on: screen) { 0.1 }
                try await capture(pill.panel, "reduced" + suffix)
                pill.hide()
                try await Task.sleep(for: .milliseconds(260))
                guard !pill.panel.isVisible else { throw Problem("Idle pill is still visible.") }
            }
        } catch {
            print(error)
            exit(1)
        }
        NSApp.terminate(nil)
    }

    private func capture(_ window: NSWindow?, _ name: String, delay: Int = 560) async throws {
        try await Task.sleep(for: .milliseconds(delay))
        let content = try await SCShareableContent.currentProcess
        guard let window, let source = content.windows.first(where: { $0.windowID == window.windowNumber }) else {
            throw Problem("Missing window for \(name)")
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
        let data = bitmap.representation(using: .png, properties: [:])!
        try data.write(to: URL(filePath: CommandLine.arguments[2]).appending(path: name + ".png"))
        print(name, image.width, image.height)
    }
}
#endif
