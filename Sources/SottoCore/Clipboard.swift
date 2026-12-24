import AppKit

@MainActor
public final class Clipboard {
    private let board: NSPasteboard
    private let original: [NSPasteboardItem]
    private let change: Int

    public init?(_ board: NSPasteboard, replacingWith text: String) {
        guard board.accessBehavior != .alwaysDeny else { return nil }
        let initial = board.changeCount
        var copies = [NSPasteboardItem]()
        let items = board.pasteboardItems
        guard items != nil || board.types?.isEmpty == true else { return nil }
        for item in items ?? [] {
            let copy = NSPasteboardItem()
            for type in item.types {
                let marker = type.rawValue.hasPrefix("org.nspasteboard.")
                guard let data = item.data(forType: type) ?? (marker ? Data() : nil) else { continue }
                guard copy.setData(data, forType: type) else { return nil }
            }
            guard !copy.types.isEmpty else { return nil }
            copies.append(copy)
        }
        guard initial == board.changeCount else { return nil }
        self.board = board
        original = copies
        board.prepareForNewContents(with: .currentHostOnly)
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        let written = board.writeObjects([item])
        change = board.changeCount
        if !written {
            restore()
            return nil
        }
    }

    public func restore() {
        guard board.changeCount == change else { return }
        board.prepareForNewContents(with: .currentHostOnly)
        if !original.isEmpty { board.writeObjects(original) }
    }
}
