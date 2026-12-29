import Foundation
import Testing
@testable import Sotto

private let helperPCM = Data([0, 0, 0, 0x3f, 0, 0, 0, 0xbf])
private let audioRequest = ["launch", "08000000", "0000003f000000bf"]

@Test func prepareSendsOnlyThePreloadHeaderAndKeepsTheHelperReady() async throws {
    try await withFakeHelper(#"""
        read_bytes 4 ffffffff
        printf '%s\n' '{"text":""}'
        read_audio
        printf '%s\n' '{"text":"ready"}'
        """#) { recognizer, log in
        try await recognizer.prepare()
        let initial = try helperEvents(in: log)
        #expect(initial == ["launch", "ffffffff"])

        let text = try await recognizer.request(helperPCM)

        #expect(text == "ready")
        let events = try helperEvents(in: log)
        #expect(events == ["launch", "ffffffff", "08000000", "0000003f000000bf"])
    }
}

@Test func audioRequestRetriesAfterTheHelperStops() async throws {
    try await withFakeHelper(#"""
        read_audio
        if [ "$attempt" = 1 ]; then exit 0; fi
        printf '%s\n' '{"text":"recovered"}'
        """#) { recognizer, log in
        let text = try await recognizer.request(helperPCM)

        #expect(text == "recovered")
        let events = try helperEvents(in: log)
        #expect(events == audioRequest + audioRequest)
    }
}

@Test func audioRequestStopsAfterOneRetry() async throws {
    try await withFakeHelper(#"""
        read_audio
        if [ "$attempt" -le 2 ]; then exit 0; fi
        printf '%s\n' '{"text":"unexpected third attempt"}'
        """#) { recognizer, log in
        await #expect(throws: (any Error).self) {
            try await recognizer.request(helperPCM)
        }
        let events = try helperEvents(in: log)
        #expect(events == audioRequest + audioRequest)
    }
}

@Test func audioRequestDoesNotRetryAnExplicitHelperError() async throws {
    try await withFakeHelper(#"""
        read_audio
        if [ "$attempt" = 1 ]; then
            printf '%s\n' '{"error":"Audio rejected by the helper"}'
        else
            printf '%s\n' '{"text":"unexpected retry"}'
        fi
        """#) { recognizer, log in
        do {
            _ = try await recognizer.request(helperPCM)
            Issue.record("Expected the helper's explicit error")
        } catch {
            #expect(error.localizedDescription == "Audio rejected by the helper")
        }
        let events = try helperEvents(in: log)
        #expect(events == audioRequest)
    }
}

@Test func stalledAudioHelperStopsAndRecovers() async throws {
    try await withFakeHelper(#"""
        read_audio
        if [ "$attempt" = 1 ]; then
            trap '' TERM
            exec /bin/sleep 5
        fi
        printf '%s\n' '{"text":"retried"}'
        """#, timeout: 0.5) { recognizer, _ in
        let start = ContinuousClock.now
        let result = try await recognizer.request(helperPCM)
        #expect(result == "retried")
        #expect(start.duration(to: .now) < .seconds(4))
    }
}

private func helperEvents(in log: URL) throws -> [String] {
    try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
}

private func withFakeHelper(
    _ behavior: String,
    timeout: TimeInterval = 15,
    run: (Recognizer, URL) async throws -> Void
) async throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appending(path: "sotto-helper-\(UUID())")
    try files.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: directory) }

    let executable = directory.appending(path: "helper")
    let log = directory.appending(path: "requests.log")
    let script = #"""
        #!/bin/sh
        set -eu
        log="$1/requests.log"
        printf '%s\n' launch >> "$log"
        attempt=$(/usr/bin/grep -c '^launch$' "$log")

        read_bytes() {
            bytes=$(/bin/dd bs=1 count="$1" 2>/dev/null | /usr/bin/od -An -v -tx1 | /usr/bin/tr -d '[:space:]')
            printf '%s\n' "$bytes" >> "$log"
            if [ "$bytes" != "$2" ]; then
                printf '%s\n' '{"error":"Unexpected request bytes"}'
                exit 1
            fi
        }

        read_audio() {
            read_bytes 4 08000000
            read_bytes 8 0000003f000000bf
        }

        \#(behavior)

        """#
    try script.write(to: executable, atomically: true, encoding: .utf8)
    try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)

    let recognizer = Recognizer(executable: executable, modelDirectory: directory, baseTimeout: timeout)
    do {
        try await run(recognizer, log)
    } catch {
        await recognizer.unload()
        throw error
    }
    await recognizer.unload()
}
