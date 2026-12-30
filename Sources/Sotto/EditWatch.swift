import AppKit

@MainActor
protocol EditField {
    var canObserve: Bool { get }
    var characterCount: Int? { get }
    var selection: CFRange? { get }
    func string(in range: CFRange) -> String?
}

extension Destination: EditField {}

// The only coordinates we keep are the insertion and the editor's character count.
// AX uses UTF-16 offsets. Never fetch an entire field to work out what changed.
struct InsertedSpan {
    let start: Int
    let original: String
    let count: Int

    @MainActor
    init?(field: some EditField, start: Int, original: String) {
        let length = original.utf16.count
        guard start >= 0, (1...1024).contains(length), field.canObserve,
              let count = field.characterCount, count >= start, length <= count - start,
              let caret = field.selection, Paste.caretAdvanced(caret, from: start, by: original),
              let text = field.string(in: CFRange(location: start, length: length)),
              text.utf16.elementsEqual(original.utf16) else { return nil }
        self.start = start
        self.original = original
        self.count = count
    }

    // Check every change, including the empty state between sending a message
    // and typing the next one. Only the final, settled edit needs a string.
    @MainActor
    func continues(in field: some EditField) -> Bool {
        guard field.canObserve, let now = field.characterCount, now >= start, let caret = field.selection,
              caret.location > start, caret.length >= 0 else { return false }
        let outside = count - original.utf16.count
        let length = now - outside
        let prefix = original.prefix { !$0.isWhitespace }.utf16.count
        guard length > prefix, length <= original.utf16.count + 2,
              caret.location - start > prefix, caret.location - start <= length else { return false }
        return caret.length <= length - (caret.location - start)
    }

    @MainActor
    func edit(in field: some EditField) -> String? {
        guard field.canObserve, let now = field.characterCount, now >= start, abs(now - count) <= 2,
              let caret = field.selection, caret.length == 0, caret.location > start else { return nil }
        let length = original.utf16.count + (now - count)
        let offset = caret.location - start
        guard offset <= length,
              let text = field.string(in: CFRange(location: start, length: length)), text.utf16.count == length,
              text != original, field.canObserve, field.characterCount == now else { return nil }
        // A cursor in a different word is poor evidence, even if the field changed.
        let prefix = original.commonPrefix(with: text).utf16.count
        guard let cursor = Range(NSRange(location: offset, length: 0), in: text)?.lowerBound,
              offset >= prefix, text[..<cursor].last?.isLetter == true else { return nil }
        let wordStart = text[..<cursor].lastIndex(where: { !$0.isLetter }).map { text.index(after: $0) } ?? text.startIndex
        guard text[..<wordStart].utf16.count <= prefix else { return nil }
        // The last word might be part of a longer identifier outside the paste.
        if count - start > original.utf16.count {
            let suffix = text[cursor...].drop(while: \.isLetter)
            if suffix.isEmpty || suffix == "." { return nil }
        }
        return text
    }
}

@MainActor
final class EditWatch {
    private var observer: AXObserver?
    private var expiry: Task<Void, Never>?
    private var settle: Task<Void, Never>?
    private var read: (() -> Void)?
    private var continuous: (() -> Bool)?

    func start(_ target: Destination, text: String, start: Int, receive: @escaping (String) -> Void) {
        stop()
        guard let element = target.element, let span = InsertedSpan(field: target, start: start, original: text)
        else { return }

        var result: AXObserver?
        guard AXObserverCreate(target.pid, { _, _, name, context in
            guard let context else { return }
            MainActor.assumeIsolated {
                let watch = Unmanaged<EditWatch>.fromOpaque(context).takeUnretainedValue()
                if name as String == kAXValueChangedNotification { watch.changed() }
                else { watch.stop() }
            }
        }, &result) == .success, let observer = result else { return }
        let app = AXUIElementCreateApplication(target.pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for (source, name) in [(element, kAXValueChangedNotification),
                               (app, kAXFocusedUIElementChangedNotification),
                               (app, kAXFocusedWindowChangedNotification)] {
            guard AXObserverAddNotification(observer, source, name as CFString, context) == .success else { return }
        }

        self.observer = observer
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        continuous = { span.continues(in: target) }
        read = {
            if let edited = span.edit(in: target) { receive(edited) }
        }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { self?.stop() }
        }
    }

    private func changed() {
        guard continuous?() == true else { stop(); return }
        settle?.cancel()
        settle = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled, let self else { return }
            let read = self.read
            stop()
            read?()
        }
    }

    func stop() {
        // Detach on the same run loop that owns the unretained callback.
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        continuous = nil
        expiry?.cancel()
        expiry = nil
        settle?.cancel()
        settle = nil
        read = nil
    }

    isolated deinit { stop() }
}
