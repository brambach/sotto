import AppKit
import Testing
@testable import SottoCore

@Test func holdAndAutoRepeat() {
    var keys = KeyGesture()
    #expect(keys.down(at: 1) == .start)
    #expect(keys.down(at: 1.1) == nil)
    #expect(keys.up(at: 1.6, toggle: true) == .stop)
    #expect(keys.up(at: 1.7, toggle: true) == nil)
    #expect(keys.down(at: 2) == .start)
    #expect(keys.up(at: 2.1, toggle: false) == .stop)
}

@Test func tapTwiceToToggle() {
    var keys = KeyGesture()
    #expect(keys.down(at: 1) == .start)
    #expect(keys.up(at: 1.1, toggle: true) == nil)
    #expect(keys.down(at: 4) == .stop)
    #expect(keys.up(at: 4.1, toggle: true) == nil)
    #expect(keys.cancel() == nil)
}

@Test func cancelWhileLatched() {
    var keys = KeyGesture()
    _ = keys.down(at: 1)
    _ = keys.up(at: 1.1, toggle: true)
    #expect(keys.cancel() == .cancel)
    #expect(keys.down(at: 1.5) == .start)
    #expect(keys.cancel() == .cancel)
    #expect(keys.up(at: 1.9, toggle: false) == nil)
}

@Test func cleanupPreservesWords() {
    #expect(Cleanup.stripFillers("Um, I, uh, said hello.") == "I, said hello.")
    #expect(Cleanup.stripFillers("Umm... This is umami, not uh-oh.") == "This is umami, not uh-oh.")
    #expect(Cleanup.stripFillers("Um, erm...") == "")
    #expect(Cleanup.stripFillers("plum résumé ああ") == "plum résumé ああ")
}

@Test func tenRecentTranscripts() {
    var history = History()
    for index in 1...13 { history.insert(String(index)) }
    history.insert("")
    #expect(history.items == (4...13).reversed().map(String.init))
}

@Test func timeouts() {
    #expect(IdleTimeout.allCases.map(\.rawValue) == [300, 900, 3600, 0])
}

@Test @MainActor func restoresEveryItemAndType() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let first = NSPasteboardItem()
    let second = NSPasteboardItem()
    let custom = NSPasteboard.PasteboardType("org.test.binary")
    first.setString("alpha", forType: .string)
    first.setData(Data([0, 7, 255]), forType: custom)
    second.setString("beta", forType: .string)
    board.writeObjects([first, second])
    let saved = try #require(Clipboard(board, replacingWith: "dictation"))
    #expect(board.string(forType: .string) == "dictation")
    saved.restore()
    #expect(board.pasteboardItems?.map { $0.string(forType: .string) } == ["alpha", "beta"])
    #expect(board.data(forType: custom) == Data([0, 7, 255]))
}

@Test @MainActor func preservesNewCopy() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let saved = try #require(Clipboard(board, replacingWith: "dictation"))
    board.clearContents()
    board.setString("new copy", forType: .string)
    saved.restore()
    #expect(board.string(forType: .string) == "new copy")
}

@Test @MainActor func restoresEmptyBoard() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let saved = try #require(Clipboard(board, replacingWith: "dictation"))
    saved.restore()
    #expect(board.string(forType: .string) == nil)
}

@Test func languageAndMeaning() {
    #expect(Cleanup.stripFillers("eu tenho um carro") == "eu tenho um carro")
    #expect(Cleanup.stripFillers("Wir treffen uns um acht Uhr") == "Wir treffen uns um acht Uhr")
    #expect(Cleanup.stripFillers("I went home, um. Then I slept.") == "I went home. Then I slept.")
    #expect(Cleanup.preservesWords("send it now", "Send it now."))
    #expect(!Cleanup.preservesWords("send it now", "I sent it."))
}

@Test @MainActor func skipsMissingTypeWithoutLosingText() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.declareTypes([.string, .init("org.test.unavailable")], owner: nil)
    board.setString("still here", forType: .string)
    let saved = try #require(Clipboard(board, replacingWith: "dictation"))
    saved.restore()
    #expect(board.string(forType: .string) == "still here")
}

@Test @MainActor func preservesConcealedMarker() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let marker = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    board.declareTypes([.string, marker], owner: nil)
    board.setString("sensitive", forType: .string)
    let saved = try #require(Clipboard(board, replacingWith: "dictation"))
    saved.restore()
    #expect(board.types?.contains(marker) == true)
    #expect(board.string(forType: .string) == "sensitive")
}
