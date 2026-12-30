import Foundation
import Testing
@testable import SottoCore
@testable import Sotto

@MainActor
final class LearningTests {
    private let name = UUID().uuidString
    private let defaults: UserDefaults
    private let store: CorrectionStore

    init() throws {
        defaults = try #require(UserDefaults(suiteName: name))
        store = CorrectionStore(defaults: defaults)
    }

    isolated deinit { defaults.removePersistentDomain(forName: name) }

    private func repeatEdit(_ original: String, _ edited: String) {
        for _ in 0..<2 { store.observe(original: original, edited: edited, session: UUID()) }
    }

    @Test func requiresTwoDictationsWithTheSameNeighbor() throws {
        let session = UUID()
        for _ in 0..<2 {
            store.observe(original: "Call rose and bring a rose.", edited: "Call Rose and bring a rose.", session: session)
        }
        store.observe(original: "Ask rose.", edited: "Ask Rose.", session: UUID())
        #expect(store.learned.isEmpty)
        #expect(defaults.persistentDomain(forName: name)?.isEmpty != false)

        let rule = try #require(store.observe(original: "Please call rose today.", edited: "Please call Rose today.", session: UUID()))
        #expect(store.rules.isEmpty)
        #expect(store.learned == [rule])
        #expect(rule.contexts.map { $0.example(rule.replacement) } == ["call Rose"])
        #expect(store.apply("Call rose and bring a rose.") == "Call Rose and bring a rose.")
        #expect(store.apply("Ask rose. Call, rose. Call\nrose.") == "Ask rose. Call, rose. Call\nrose.")
        let saved = try #require(defaults.data(forKey: "learnedSpellings"))
        #expect(try JSONDecoder().decode([Correction].self, from: saved) == [rule])
        #expect(!String(decoding: saved, as: UTF8.self).contains("today"))
    }

    @Test func spellingFixSurvivesReloadAndUndo() throws {
        repeatEdit("Please ask Jon.", "Please ask John.")
        let reloaded = CorrectionStore(defaults: defaults)
        let rule = try #require(reloaded.learned.first)
        #expect(reloaded.apply("Ask Jon and call Jon.") == "Ask John and call Jon.")
        reloaded.forget(rule)
        #expect(reloaded.apply("Ask Jon.") == "Ask Jon.")
        #expect(CorrectionStore(defaults: defaults).learned.isEmpty)
    }

