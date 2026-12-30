import Foundation

// Match complete words. Keep accents, internal apostrophes and identifiers intact.
// Whitespace can vary, but matches and their context never cross punctuation.
struct Words {
    private static let pattern = try! NSRegularExpression(pattern: #"[\p{L}\p{M}\p{N}_]+(?:['’][\p{L}\p{M}\p{N}_]+)*"#)
    let text: String
    let ranges: [Range<String.Index>]
    let keys: [String]

    init(_ text: String) {
        self.text = text
        let spans = Self.pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }
        ranges = spans
        keys = spans.map { Self.key(String(text[$0])) }
    }

    static func key(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: "’", with: "'")
    }

    func connected(_ left: Int, _ right: Int) -> Bool {
        let between = text[ranges[left].upperBound..<ranges[right].lowerBound]
        return !between.isEmpty && between.allSatisfy(\.isWhitespace)
    }

    func match(_ phrase: [String], at start: Int) -> Range<String.Index>? {
        let end = start + phrase.count
        guard !phrase.isEmpty, end <= keys.count else { return nil }
        for index in start..<end {
            guard keys[index] == phrase[index - start], index == start || connected(index - 1, index) else { return nil }
        }
        let span = ranges[start].lowerBound..<ranges[end - 1].upperBound
        // Don’t rewrite pieces of email addresses, links or hyphenated names.
        let before = text[..<span.lowerBound]
        let segmentStart = before.lastIndex(where: \.isWhitespace) ?? text.startIndex
        let segment = text[segmentStart..<span.lowerBound] + text[span.upperBound...].prefix { !$0.isWhitespace }
        let after = text[span.upperBound...]
        let dotted = before.hasSuffix(".") || (after.hasPrefix(".") && after.dropFirst().first?.isLetter == true)
        guard !dotted, !segment.contains("@"), !segment.contains("/"),
              !text[..<span.lowerBound].hasSuffix("-"), !text[span.upperBound...].hasPrefix("-") else { return nil }
        return span
    }

    func context(at start: Int, count: Int) -> Correction.Context {
        let end = start + count
        // Never infer numbers, addresses or long identifiers as saved context.
        func usable(_ i: Int) -> Bool {
            let word = keys[i]
            return word.count <= 24 && word.allSatisfy { $0.isLetter || $0 == "'" }
                && match([word], at: i) != nil
        }
        var left = start, right = end
        while left > 0 && start - left < 2 && connected(left - 1, left) && usable(left - 1) { left -= 1 }
        while right < keys.count && right - end < 2 && connected(right - 1, right) && usable(right) { right += 1 }
        return .init(before: Array(keys[left..<start]), after: Array(keys[end..<right]))
    }
}

public struct Correction: Codable, Identifiable, Equatable, Sendable {
    public struct Context: Codable, Hashable, Sendable {
        public let before: [String]
        public let after: [String]

        func fits(_ example: Self) -> Bool {
            example.before.suffix(before.count).elementsEqual(before)
                && example.after.starts(with: after)
        }

        public func example(_ replacement: String) -> String {
            (before + [replacement] + after).joined(separator: " ")
        }
    }

    public let id: UUID
    public let heard: String
    public let replacement: String
    public let contexts: [Context]

    public static func normalize(_ phrase: String) -> String {
        Words.key(phrase.split(whereSeparator: \.isWhitespace).joined(separator: " "))
    }

    public func applies(to context: Context) -> Bool {
        contexts.isEmpty || contexts.contains { $0.fits(context) }
    }

    public init?(id: UUID = UUID(), heard: String, replacement: String, contexts: [Context] = []) {
        let key = Self.normalize(heard)
        let output = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !output.isEmpty, !output.contains(where: \.isNewline),
              Words(key).keys.joined(separator: " ") == key else { return nil }
        self.id = id
        self.heard = key
        self.replacement = output
        self.contexts = contexts
    }
}

public struct CorrectionLesson: Sendable {
    public struct Example: Identifiable, Sendable {
        public struct ID: Hashable, Sendable {
            public let entry: UUID
            public let position: Int
        }
        public let id: ID
        public let leading: String
        public let match: String
        public let trailing: String
        public let context: Correction.Context
    }

    public let examples: [Example]

    public init(heard: String, entries: [History.Entry]) {
        let phrase = Correction.normalize(heard).components(separatedBy: " ")
        var found: [Example] = []
        for entry in entries where !heard.isEmpty {
            let words = Words(entry.source)
            var index = 0
            while index < words.keys.count {
                guard let span = words.match(phrase, at: index) else { index += 1; continue }
                let before = words.text[..<span.lowerBound]
                let after = words.text[span.upperBound...]
                let leading = before.suffix(42)
                let trailing = after.prefix(42)
                found.append(Example(id: .init(entry: entry.id, position: index),
                    leading: (leading.startIndex == before.startIndex ? "" : "…") + leading,
                    match: String(words.text[span]),
                    trailing: trailing + (trailing.endIndex == after.endIndex ? "" : "…"),
                    context: words.context(at: index, count: phrase.count)))
                index += phrase.count
            }
        }
        examples = found
    }

