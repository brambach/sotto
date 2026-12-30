import AppKit
import SottoCore

struct Shortcut: Codable, Equatable {
    var code: Int64
    var flags: UInt64
    var label: String
    static let globe = Shortcut(code: 63, flags: 0, label: "fn")
    static let mask: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    static func custom(_ event: NSEvent) -> Shortcut? {
        guard let cg = event.cgEvent, let key = event.charactersIgnoringModifiers?.uppercased(),
              !key.isEmpty else { return nil }
        let flags = cg.flags.intersection(mask)
        guard !flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty else { return nil }
        let glyphs: [(CGEventFlags, String)] = [
            (.maskControl, "⌃"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskCommand, "⌘")
        ]
        let prefix = glyphs.filter { flags.contains($0.0) }.map(\.1).joined()
        let special: [UInt16: String] = [49: "Space", 36: "Return", 48: "Tab", 51: "Delete",
                                       123: "←", 124: "→", 125: "↓", 126: "↑"]
        return Shortcut(code: Int64(event.keyCode), flags: flags.rawValue,
                        label: prefix + (special[event.keyCode] ?? key))
    }
}

@MainActor
final class KeyListener {
    var shortcut = Shortcut.globe { didSet { pressed = false } }
    var toggle = false
    var paused = false
    var handle: (KeyGesture.Action) -> Void = { _ in }
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var gesture = KeyGesture()
    private var pressed = false

    func start() -> Bool {
        if let tap {
            if CFMachPortIsValid(tap) {
                if CGEvent.tapIsEnabled(tap: tap) { return true }
                CGEvent.tapEnable(tap: tap, enable: true)
                if CGEvent.tapIsEnabled(tap: tap) { return true }
            }
            stop()
        }
        let mask = [CGEventType.flagsChanged, .keyDown, .keyUp].reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                let listener = Unmanaged<KeyListener>.fromOpaque(context!).takeUnretainedValue()
                let consumed = MainActor.assumeIsolated { listener.receive(type, event) }
                return consumed ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        tap = port
        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { stop(); return false }
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        guard CFMachPortIsValid(port), CGEvent.tapIsEnabled(tap: port) else { stop(); return false }
        return true
    }

    func stop() {
        pressed = false
        reset()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
    }

    func reset() {
        if let action = gesture.cancel() { handle(action) }
    }

    func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            pressed = false
            reset()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard !paused, event.getIntegerValueField(.eventSourceUserData) != Paste.eventTag else { return false }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyDown && code == 53, let action = gesture.cancel() {
            handle(action)
            return true
        }
        if shortcut == .globe && pressed && type == .keyDown {
            reset()
            return false
        }
        guard code == shortcut.code else { return false }
        let down: Bool
        if shortcut == .globe {
            guard type == .flagsChanged else { return false }
            down = event.flags.contains(.maskSecondaryFn)
        } else {
            guard type == .keyDown || type == .keyUp else { return false }
            down = type == .keyDown
            if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return pressed }
        }
        if down && !pressed && event.flags.intersection(Shortcut.mask).rawValue != shortcut.flags { return false }
        guard down || pressed else { return false }
        guard down != pressed else { return true }
        pressed = down
        let now = ProcessInfo.processInfo.systemUptime
        let action = down ? gesture.down(at: now) : gesture.up(at: now, toggle: toggle)
        if let action { handle(action) }
        return true
    }
}
