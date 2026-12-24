import AppKit
import Darwin

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Sotto: \(message)\n".utf8))
    exit(1)
}

guard CommandLine.arguments.count == 3 else { fail("Run scripts/install.sh to install Sotto.") }
let staged = CommandLine.arguments[1]
let target = CommandLine.arguments[2]
let updating = FileManager.default.fileExists(atPath: target)

if updating {
    guard let identifier = Bundle(path: staged)?.bundleIdentifier,
          Bundle(path: target)?.bundleIdentifier == identifier,
          (try? FileManager.default.destinationOfSymbolicLink(atPath: target)) == nil else {
        fail("Another app or link already exists at \(target). Move it aside and retry.")
    }

    let running = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        .filter { $0.bundleURL?.path == target }
    for app in running where !app.terminate() {
        fail("Quit Sotto from the menu bar and retry.")
    }
    let deadline = Date().addingTimeInterval(10)
    while running.contains(where: { !$0.isTerminated }) && Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
    guard running.allSatisfy(\.isTerminated) else { fail("Quit Sotto from the menu bar and retry.") }
}

// Both bundles are on the same volume. A failed swap leaves the installed app intact.
guard renamex_np(staged, target, UInt32(updating ? RENAME_SWAP : RENAME_EXCL)) == 0 else {
    fail("Couldn't install \(target). \(String(cString: strerror(errno)))")
}
