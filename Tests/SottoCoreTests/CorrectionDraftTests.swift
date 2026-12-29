import Foundation
import Testing
import SottoCore
@testable import Sotto

@MainActor private func makeDraft(_ text: String, _ heard: String, _ replacement: String) -> CorrectionDraft {
    let entry = History.Entry(source: text, text: text)
    let draft = CorrectionDraft(entries: [entry], source: entry)
    draft.heard = heard
    draft.replacement = replacement
    return draft
}

@Test @MainActor func previewPersistsOnlyApprovedContext() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let store = CorrectionStore(defaults: defaults)
    let draft = makeDraft("Please call rose after lunch.", "rose", "Rose")
    #expect(!draft.addException("Not a match."))
    #expect(draft.addException("Bring a rose for dinner."))
    draft.heard = " ROSE  "
    #expect(draft.preview([]) == "Please call Rose after lunch.")
    let rule = try #require(draft.candidate)
    #expect(rule.contexts.map { $0.example(rule.replacement) } == ["call Rose"])
    store.save(rule)
    let restored = CorrectionStore(defaults: defaults)
    #expect(restored.rules == [rule])
    #expect(restored.apply("Call rose and bring a rose.") == "Call Rose and bring a rose.")
    #expect(restored.apply("Tell rose tomorrow.") == "Tell rose tomorrow.")
    let edit = CorrectionDraft(entries: [], rule: rule)
    edit.replacement = "Rosie"
    #expect(edit.candidate?.contexts == rule.contexts)
    store.remove(rule)
    #expect(CorrectionStore(defaults: defaults).rules.isEmpty)
}

@Test @MainActor func ambiguousEditsNeverBroaden() throws {
    let draft = makeDraft("Call rose and bring a rose.", "rose", "Rose")
    draft.change(try #require(draft.lesson.examples.last), to: false)
    draft.heard = "rose "
    #expect(draft.preview([]) == "Call Rose and bring a rose.")
    #expect(draft.addException("Call rose and bring a rose."))
    #expect(draft.problem([]) != nil)
    #expect(draft.candidate == nil)
}

@Test @MainActor func noSilentOverlap() throws {
    let draft = makeDraft("Ha ha ha ha.", "ha ha", "X")
    draft.change(try #require(draft.lesson.examples.first), to: false)
    #expect(draft.preview([]) == "Ha ha X.")
    let other = try #require(Correction(heard: "new york", replacement: "NYC"))
    let shadowed = makeDraft("In New York.", "new", "fresh")
    #expect(shadowed.problem([other]) != nil)
    #expect(shadowed.preview([other]) == nil)
}

@Test @MainActor func contextDoesNotLearnAccountNumbers() {
    let draft = makeDraft("205792 rose", "rose", "Rose")
    #expect(draft.addException("314737 rose"))
    #expect(draft.candidate == nil)
}
