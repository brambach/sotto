import AppKit
import SwiftUI
import SottoCore

@main
struct Sotto {
    @MainActor static func main() {
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

final class SetupWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    #if SCREENSHOTS
    let model = Dictation(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    #else
    let model = Dictation()
    #endif
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    var window: NSWindow?
    var correctionWindow: NSWindow?
    var monitoring: Any?
    private var outsideClick: Any?
    private var localClick: Any?
    var check: Timer?
    var preview = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let button = item.button
        button?.sendAction(on: .leftMouseDown)
        button?.target = self
        button?.action = #selector(openMenu)
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        model.teach = { [weak self] entry in self?.showCorrections(entry: entry) }
        model.setup = { [weak self] in self?.showSetup() }
        model.updateStatus = { [weak self] in self?.status() }
        status()
        #if SCREENSHOTS
        if CommandLine.arguments.contains("--screenshots") {
            preview = true
            Task { await screenshots() }
            return
        }
        #endif
        model.refresh()
        monitoring = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let model = self?.model, model.picking else { return event }
            if event.keyCode == 53 { model.picking = false }
            else if let shortcut = Shortcut.custom(event) {
                model.shortcut = shortcut
                model.picking = false
            } else { NSSound.beep() }
            return nil
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sleeping),
            name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sleeping),
            name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(sleeping),
            name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        if !CommandLine.arguments.contains("--background"),
           !UserDefaults.standard.bool(forKey: "setupDone") || !model.ready { showSetup() }
    }

    @objc func sleeping() {
        model.cancel()
        correctionWindow?.close()
    }

    func status() {
        let symbol = model.phase == .recording ? "waveform.circle.fill" :
            (model.message == nil ? "waveform" : "exclamationmark.bubble")
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Sotto")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = model.message ?? "Sotto · \(model.status)"
    }

    @objc func openMenu() {
        if popover.isShown {
            dismissMenu()
            return
        }
        popover.animates = true
        if !preview { model.refresh() }
        guard let button = item.button else { return }
        let controller = NSHostingController(rootView: MenuContent(model: model))
        popover.contentViewController = controller
        // AppKit calculates the arrow position before SwiftUI’s first layout pass.
        popover.contentSize = controller.view.fittingSize
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func dismissMenu() {
        guard popover.isShown else { return }
        popover.animates = false
        popover.close()
    }

    func popoverWillShow(_ notification: Notification) {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appActivated),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] event in
            self?.dismissForOutsideClick(at: event.locationInWindow)
        }
        localClick = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            guard let self, self.popover.isShown else { return event }
            if let bar = self.item.button?.window, event.window === bar {
                // Consume this press so the status button can't open it a second time.
                self.openMenu()
                return nil
            }
            if event.window == nil {
                self.dismissForOutsideClick(at: event.locationInWindow)
            } else if event.window === self.window {
                self.dismissMenu()
            }
            return event
        }
    }

    func dismissForOutsideClick(at point: NSPoint) {
        guard popover.isShown else { return }
        if let button = item.button, let bar = button.window,
           bar.convertToScreen(button.convert(button.bounds, to: nil)).contains(point) { return }
        if popover.contentViewController?.view.window?.frame.contains(point) == true { return }
        dismissMenu()
    }

    @objc private func appActivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        dismissMenu()
    }

    func popoverWillClose(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self,
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        if let localClick { NSEvent.removeMonitor(localClick) }
        outsideClick = nil
        localClick = nil
    }

    func popoverDidClose(_ notification: Notification) {
        model.picking = false
        popover.contentViewController = nil
    }

    func showCorrections(entry: History.Entry? = nil, draft: CorrectionDraft? = nil) {
        dismissMenu()
        let editor = correctionWindow ?? SetupWindow(contentRect: NSRect(x: 0, y: 0, width: 556, height: 548),
                                                       styleMask: [.borderless], backing: .buffered, defer: false)
        editor.isReleasedWhenClosed = false
        editor.delegate = self
        editor.isOpaque = false
        editor.backgroundColor = .clear
        editor.hasShadow = true
        editor.isMovableByWindowBackground = true
        editor.appearance = NSAppearance(named: .darkAqua)
        editor.title = "Sotto corrections"
        let lesson = draft ?? entry.map { CorrectionDraft(entries: model.history.entries, source: $0) }
        editor.contentView = NSHostingView(rootView: CorrectionsView(model: model, draft: lesson) { [weak editor] in
            editor?.close()
        })
        if correctionWindow == nil { editor.center() }
        correctionWindow = editor
        NSApp.activate(ignoringOtherApps: true)
        editor.makeKeyAndOrderFront(nil)
    }

    func showSetup() {
        dismissMenu()
        if !preview { model.refresh() }
        if window == nil {
            let card = SetupWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 456),
                                   styleMask: [.borderless], backing: .buffered, defer: false)
            card.isReleasedWhenClosed = false
            card.delegate = self
            card.isOpaque = false
            card.backgroundColor = .clear
            card.hasShadow = true
            card.isMovableByWindowBackground = true
            card.appearance = NSAppearance(named: .darkAqua)
            card.title = "Set up Sotto"
            card.contentView = NSHostingView(rootView: Onboarding(model: model, close: { [weak self] in
                self?.window?.close()
            }, finish: { [weak self] in
                UserDefaults.standard.set(true, forKey: "setupDone")
                self?.window?.close()
            }))
            card.center()
            window = card
            model.step = model.microphoneAllowed && model.accessible && model.listening ? (model.installed ? 3 : 2) : 1
            model.testing = true
            if !preview {
                check = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.model.refresh() }
                }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if let closing = notification.object as? NSWindow, closing === correctionWindow {
            correctionWindow = nil
            return
        }
        model.cancel()
        check?.invalidate()
        check = nil
        model.testing = false
        window = nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !model.ready || window != nil { showSetup() } else { openMenu() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }
}