    // An empty set of conditions means everywhere. A nil result means the checked
    // and unchecked examples can’t be separated. Never silently broaden that rule.
    public func learn(keeping unchanged: Set<Example.ID>) -> [Correction.Context]? {
        let negatives = examples.filter { unchanged.contains($0.id) }.map(\.context)
        guard !negatives.isEmpty else { return [] }
        var result: [Correction.Context] = []
        for example in examples where !unchanged.contains(example.id) {
            let context = example.context
            if result.contains(where: { $0.fits(context) }) { continue }
            var candidates: [Correction.Context] = []
            for size in 1...4 {
                for left in (0...min(size, context.before.count)).reversed() where size - left <= context.after.count {
                    let choice = Correction.Context(before: Array(context.before.suffix(left)),
                                                    after: Array(context.after.prefix(size - left)))
                    if !negatives.contains(where: choice.fits) { candidates.append(choice) }
                }
                if !candidates.isEmpty { break }
            }
            guard let chosen = candidates.first else { return nil }
            result.removeAll { chosen.fits($0) }
            result.append(chosen)
        }
        return result.isEmpty ? nil : result
    }
}

public struct Corrector: Sendable {
    private struct Rule: Sendable {
        let correction: Correction
        let keys: [String]
        let automatic: Bool
    }
    private let rules: [String: [Rule]]
    let protectedWords: Set<String>

    public init(_ corrections: [Correction], learned: [Correction] = []) {
        let ordered = corrections.map { Rule(correction: $0, keys: $0.heard.components(separatedBy: " "), automatic: false) }
            .sorted { $0.keys.count > $1.keys.count }
        // A manual phrase also protects the examples the user unchecked.
        let protected = Set(ordered.flatMap { $0.keys + Words($0.correction.replacement).keys })
        protectedWords = protected
        let automatic = learned.filter { !protected.contains($0.heard) }
            .map { Rule(correction: $0, keys: [$0.heard], automatic: true) }
        rules = Dictionary(grouping: ordered + automatic, by: { $0.keys[0] })
    }

    private struct Edit {
        let rule: Correction
        let positions: Range<Int>
        let range: Range<String.Index>
    }

    private func edits(_ text: String) -> [Edit] {
        guard !rules.isEmpty else { return [] }
        let words = Words(text)
        var changes: [Edit] = []
        var next: [UUID: Int] = [:]
        for i in words.keys.indices {
            for rule in rules[words.keys[i]] ?? [] {
                let correction = rule.correction
                guard i >= next[correction.id, default: 0],
                      let range = words.match(rule.keys, at: i) else { continue }
                // Advance even on excluded matches, just as we did when collecting examples.
                let end = i + rule.keys.count
                if rule.keys.count > 1 { next[correction.id] = end }
                guard i >= (changes.last?.positions.upperBound ?? 0) else { continue }
                if rule.automatic {
                    guard let context = words.learningContext(at: i), correction.contexts == [context] else { continue }
                } else if !correction.contexts.isEmpty, !correction.applies(to: words.context(at: i, count: rule.keys.count)) {
                    continue
                }
                changes.append(Edit(rule: correction, positions: i..<end, range: range))
            }
        }
        return changes
    }

    public func agrees(with lesson: CorrectionLesson, entries: [History.Entry],
                       keeping: Set<CorrectionLesson.Example.ID>, rule: Correction) -> Bool {
        let length = rule.heard.components(separatedBy: " ").count
        let grouped = Dictionary(grouping: lesson.examples, by: { $0.id.entry })
        for entry in entries {
            guard let examples = grouped[entry.id] else { continue }
            let changes = edits(entry.source)
            var cursor = 0
            for example in examples {
                let start = example.id.position
                while cursor < changes.count, changes[cursor].positions.upperBound <= start { cursor += 1 }
                let change = cursor < changes.count && changes[cursor].positions.lowerBound < start + length
                    ? changes[cursor] : nil
                if keeping.contains(example.id) {
                    if change != nil { return false }
                } else if change?.rule.id != rule.id || change?.positions.lowerBound != start { return false }
            }
        }
        return true
    }

    public func apply(_ text: String) -> String { apply(text, omitting: nil) }

    func apply(_ text: String, omitting id: UUID?) -> String {
        let changes = edits(text)
        if changes.isEmpty { return text }
        var cursor = text.startIndex, result = ""
        for edit in changes where edit.rule.id != id {
            result += text[cursor..<edit.range.lowerBound] + edit.rule.replacement
            cursor = edit.range.upperBound
        }
        return result + text[cursor...]
    }
}
