import Foundation

extension Words {
    // Automatic rules require plain words both when learning and when applying.
    // Skip mixed case, symbols, code, addresses and words split across lines.
    private static func plain(_ word: Substring) -> Bool {
        (2...24).contains(word.count) && word.unicodeScalars.count <= 48 && word.allSatisfy(\.isLetter)
            && !word.dropFirst().contains(where: \.isUppercase)
    }

    private static let weakContext: Set<String> = [
        "an", "the", "my", "his", "her", "our", "your", "their", "this", "that",
        "of", "to", "in", "at", "as", "by", "on", "for", "from", "and", "or", "with", "is", "was"
    ]

    func learningContext(at i: Int) -> Correction.Context? {
        guard i > 0, connected(i - 1, i) else { return nil }
        let previous = ranges[i - 1], target = ranges[i]
        guard Self.plain(text[previous]), Self.plain(text[target]),
              text[..<previous.lowerBound].last?.isWhitespace != false,
              !text[previous.upperBound..<target.lowerBound].contains(where: \.isNewline)
        else { return nil }
        let suffix = text[target.upperBound...].prefix { !$0.isWhitespace }
        guard suffix.isEmpty || [".", ",", "!", "?"].contains(suffix) else { return nil }
        if Self.weakContext.contains(keys[i - 1]) {
            guard i >= 2, connected(i - 2, i - 1), Self.plain(text[ranges[i - 2]]),
                  text[..<ranges[i - 2].lowerBound].last?.isWhitespace != false,
                  !text[ranges[i - 2].upperBound..<previous.lowerBound].contains(where: \.isNewline)
            else { return nil }
            return .init(before: [keys[i - 2], keys[i - 1]], after: [])
        }
        return .init(before: [keys[i - 1]], after: [])
    }
}

public struct CorrectionLearner: Sendable {
    private static let limit = 100

    private struct Evidence: Sendable {
        let rule: Correction
        let session: UUID
        let time: ContinuousClock.Instant
        var disputed = false

        func concerns(_ edit: Correction) -> Bool {
            guard rule.contexts == edit.contexts else { return false }
            return rule.heard == edit.heard ||
                (rule.heard == edit.replacement.lowercased() && rule.replacement.lowercased() == edit.heard)
        }
    }

    private var pending: [Evidence] = []
    public private(set) var learned: [Correction]

    public init(learned: [Correction] = []) {
        self.learned = Array(learned.prefix(Self.limit))
    }

    public mutating func discardPending() { pending.removeAll() }

    public mutating func forget(_ rule: Correction) {
        learned.removeAll { $0.id == rule.id }
    }

    @discardableResult
    public mutating func observe(original: String, edited: String, session: UUID, using corrector: Corrector,
                                 source: String? = nil,
                                 now: ContinuousClock.Instant = .now) -> Correction? {
        pending.removeAll { $0.time.duration(to: now) >= .seconds(86_400) }
        guard let edit = Self.singleEdit(original, edited), !corrector.protectedWords.contains(edit.heard)
        else { return nil }

        let index = pending.firstIndex { $0.concerns(edit) }
        if let index {
            guard pending[index].session != session, !pending[index].disputed else { return nil }
            guard pending[index].rule.replacement == edit.replacement else {
                pending[index].disputed = true
                return nil
            }
        }
        guard Self.similar(edit.heard, edit.replacement.lowercased()) else { return nil }

        // Only withdraw the rule that actually changed this dictation. Different
        // mishearings of a name can share the same replacement.
        let matching = learned.filter { $0.contexts == edit.contexts && $0.replacement.lowercased() == edit.heard }
        if !matching.isEmpty {
            if let source, source != original, corrector.apply(source) == original,
               let previous = matching.first(where: {
                   $0.heard == edit.replacement.lowercased() && corrector.apply(source, omitting: $0.id) == edited
               }) { forget(previous) }
            return nil
        }
        guard !learned.contains(where: { $0.heard == edit.heard && $0.contexts == edit.contexts }) else { return nil }

        if let index {
            pending.remove(at: index)
            learned.insert(edit, at: 0)
            if learned.count > Self.limit { learned.removeLast() }
            return edit
        }
        if pending.count == 64 { pending.removeFirst() }
        pending.append(Evidence(rule: edit, session: session, time: now))
        return nil
    }

    private static func singleEdit(_ original: String, _ edited: String) -> Correction? {
        guard original.utf8.count <= 4096, edited.utf8.count <= 4096, original != edited else { return nil }
        let before = Words(original), after = Words(edited)
        guard before.ranges.count == after.ranges.count,
              let i = before.ranges.indices.first(where: { original[before.ranges[$0]] != edited[after.ranges[$0]] }),
              let context = before.learningContext(at: i), after.learningContext(at: i) == context,
              let rule = Correction(heard: before.keys[i], replacement: String(edited[after.ranges[i]]), contexts: [context])
        else { return nil }
        // Reject extra edits and any rule that would change a second occurrence.
        guard original.replacingCharacters(in: before.ranges[i], with: rule.replacement) == edited,
              Corrector([], learned: [rule]).apply(original) == edited else { return nil }
        return rule
    }

    private static func similar(_ a: String, _ b: String) -> Bool {
        guard min(a.count, b.count) >= 3 else { return false }
        if a == b { return true }
        // Allow a missing letter, a substitution or a transposition. Skip
        // unfinished words and suffixes typed at the end of a paste.
        guard a.first == b.first, max(a.count, b.count) >= 4, abs(a.count - b.count) <= 1,
              !a.hasPrefix(b), !b.hasPrefix(a) else { return false }
        let left = Array(a), right = Array(b)
        let first = zip(left, right).prefix(while: ==).count
        if left.count != right.count {
            let (short, long) = left.count < right.count ? (left, right) : (right, left)
            return short[first...].elementsEqual(long[(first + 1)...])
        }
        // A new ending often changes the word entirely (Mark to Mary).
        guard first + 1 < left.count else { return false }
        if left[(first + 1)...].elementsEqual(right[(first + 1)...]) { return true }
        return left[first] == right[first + 1] && right[first] == left[first + 1]
            && left[(first + 2)...].elementsEqual(right[(first + 2)...])
    }
}
