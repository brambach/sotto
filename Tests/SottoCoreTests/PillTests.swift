import AppKit
import Testing
@testable import Sotto

struct PillTests {
    private let start = ContinuousClock.now

    @Test @MainActor func releaseOrdersOutThePanelBeforePaste() {
        _ = NSApplication.shared
        let pill = Pill()
        pill.panel.alphaValue = 0
        defer { pill.hide() }
        pill.show { 0 }
        #expect(pill.panel.isVisible)
        #expect(pill.panel.animationBehavior == .none)
        pill.transcribing()
        #expect(!pill.panel.isVisible)
        pill.awaitConfirmation()
        #expect(!pill.panel.isVisible)
        pill.pasted()
        #expect(!pill.panel.isVisible)

        pill.show { 0 }
        #expect(pill.panel.isVisible)
        pill.hide()
        #expect(!pill.panel.isVisible)
    }

    @Test(arguments: [false, true])
    func fastPasteStaysHidden(confirmed: Bool) throws {
        var pill = PillFeedback()
        pill.handle(.show, at: start)
        #expect(pill.state == .listening)
        #expect(pill.state.width == 96)
        pill.handle(.release, at: start)
        #expect(pill.state == .idle)
        let reveal = try #require(pill.timer)
        #expect(reveal.deadline == start + .milliseconds(500))

        pill.handle(.posted, at: start + .milliseconds(100))
        #expect(pill.state == .idle)
        #expect(pill.timer == nil)
        if confirmed {
            pill.handle(.confirmed, at: start + .milliseconds(150))
            #expect(pill.state == .idle)
        }
        pill.handle(.elapsed(reveal), at: reveal.deadline)
        #expect(pill.state == .idle)
        #expect(pill.timer == nil)
    }

    @Test func slowPasteEndsWithoutWaitingForTheEditor() throws {
        var pill = PillFeedback()
        pill.handle(.show, at: start)
        pill.handle(.release, at: start)
        let reveal = try #require(pill.timer)
        pill.handle(.elapsed(reveal), at: reveal.deadline - .milliseconds(1))
        #expect(pill.state == .idle)
        pill.handle(.elapsed(reveal), at: reveal.deadline)
        #expect(pill.state == .processing)
        #expect(pill.state.width == PillFeedback.State.listening.width)
        #expect(pill.state.label == "Transcribing")
        #expect(pill.timer == nil)

        pill.handle(.posted, at: start + .seconds(2))
        #expect(pill.state == .idle)
        #expect(pill.timer == nil)
        pill.handle(.confirmed, at: start + .seconds(3))
        #expect(pill.state == .idle)
    }

    @Test func replyJustAfterALateRevealDoesntFlashOrExtendTheDots() throws {
        var pill = PillFeedback()
        pill.handle(.show, at: start)
        pill.handle(.release, at: start)
        let reveal = try #require(pill.timer)
        let late = reveal.deadline + .milliseconds(400)
        pill.handle(.elapsed(reveal), at: late)
        pill.handle(.posted, at: late + .milliseconds(1))
        #expect(pill.state == .processing)
        let dismiss = try #require(pill.timer)
        #expect(dismiss.deadline == late + .milliseconds(300))
        pill.handle(.confirmed, at: late + .milliseconds(51))
        #expect(pill.timer === dismiss)
        pill.handle(.elapsed(dismiss), at: dismiss.deadline)
        #expect(pill.state == .idle)
        #expect(pill.timer == nil)
    }

    @Test func cancellationAndShortRecordingsLeaveNothingScheduled() throws {
        var pill = PillFeedback()
        pill.handle(.show, at: start)
        pill.handle(.hide(nil), at: start)
        #expect(pill.state == .idle)
        #expect(pill.timer == nil)

        pill.handle(.show, at: start)
        pill.handle(.release, at: start)
        let reveal = try #require(pill.timer)
        pill.handle(.hide(nil), at: start + .milliseconds(20))
        pill.handle(.elapsed(reveal), at: reveal.deadline)
        #expect(pill.state == .idle)
        #expect(pill.timer == nil)
    }

    @Test func failureReplacesPendingFeedbackAndKeepsItsOwnDeadline() throws {
        var pill = PillFeedback()
        pill.handle(.show, at: start)
        pill.handle(.release, at: start)
        let reveal = try #require(pill.timer)
        let failed = start + .milliseconds(100)
        pill.handle(.hide("Copy from Recent"), at: failed)
        let dismiss = try #require(pill.timer)
        #expect(dismiss.deadline == failed + .milliseconds(2100))
        pill.handle(.elapsed(reveal), at: reveal.deadline)
        pill.handle(.confirmed, at: reveal.deadline)
        #expect(pill.state == .error("Copy from Recent"))
        #expect(pill.state.label == "Copy from Recent")
        pill.handle(.elapsed(dismiss), at: dismiss.deadline)
        #expect(pill.state == .idle)
        #expect(pill.timer == nil)
    }

    @Test func lateConfirmationAndOldRevealCantInterruptTheNextTranscription() throws {
        var pill = PillFeedback()
        pill.handle(.show, at: start)
        pill.handle(.release, at: start)
        let old = try #require(pill.timer)
        pill.handle(.posted, at: start + .milliseconds(100))

        pill.handle(.show, at: start + .milliseconds(150))
        pill.handle(.release, at: start + .milliseconds(350))
        let current = try #require(pill.timer)
        pill.handle(.confirmed, at: start + .milliseconds(450))
        pill.handle(.elapsed(old), at: old.deadline)
        #expect(pill.state == .idle)
        #expect(pill.timer === current)
        pill.handle(.elapsed(current), at: current.deadline)
        #expect(pill.state == .processing)
    }

    @Test func oldTimersCantReplaceANewTakeOrDismissItsError() throws {
        var pill = PillFeedback()
        pill.handle(.show, at: start)
        pill.handle(.release, at: start)
        let reveal = try #require(pill.timer)
        pill.handle(.elapsed(reveal), at: reveal.deadline)
        pill.handle(.posted, at: reveal.deadline)
        let dismiss = try #require(pill.timer)

        pill.handle(.show, at: reveal.deadline + .milliseconds(1))
        pill.handle(.confirmed, at: reveal.deadline + .milliseconds(50))
        pill.handle(.elapsed(dismiss), at: dismiss.deadline)
        #expect(pill.state == .listening)
        #expect(pill.timer == nil)

        pill.handle(.hide("Check Sotto"), at: dismiss.deadline)
        let oldError = try #require(pill.timer)
        pill.handle(.show, at: start + .seconds(1))
        pill.handle(.release, at: start + .seconds(1))
        let next = try #require(pill.timer)
        pill.handle(.elapsed(next), at: next.deadline)
        pill.handle(.hide("Copy from Recent"), at: next.deadline)
        let newError = try #require(pill.timer)
        pill.handle(.elapsed(oldError), at: oldError.deadline)
        #expect(pill.state == .error("Copy from Recent"))
        #expect(pill.timer === newError)
    }
}
