import AVFoundation
import Testing
@testable import Sotto

@Test func missingPermissionStopsTheShortcut() {
    var stopped = 0
    for status in [AVAuthorizationStatus.notDetermined, .denied, .restricted, .authorized] {
        let access = DictationAccess.check(microphone: status, accessibility: status != .authorized,
                                           start: { Issue.record("Started before both grants"); return true },
                                           stop: { stopped += 1 })
        #expect(access.microphone == status)
        #expect(!access.ready)
        #expect(!access.shortcutFailed)
    }
    #expect(stopped == 4)
}

@Test func shortcutFailureRecoversOnRecheck() {
    var attempts = 0
    func refresh() -> DictationAccess {
        DictationAccess.check(microphone: .authorized, accessibility: true, start: {
            attempts += 1
            return attempts > 1
        }, stop: { Issue.record("Stopped despite both grants") })
    }
    let failed = refresh()
    #expect(failed.shortcutFailed)
    #expect(!failed.ready)
    let recovered = refresh()
    #expect(!recovered.shortcutFailed)
    #expect(recovered.ready)
}
