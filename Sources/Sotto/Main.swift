import AppKit
import SwiftUI
import SottoCore

@main
struct Sotto {
    @MainActor static func main() {
        #if SCREENSHOTS
        guard CommandLine.arguments.dropFirst().first == "--screenshots", CommandLine.arguments.count == 3 else { return }
        #endif
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    #if SCREENSHOTS
    let preview = true
    static let previewSuite = UUID().uuidString
    let model = Dictation(defaults: UserDefaults(suiteName: previewSuite)!)
    #else
    let preview = false
    let model = Dictation()
    #endif
    let item = NSStatusBar.system.statusItem(withLength: 34)
    let popover = NSPopover()
    var window: NSWindow?
    var correctionWindow: NSWindow?
    var settingsWindow: NSWindow?
    private var outsideClick: Any?
    private var localClick: Any?
    var check: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let button = item.button
        button?.sendAction(on: .leftMouseDown)
        button?.target = self
        button?.action = #selector(openMenu)
        popover.behavior = .transient
        installCommands()
        popover.delegate = self
        model.teach = { [weak self] entry in self?.showCorrections(entry: entry) }
        model.setup = { [weak self] in self?.showSetup() }
        model.setupIsKey = { [weak self] in self?.window?.isKeyWindow == true }
        model.updateStatus = { [weak self] in self?.status() }
        status()
        #if SCREENSHOTS
        Task { await screenshots() }
        #else
        model.refresh()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(focusChanged),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        if CommandLine.arguments.contains("--report-permissions") {
            let result = "pid=\(getpid()) AXIsProcessTrusted=\(model.access.accessibility) " +
                "microphoneAuthorized=\(model.access.microphone == .authorized) " +
                "shortcutActive=\(model.access.listening) ready=\(model.ready)\n"
            FileHandle.standardOutput.write(Data(result.utf8))
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sleeping),
            name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sleeping),
            name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(sleeping),
            name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        if !CommandLine.arguments.contains("--background"),
           !UserDefaults.standard.bool(forKey: "setupDone") || !model.ready { showSetup() }
        #endif
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if !preview { model.refreshPermissions() }
    }

    private func watchPermissions() {
        guard !preview, check == nil else { return }
        check = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.refreshPermissions() }
        }
    }

    @objc private func focusChanged(_ notification: Notification) {
        let active = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        model.appChanged(to: active?.processIdentifier)
        if active?.processIdentifier != getpid() { dismissMenu() }
    }

    @objc func sleeping() {
        model.cancel()
        dismissMenu()
        correctionWindow?.close()
    }

    // Accessory apps need an edit menu for the standard text field shortcuts.
    private func installCommands() {
        let commands = NSMenu()
        let app = NSMenu(title: "Sotto")
        commands.addItem(withTitle: "Sotto", action: nil, keyEquivalent: "").submenu = app
        app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: "Quit Sotto", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        commands.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = commands
    }

    func status() {
        let learned = model.phase == .idle && model.message == nil && model.learnedNotice != nil
        let symbol = switch model.phase {
        case .recording: "waveform.circle.fill"
        case .processing: "waveform"
        case .idle: learned ? "waveform.badge.plus" : model.message == nil ? "waveform" : "exclamationmark.circle"
        }
        let summary = learned ? "Learned a spelling. Open Sotto to review it." : model.message ?? model.status
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Sotto, \(summary)")?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "Sotto · \(summary)"
        item.button?.setAccessibilityLabel("Sotto")
        item.button?.setAccessibilityValue(summary)
    }

    @objc func openMenu() {
        if popover.isShown {
            dismissMenu()
            return
        }
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.appearance = model.glassStyle == .dark ? NSAppearance(named: .darkAqua) : NSApp.appearance
        if !preview { model.refresh() }
        guard let button = item.button else { return }
        let controller = NSHostingController(rootView: MenuContent(model: model) { [weak self] in
            self?.showSettings()
        })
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
            } else if event.window?.delegate === self {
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

    func popoverWillClose(_ notification: Notification) {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        if let localClick { NSEvent.removeMonitor(localClick) }
        outsideClick = nil
        localClick = nil
    }

    func popoverDidClose(_ notification: Notification) {
        if model.learnedNotice != nil { model.acknowledgeLearning() }
        popover.contentViewController = nil
    }

    private func makeWindow(_ title: String, width: CGFloat, height: CGFloat) -> NSWindow {
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        panel.title = title
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.tabbingMode = .disallowed
        panel.center()
        return panel
    }

    @objc func showSettings() {
        dismissMenu()
        if !preview { model.refresh() }
        if settingsWindow == nil {
            let settings = makeWindow("Sotto Settings", width: 520, height: 624)
            settings.contentView = NSHostingView(rootView: SettingsView(model: model))
            settingsWindow = settings
            watchPermissions()
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func showCorrections(entry: History.Entry? = nil, draft: CorrectionDraft? = nil) {
        dismissMenu()
        let editor = correctionWindow ?? makeWindow("Corrections", width: 560, height: 560)
        let lesson = draft ?? entry.map { CorrectionDraft(entries: model.history.entries, source: $0) }
        let host = NSHostingView(rootView: CorrectionsView(model: model, draft: lesson) { [weak editor] in
            editor?.close()
        })
        // A SwiftUI List has no useful ideal height for a fixed-size window.
        host.sizingOptions = []
        editor.contentView = host
        correctionWindow = editor
        NSApp.activate(ignoringOtherApps: true)
        editor.makeKeyAndOrderFront(nil)
    }

    func showSetup() {
        dismissMenu()
        if !preview { model.refresh() }
        if window == nil {
            let card = makeWindow("Set Up Sotto", width: 500, height: 450)
            card.contentView = NSHostingView(rootView: Onboarding(model: model, close: { [weak self] in
                self?.window?.close()
            }, finish: { [weak self] in
                if self?.preview == false { UserDefaults.standard.set(true, forKey: "setupDone") }
                self?.window?.close()
            }))
            window = card
            model.step = model.access.ready ? (model.installed ? 3 : 2) : 1
            model.testing = true
            watchPermissions()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        if notification.object as? NSWindow === settingsWindow { model.picking = false }
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        defer {
            if window == nil && settingsWindow == nil {
                check?.invalidate()
                check = nil
            }
        }
        if closing === settingsWindow {
            model.picking = false
            settingsWindow = nil
            return
        }
        if closing === correctionWindow {
            correctionWindow = nil
            return
        }
        guard closing === window else { return }
        model.cancelTest()
        model.testing = false
        window = nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !model.ready || window != nil { showSetup() } else { openMenu() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
        #if SCREENSHOTS
        UserDefaults.standard.removePersistentDomain(forName: Self.previewSuite)
        #endif
    }
}
