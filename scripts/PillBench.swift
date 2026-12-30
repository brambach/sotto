import AppKit
import Darwin
@main @MainActor final class Runner: NSObject, NSApplicationDelegate {
    var pill: Pill?
    var frames = 0
    static func main() {
        let app = NSApplication.shared
        let delegate = Runner()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ note: Notification) {
        let pill = Pill()
        self.pill = pill
        pill.show { [self] in
            frames += 1
            return 0.065 + 0.060 * sin(Float(ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: 5)) * 24)
        }
        Task {
            try await Task.sleep(for: .seconds(1))
            frames = 0
            let t = clock()
            let end = ContinuousClock.now + .seconds(6)
            // Keep the six-second sample intact. Report startup separately so
            // a one-time cost crossing the warmup boundary is visible.
            try await Task.sleep(for: .seconds(1))
            let split = clock()
            try await Task.sleep(until: end, clock: .continuous)
            let finish = clock()
            let cpu = Double(finish - t) / Double(CLOCKS_PER_SEC)
            print("CPU seconds over 6s:", cpu, "meter updates", frames)
            print("CPU seconds since launch:", Double(finish) / Double(CLOCKS_PER_SEC),
                  "last 5s:", Double(finish - split) / Double(CLOCKS_PER_SEC))
            pill.hide()
            NSApp.terminate(nil)
        }
    }
}
