import Foundation
import Observation
import SottoCore

@MainActor @Observable
final class CorrectionStore {
    private let defaults: UserDefaults
    private let key = "spellingCorrections"
    private let learnedKey = "learnedSpellings"
    private(set) var rules: [Correction]
    var learned: [Correction] { learner.learned }
    var learningEnabled: Bool {
        didSet {
            defaults.set(learningEnabled, forKey: "learningEnabled")
            if !learningEnabled { learner.discardPending() }
            refresh()
        }
    }
    private var learner: CorrectionLearner {
        didSet {
            if oldValue.learned != learned {
                persist(learned, key: learnedKey)
                refresh()
            }
        }
    }
    @ObservationIgnored private var corrector = Corrector([])

    init(defaults: UserDefaults = .standard) {
        func load(_ key: String) -> [Correction] {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Correction].self, from: $0) } ?? []
        }
        self.defaults = defaults
        rules = load(key)
        learner = CorrectionLearner(learned: load(learnedKey))
        learningEnabled = defaults.object(forKey: "learningEnabled") as? Bool ?? true
        refresh()
    }

    func apply(_ source: String) -> String { corrector.apply(source) }

    @discardableResult
    func observe(original: String, edited: String, session: UUID, source: String? = nil) -> Correction? {
        guard learningEnabled else { return nil }
        return learner.observe(original: original, edited: edited, session: session, using: corrector, source: source)
    }

    func discardPending() { learner.discardPending() }

    func forget(_ rule: Correction) { learner.forget(rule) }

    func save(_ correction: Correction) {
        var updated = rules.filter { $0.id != correction.id && $0.heard != correction.heard }
        updated.insert(correction, at: 0)
        replace(with: updated)
    }

    func remove(_ rule: Correction) { replace(with: rules.filter { $0.id != rule.id }) }

    private func replace(with updated: [Correction]) {
        rules = updated
        learner.discardPending()
        persist(rules, key: key)
        refresh()
    }

    private func refresh() {
        corrector = Corrector(rules, learned: learningEnabled ? learned : [])
    }

    private func persist(_ rules: [Correction], key: String) {
        if rules.isEmpty { defaults.removeObject(forKey: key) }
        else { defaults.set(try? JSONEncoder().encode(rules), forKey: key) }
    }
}

// Only the approved spelling and its short context go to defaults. Draft examples
// live for one editor session and never enter Recent or the clipboard on their own.
@MainActor @Observable
final class CorrectionDraft: Identifiable {
    let id: UUID
    let original: Correction?
    let source: History.Entry?
    private var samples: [History.Entry]
    var heard: String {
        didSet {
            if Correction.normalize(oldValue) != Correction.normalize(heard) { resetExamples() }
        }
    }
    var replacement: String
    private(set) var lesson: CorrectionLesson
    private(set) var unchanged: Set<CorrectionLesson.Example.ID> = []
    private var adjusted = false
    private var exceptions = Set<UUID>()

    init(entries: [History.Entry], source: History.Entry? = nil, rule: Correction? = nil) {
        self.id = rule?.id ?? UUID()
        self.original = rule
        self.source = source
        self.samples = entries
        self.heard = rule?.heard ?? ""
        self.replacement = rule?.replacement ?? ""
        self.lesson = CorrectionLesson(heard: rule?.heard ?? "", entries: entries)
        resetExamples()
    }

    private func resetExamples() {
        adjusted = false
        lesson = CorrectionLesson(heard: heard, entries: samples)
        unchanged = Set(lesson.examples.filter { exceptions.contains($0.id.entry) }.map(\.id))
        if !unchanged.isEmpty { adjusted = true }
        if let original, original.heard == Correction.normalize(heard) {
            for example in lesson.examples where !original.applies(to: example.context) {
                unchanged.insert(example.id)
            }
        }
    }

    func change(_ example: CorrectionLesson.Example, to checked: Bool) {
        adjusted = true
        if checked { unchanged.remove(example.id) }
        else { unchanged.insert(example.id) }
    }

    func addException(_ text: String) -> Bool {
        let entry = History.Entry(source: text, text: text)
        let matches = CorrectionLesson(heard: heard, entries: [entry]).examples
        guard !matches.isEmpty else { return false }
        exceptions.insert(entry.id)
        samples.insert(entry, at: 0)
        lesson = CorrectionLesson(heard: heard, entries: samples)
        for match in matches { change(match, to: false) }
        return true
    }

    var contexts: [Correction.Context]? {
        if !adjusted, let original, original.heard == Correction.normalize(heard) { return original.contexts }
        return lesson.learn(keeping: unchanged)
    }

    var candidate: Correction? {
        guard let contexts else { return nil }
        return Correction(id: id, heard: heard, replacement: replacement, contexts: contexts)
    }

    func problem(_ rules: [Correction]) -> String? {
        if rules.contains(where: { $0.heard == Correction.normalize(heard) && $0.id != id }) {
            return "You’ve already saved this phrase."
        }
        if contexts == nil {
            if unchanged.count == lesson.examples.count { return "Choose at least one example to change." }
            return "Sotto can’t tell these uses apart. Select a longer phrase or change the examples."
        }
        guard let candidate else {
            return "Enter the words Sotto heard and how to write them. Use words and spaces on the left."
        }
        let corrector = Corrector([candidate] + rules.filter { $0.id != id })
        guard corrector.agrees(with: lesson, entries: samples, keeping: unchanged, rule: candidate) else {
            return "A saved correction overlaps these words. Edit that correction or choose a longer phrase."
        }
        return nil
    }

    func preview(_ rules: [Correction], learned: [Correction] = []) -> String? {
        guard let source, let candidate, problem(rules) == nil else { return nil }
        let next = [candidate] + rules.filter { $0.id != id }
        return Corrector(next, learned: learned).apply(source.source)
    }
}
