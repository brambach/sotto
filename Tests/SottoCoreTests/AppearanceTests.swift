import Foundation
import Testing
@testable import Sotto

@Test @MainActor func appearanceRestoresWithoutChangingDictation() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = Dictation(defaults: defaults)
    #expect(model.glassStyle == .system)
    model.microphoneUID = "Shure MV7"
    model.toggle = true
    model.sounds.enabled = false
    for style in GlassStyle.allCases {
        model.glassStyle = style
        let reopened = Dictation(defaults: defaults)
        #expect(reopened.glassStyle == style)
        #expect(reopened.microphoneUID == "Shure MV7")
        #expect(reopened.toggle)
        #expect(!reopened.sounds.enabled)
    }
}

@Test @MainActor func unknownGlassStyleFollowsSystem() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("unknown", forKey: "glassStyle")
    #expect(Dictation(defaults: defaults).glassStyle == .system)
}

@Test @MainActor func testDictationOnlyGoesToTheActiveSetupEditor() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = Dictation(defaults: defaults)
    model.testing = true
    model.setupIsKey = { true }
    #expect(!model.shouldTest)
    model.step = 3
    #expect(model.shouldTest)
    model.setupIsKey = { false }
    #expect(!model.shouldTest)
    model.testing = false
    model.setupIsKey = { true }
    #expect(!model.shouldTest)
}
