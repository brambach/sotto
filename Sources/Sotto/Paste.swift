import AppKit
import Carbon.HIToolbox
import SottoCore

@MainActor
protocol PasteDestination {
    var screen: NSScreen? { get }
    var current: Bool { get }
    var selection: CFRange? { get }
    func inserted(_ text: String, at start: Int) -> Bool
}

@MainActor
struct Destination: PasteDestination {
    private let pid: pid_t
    private let element: AXUIElement?
    private let window: AXUIElement?

    private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(element, 0.12)
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }

    private static func focused(_ pid: pid_t, _ key: String) -> AXUIElement? {
        guard let value = attribute(AXUIElementCreateApplication(pid), key),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    init?() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        pid = app.processIdentifier
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.12)
        element = Self.focused(pid, kAXFocusedUIElementAttribute)
        window = Self.focused(pid, kAXFocusedWindowAttribute)
    }

    var screen: NSScreen? {
        guard let window, let display = NSScreen.screens.first,
              let value = Self.attribute(window, kAXPositionAttribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(value as! AXValue, .cgPoint, &point) else { return nil }
        point.y = display.frame.maxY - point.y - 1
        return NSScreen.screens.first { $0.frame.contains(point) }
    }

    var selection: CFRange? {
        guard let element, let value = Self.attribute(element, kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0 else { return nil }
        return range
    }

    func inserted(_ text: String, at start: Int) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let element, let after = selection,
              Paste.caretAdvanced(after, from: start, by: text) else { return false }
        // Only ask for the inserted span. Some editors expose the caret alone.
        var range = CFRange(location: start, length: text.utf16.count)
        guard let parameter = AXValueCreate(.cfRange, &range) else { return false }
        var result: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &result)
        return status == .parameterizedAttributeUnsupported || (result as? String) == text
    }

    var current: Bool {
        guard AXIsProcessTrusted(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
        let activeWindow = Self.focused(pid, kAXFocusedWindowAttribute)
        if let window, let activeWindow, window != activeWindow { return false }
        let now = Self.focused(pid, kAXFocusedUIElementAttribute)
        if let now {
            if Self.attribute(now, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return false }
            if let element, element != now {
                // Browser accessibility trees can replace a node while preserving its identifier.
                guard let window, window == activeWindow,
                      let id = Self.attribute(element, kAXIdentifierAttribute) as? String, !id.isEmpty,
                      id == Self.attribute(now, kAXIdentifierAttribute) as? String else { return false }
            }
        } else if element != nil && (window == nil || window != activeWindow) { return false }
        return true
    }
}

@MainActor
final class Paste {
    static let eventTag: Int64 = 0x534F54544F
    private let board: NSPasteboard
    private let send: (CGEvent) -> Void
    private var saved: Clipboard?
    private var pending: Task<Void, Never>?
    private var feedback: Task<Void, Never>?

    init(board: NSPasteboard = .general, send: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) {
        self.board = board
        self.send = send
    }

    static func caretAdvanced(_ after: CFRange, from start: Int, by text: String) -> Bool {
        after.length == 0 && after.location > start && after.location - start == text.utf16.count
    }

    func restore() {
        feedback?.cancel()
        feedback = nil
        pending?.cancel()
        saved?.restore()
        saved = nil
    }

    static func pasteKey() -> CGKeyCode {
        let source = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return 9 }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue()
        let layout = UnsafeRawPointer(CFDataGetBytePtr(data)!).assumingMemoryBound(to: UCKeyboardLayout.self)
        for code in UInt16(0)...50 {
            var state: UInt32 = 0
            var count = 0
            var output = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8),
                                        UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                        &state, output.count, &count, &output)
            if status == noErr, count == 1, output[0] == 118 || output[0] == 86 { return code }
        }
        return 9
    }

    func insert(_ text: String, into target: any PasteDestination, confirmed: (() -> Void)? = nil) -> Bool {
        restore()
        let code = Self.pasteKey()
        guard target.current, let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false),
              let backup = Clipboard(board, replacingWith: text) else { return false }
        saved = backup
        let start = confirmed == nil ? nil : target.selection?.location
        guard target.current else { restore(); return false }
        for event in [down, up] {
            event.flags = .maskCommand
            event.setIntegerValueField(.eventSourceUserData, value: Self.eventTag)
            send(event)
        }
        if let start, let confirmed {
            feedback = Task {
                for delay in [50, 100, 200] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard !Task.isCancelled else { return }
                    if target.inserted(text, at: start) {
                        confirmed()
                        return
                    }
                }
            }
        }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(750))
            guard !Task.isCancelled else { return }
            self?.restore()
        }
        return true
    }
}