    @Test func optOutSuspendsOnlyAutomaticRulesAndClearsPendingEvidence() throws {
        #expect(store.learningEnabled)
        store.save(try #require(Correction(heard: "appt", replacement: "appointment")))
        repeatEdit("Call rose.", "Call Rose.")
        store.observe(original: "Ask Jon.", edited: "Ask John.", session: UUID())
        store.learningEnabled = false
        repeatEdit("Tell brice.", "Tell Bryce.")
        let reloaded = CorrectionStore(defaults: defaults)
        #expect(!reloaded.learningEnabled)
        for current in [store, reloaded] {
            #expect(current.apply("Call rose. Appt.") == "Call rose. appointment.")
            current.learningEnabled = true
            current.observe(original: "Ask Jon.", edited: "Ask John.", session: UUID())
            #expect(current.apply("Call rose. Ask Jon. Tell brice.") == "Call Rose. Ask Jon. Tell brice.")
        }
    }

    @Test func manualRulesProtectTheirExceptionsEvenInsideAPhrase() throws {
        repeatEdit("Call rose.", "Call Rose.")
        let please = Correction.Context(before: ["please"], after: [])
        let rule = try #require(Correction(heard: "call rose", replacement: "call Rosie", contexts: [please]))
        store.save(rule)
        #expect(store.apply("Please call rose. Call rose.") == "Please call Rosie. Call rose.")
        let restored = CorrectionStore(defaults: defaults)
        #expect(restored.apply("Call rose.") == "Call rose.")
        restored.forget(try #require(restored.learned.first))
        for _ in 0..<2 { restored.observe(original: "Call rose.", edited: "Call Rose.", session: UUID()) }
        #expect(restored.learned.isEmpty)
        #expect(restored.rules == [rule])
    }

    @Test func contradictoryEditsBlockPromotion() {
        for name in ["Rose", "Rosa", "Rose", "Rose"] {
            store.observe(original: "Call rose.", edited: "Call \(name).", session: UUID())
        }
        store.observe(original: "Ask Jon.", edited: "Ask John.", session: UUID())
        store.observe(original: "Ask John.", edited: "Ask Jon.", session: UUID())
        repeatEdit("Ask Jon.", "Ask John.")
        repeatEdit("Ask John.", "Ask Jon.")
        for name in ["Rose", "Juliet", "Rose", "Rose"] {
            store.observe(original: "Ask rose.", edited: "Ask \(name).", session: UUID())
        }
        #expect(store.learned.isEmpty)
    }

    @Test func correctingAnAutomaticSpellingBackWithdrawsIt() {
        repeatEdit("Call rose.", "Call Rose.")
        #expect(store.learned.count == 1)
        store.observe(original: "Call Rose.", edited: "Call rose.", session: UUID(), source: "Call rose.")
        #expect(store.learned.isEmpty)
        #expect(CorrectionStore(defaults: defaults).learned.isEmpty)
    }

    @Test func ignoresRewritesAdditionsAndAmbiguity() {
        for (original, edited) in [
            ("rose", "Rose"), ("Call rose.", "Call rose."), ("Call rose.", "Call Jack."),
            ("Call rose.", "Call Rose!"), ("Call rose.", "Call Rose tomorrow."), ("Call rose", "Call roses"),
            ("Call rose.", "Text Rose."), ("Call rose.", "Call  Rose."), ("Call rose.", "Call."),
            ("Call rose. Call rose.", "Call Rose. Call rose."), ("Call, rose.", "Call, Rose."),
            ("Call rose.", "Call roSe."), ("Call rose.", "Call ROSE."), ("42 rose.", "42 Rose.")
        ] {
            repeatEdit(original, edited)
            #expect(store.learned.isEmpty, "\(original) to \(edited)")
        }
    }

    @Test func protectsIdentifiersAtObservationAndApplication() {
        let text = [
            "Call rose@site.org", "Call rose.dev", "Call https://rose.org", "Call @rose", "Call #rose",
            "Call rose_id", "Call rose2", "Call rose()", "Call rose-gold", "Call rose’s", "Call rose/foo",
            "Call rose=value", "Call rose42", "Call roseToken", "CallToken rose", "account.call rose"
        ]
        for phrase in text { repeatEdit(phrase, phrase.replacingOccurrences(of: "rose", with: "Rose")) }
        #expect(store.learned.isEmpty)
        repeatEdit("Call rose.", "Call Rose.")
        #expect(store.learned.count == 1)
        for phrase in text + ["Call ROSE.", "Call rOse."] { #expect(store.apply(phrase) == phrase) }
    }

    @Test func nearbyRewritesAndCommonArticles() {
        repeatEdit("Pack the coat.", "Pack the cart.")
        repeatEdit("Call Mark", "Call Mary")
        #expect(store.learned.isEmpty)
        repeatEdit("Find the rose.", "Find the Rose.")
        #expect(store.apply("Find the rose. Bring the rose.") == "Find the Rose. Bring the rose.")
    }

    @Test func onlyWithdrawTheSpellingActuallyApplied() {
        repeatEdit("Call Jon.", "Call John.")
        repeatEdit("Call Jhon.", "Call John.")
        #expect(store.learned.count == 2)
        store.observe(original: "Call John.", edited: "Call Joan.", session: UUID(), source: "Call John.")
        #expect(store.learned.count == 2)
        store.observe(original: "Call John.", edited: "Call Jon.", session: UUID(), source: "Call Jon.")
        #expect(store.learned.map(\.heard) == ["jhon"])
    }

    @Test func previewKeepsOtherLearnedWords() throws {
        repeatEdit("Call Jon.", "Call John.")
        let source = History.Entry(source: "Call Jon and tom.", text: "Call John and tom.")
        let draft = CorrectionDraft(entries: [source], source: source)
        draft.heard = "tom"
        draft.replacement = "Tom"
        let preview = draft.preview(store.rules, learned: store.learned)
        store.save(try #require(draft.candidate))
        #expect(preview == "Call John and Tom.")
        #expect(preview == store.apply(source.source))
    }

    @Test func pendingEvidenceExpiresAndIsBounded() {
        let now = ContinuousClock.now
        for stale in [true, false] {
            var learner = CorrectionLearner()
            let corrector = Corrector([])
            learner.observe(original: "Call rose.", edited: "Call Rose.", session: UUID(), using: corrector, now: now)
            if !stale {
                for i in 1...64 {
                    let context = "ask" + String(repeating: "a", count: i / 10) + String(repeating: "b", count: i % 10)
                    learner.observe(original: "\(context) rose", edited: "\(context) Rose", session: UUID(), using: corrector, now: now)
                }
            }
            learner.observe(original: "Call rose.", edited: "Call Rose.", session: UUID(), using: corrector,
                            now: stale ? now.advanced(by: .seconds(86_400)) : now)
            #expect(learner.learned.isEmpty)
        }
    }
}
