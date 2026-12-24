import AppKit
import SwiftUI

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
    let model = Dictation()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    var window: NSWindow?
    var monitoring: Any?
    var check: Timer?
    var preview = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let button = item.button
        button?.target = self
        button?.action = #selector(openMenu)
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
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

    @objc func sleeping() { model.cancel() }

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
            popover.animates = false
            popover.performClose(nil)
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

    func popoverDidClose(_ notification: Notification) {
        model.picking = false
        popover.contentViewController = nil
    }

    func showSetup() {
        popover.performClose(nil)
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
        model.cancel()
        check?.invalidate()
        check = nil
        model.testing = false
        model.testText = ""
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
