import Foundation
import Testing
@testable import SottoCore

private func lesson(_ text: String) -> CorrectionLesson {
    CorrectionLesson(heard: "rose", entries: [.init(source: text, text: text)])
}

@Test func checkedOccurrenceStaysUnchangedWithinOneSentence() throws {
    let text = "Call rose and bring a rose."
    let sample = lesson(text)
    try #require(sample.examples.count == 2)
    let contexts = try #require(sample.learn(keeping: [sample.examples[1].id]))
    let rule = try #require(Correction(heard: "rose", replacement: "Rose", contexts: contexts))
    #expect(sample.examples.map { rule.applies(to: $0.context) } == [true, false])
    #expect(Corrector([rule]).apply(text) == "Call Rose and bring a rose.")
    #expect(Corrector([rule]).apply("Please call rose. Call, rose.") == "Please call Rose. Call, rose.")
}

@Test func learnsOnlyTheNeighborsNeededToDistinguishExamples() throws {
    let cases: [(String, [String], [String])] = [
        ("See rose today. See rose bloom.", [], ["today"]),
        ("Ask for rose. Pay for rose.", ["ask", "for"], []),
        ("Rose is waiting. Rose is blooming.", [], ["is", "waiting"]),
        ("Call rose today. Call rose tomorrow. Buy rose today.", ["call"], ["today"])
    ]
    for (text, before, after) in cases {
        let sample = lesson(text)
        let keep = Set(sample.examples.dropFirst().map(\.id))
        let contexts = try #require(sample.learn(keeping: keep))
        #expect(contexts == [Correction.Context(before: before, after: after)], "\(text)")
    }
}

@Test func ambiguousOrAllCheckedExamplesCannotProduceAGlobalRule() throws {
    let sample = lesson("A rose. A rose.")
    try #require(sample.examples.count == 2)
    #expect(sample.learn(keeping: [sample.examples[0].id]) == nil)
    #expect(sample.learn(keeping: Set(sample.examples.map(\.id))) == nil)
}

@Test func noCheckedExamplesAllowsCorrectionEverywhere() throws {
    for sample in [lesson("Call rose."), lesson("No matches.")] {
        let contexts = try #require(sample.learn(keeping: []))
        #expect(contexts.isEmpty)
        let rule = try #require(Correction(heard: "rose", replacement: "Rose", contexts: contexts))
        #expect(Corrector([rule]).apply("A rose, rose!") == "A Rose, Rose!")
    }
}

@Test func longestWholePhraseWinsWithoutRewritingItsOutput() throws {
    let short = try #require(Correction(heard: "new", replacement: "fresh"))
    let long = try #require(Correction(heard: " New  York ", replacement: "NYC"))
    let next = try #require(Correction(heard: "NYC", replacement: "city"))
    let corrector = Corrector([short, long, next])
    #expect(corrector.apply("NEW\tYork, NYC! new news renewed.") == "NYC, city! fresh news renewed.")
    #expect(corrector.apply("new, York. new Yorker") == "fresh, York. fresh Yorker")
}

@Test func apostropheStylesMatchButAccentsAndPossessivesMatter() throws {
    let name = try #require(Correction(heard: "o'neil", replacement: "O’Neill"))
    let drink = try #require(Correction(heard: "café", replacement: "coffee"))
    let corrector = Corrector([name, drink])
    #expect(corrector.apply("O’Neil, o'neil, o'neil’s") == "O’Neill, O’Neill, o'neil’s")
    #expect(corrector.apply("CAFÉ cafe cafe\u{301}") == "coffee cafe coffee")
}

@Test func lessonAndCorrectorSkipLinksEmailsAndIdentifiers() throws {
    let protected = "www.rose.dev rose.com https://rose.dev/rose rose@rose.dev rose_id rose2 wild-rose rose-gold"
    let text = "\(protected) (rose)!"
    let rule = try #require(Correction(heard: "rose", replacement: "Rose"))
    #expect(lesson(text).examples.map(\.match) == ["rose"])
    #expect(Corrector([rule]).apply(text) == "\(protected) (Rose)!")
}

@Test func savedCorrectionRetainsIdentityAndContext() throws {
    let context = Correction.Context(before: ["call"], after: ["today"])
    let rule = try #require(Correction(heard: "rose", replacement: "Rose", contexts: [context]))
    let data = try JSONEncoder().encode(rule)
    let decoded = try JSONDecoder().decode(Correction.self, from: data)
    #expect(decoded == rule)
    #expect(Corrector([decoded]).apply("Call rose today. Call rose later.") == "Call Rose today. Call rose later.")
}

@Test func historyKeepsTenOriginalsPairedWithTheirDisplayedText() {
    var history = History()
    for index in 1...11 {
        history.insert("Rose \(index)", source: "rose \(index)")
    }
    let newest = (2...11).reversed()
    #expect(history.items == newest.map { "Rose \($0)" })
    #expect(history.entries.map(\.source) == newest.map { "rose \($0)" })
    let sample = CorrectionLesson(heard: "rose", entries: history.entries)
    #expect(sample.examples.map(\.match) == Array(repeating: "rose", count: 10))
    #expect(sample.examples.map(\.id.entry) == history.entries.map(\.id))
}
