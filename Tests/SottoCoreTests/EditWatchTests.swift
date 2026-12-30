import AppKit
import Testing
import SottoCore
@testable import Sotto

@MainActor
private final class SampleField: EditField {
    var text: String
    var subrole = ""
    var excluded = false
    var canObserve: Bool { !excluded && AppPrivacy.observable(role: kAXTextAreaRole, subrole: subrole) }
    var characterCount: Int? { text.utf16.count }
    var selection: CFRange?
    var reads = [NSRange]()

    init(_ text: String, cursor: Int? = nil) {
        self.text = text
        selection = CFRange(location: cursor ?? text.utf16.count, length: 0)
    }

    func string(in range: CFRange) -> String? {
        let request = NSRange(location: range.location, length: range.length)
        reads.append(request)
        return Range(request, in: text).map { String(text[$0]) }
    }
}

@MainActor
final class EditWatchTests {
    private let name = UUID().uuidString
    private let defaults: UserDefaults
    private let model: Dictation

    init() throws {
        defaults = try #require(UserDefaults(suiteName: name))
        model = Dictation(defaults: defaults)
    }

    isolated deinit { defaults.removePersistentDomain(forName: name) }

    @Test func ignoreSecureAndExcludedBeforeAnyRead() throws {
        let field = SampleField("Call rose.")
        field.subrole = kAXSecureTextFieldSubrole
        #expect(InsertedSpan(field: field, start: 0, original: field.text) == nil)
        field.subrole = ""
        model.excludedApps.insert("example.test.editor")
        let reopened = Dictation(defaults: defaults)
        field.excluded = AppPrivacy.excludes("example.test.editor", additional: reopened.excludedApps)
        #expect(InsertedSpan(field: field, start: 0, original: field.text) == nil)
        #expect(field.reads.isEmpty)
        #expect(AppPrivacy.excludes("com.apple.Passwords", additional: []))
        #expect(AppPrivacy.excludes(nil, additional: []))
        #expect(!AppPrivacy.observable(role: kAXTextFieldRole, subrole: nil))
        #expect(!AppPrivacy.observable(role: kAXButtonRole, subrole: ""))

        field.excluded = false
        let span = try #require(InsertedSpan(field: field, start: 0, original: field.text))
        field.subrole = kAXSecureTextFieldSubrole
        #expect(span.edit(in: field) == nil)
        #expect(field.reads.count == 1)
    }

    @Test func confirmedSelectionAndBackspaceTeachOnlyTheInsertedSpan() throws {
        let sentence = "Call rose and bring a rose."
        let prefix = "🌻 "
        let start = prefix.utf16.count
        let now = Date()
        for backspace in [true, false] {
            let field = SampleField(prefix + sentence + " End.", cursor: start + sentence.utf16.count)
            let span = try #require(InsertedSpan(field: field, start: start, original: sentence))
            if backspace {
                for piece in ["ros", "ro", "r", "", "R", "Ro", "Ros"] {
                    field.text = prefix + "Call " + piece + " and bring a rose. End."
                    field.selection = CFRange(location: start + 5 + piece.count, length: 0)
                    #expect(span.continues(in: field))
                }
            }
            field.text = prefix + "Call Rose and bring a rose. End."
            field.selection = CFRange(location: start + 9, length: 0)
            #expect(span.continues(in: field))
            let edit = try #require(span.edit(in: field))
            model.observeEdit(original: sentence, edited: edit, session: UUID(), now: now)
            #expect(field.reads == Array(repeating: NSRange(location: start, length: sentence.utf16.count), count: 2))
            if backspace { #expect(model.learnedNotice == nil) }
        }
        let rule = try #require(model.learnedNotice)
        #expect(rule.replacement == "Rose")
        #expect(model.corrections.apply(sentence) == "Call Rose and bring a rose.")
        model.forget(rule)
        #expect(model.learnedNotice == nil)
        #expect(model.corrections.apply(sentence) == sentence)
        #expect(Dictation(defaults: defaults).corrections.learned.isEmpty)
    }

    @Test func rejectsLostContinuityStalePastesAndOutsideEdits() throws {
        let field = SampleField("Call Mark")
        #expect(InsertedSpan(field: field, start: 0, original: "Call Mary") == nil)
        let span = try #require(InsertedSpan(field: field, start: 0, original: field.text))
        field.text = ""
        field.selection = CFRange(location: 0, length: 0)
        #expect(!span.continues(in: field))
        field.text = "Call Mark. Another message"
        field.selection = CFRange(location: field.text.utf16.count, length: 0)
        #expect(!span.continues(in: field))
        #expect(span.edit(in: field) == nil)
        let domain = SampleField("Please check book.com", cursor: 17)
        let before = try #require(InsertedSpan(field: domain, start: 0, original: "Please check book"))
        domain.text = "Please check Book.com"
        #expect(before.edit(in: domain) == nil)
        let other = SampleField("Call rose tomorrow.")
        let take = try #require(InsertedSpan(field: other, start: 0, original: other.text))
        other.text = "Call Rose tomorrow."
        other.selection = CFRange(location: 18, length: 0)
        #expect(take.edit(in: other) == nil)
    }

    @Test func quietMarkOnlyForNewRulesAndNeverOnReload() throws {
        let now = Date()
        func learn(_ word: String, at offset: TimeInterval) {
            for _ in 0..<2 {
                model.observeEdit(original: "Call \(word).", edited: "Call \(word.capitalized).",
                                  session: UUID(), now: now.addingTimeInterval(offset))
            }
        }
        learn("rose", at: 0)
        #expect(model.learnedNotice?.replacement == "Rose")
        let reopened = Dictation(defaults: defaults)
        #expect(reopened.learnedNotice == nil)
        #expect(reopened.corrections.learned.count == 1)
        model.acknowledgeLearning()
        learn("jane", at: 90)
        #expect(model.learnedNotice == nil)
        #expect(model.corrections.learned.count == 2)
        learn("dawn", at: 1801)
        #expect(model.learnedNotice?.replacement == "Dawn")
        model.learningEnabled = false
        #expect(model.learnedNotice == nil)
        learn("lily", at: 4000)
        #expect(model.learnedNotice == nil)
        #expect(model.corrections.learned.count == 3)
    }

    @Test func clearRecentDropsUnconfirmedEvidence() {
        model.observeEdit(original: "Call rose.", edited: "Call Rose.", session: UUID())
        model.clearRecent()
        model.observeEdit(original: "Call rose.", edited: "Call Rose.", session: UUID())
        #expect(model.corrections.learned.isEmpty)
    }
}
