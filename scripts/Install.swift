import AppKit
import Darwin
import Security

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Sotto: \(message)\n".utf8))
    exit(1)
}

struct Signature {
    let code: SecStaticCode
    let requirement: SecRequirement
    let adHoc: Bool

    init(_ path: String) {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess,
              let code,
              SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess, let requirement,
              SecCodeCopySigningInformation(code, [], &info) == errSecSuccess,
              let flags = (info as? [String: Any])?[kSecCodeInfoFlags as String] as? UInt32 else {
            fail("Couldn’t read the signature of \(path). Move the old app aside if you want a fresh install.")
        }
        self.code = code
        self.requirement = requirement
        adHoc = SecCodeSignatureFlags(rawValue: flags).contains(.adhoc)
    }

    func accepts(_ other: Signature) -> Bool {
        SecStaticCodeCheckValidity(other.code, [], requirement) == errSecSuccess
    }
}

guard CommandLine.arguments.count == 3 else { fail("Run scripts/install.sh to install Sotto.") }
let staged = CommandLine.arguments[1]
let target = CommandLine.arguments[2]
let updating = FileManager.default.fileExists(atPath: target)
guard let bundle = Bundle(path: staged), let identifier = bundle.bundleIdentifier,
      let minimum = bundle.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String else {
    fail("Check the bundle identifier and minimum macOS version in Info.plist.")
}
let os = ProcessInfo.processInfo.operatingSystemVersion
let current = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
guard current.compare(minimum, options: .numeric) != .orderedAscending else {
    fail("This build requires macOS \(minimum) or later. This Mac runs \(current).")
}

if updating {
    guard (try? FileManager.default.destinationOfSymbolicLink(atPath: target)) == nil,
          let currentID = Bundle(path: target)?.bundleIdentifier else {
        fail("Another app or link already exists at \(target). Move it aside and retry.")
    }
    guard currentID == identifier else {
        fail("Installed ID \(currentID) differs from \(identifier). Check SOTTO_BUNDLE_ID before retrying.")
    }
    let old = Signature(target)
    let new = Signature(staged)
    // Ad hoc builds have no persistent signer. Keep updates possible for those users.
    guard (old.adHoc && new.adHoc) || (old.accepts(new) && new.accepts(old)) else {
        fail("Sotto’s signature changed. Use the original SIGN_IDENTITY or move the old app aside and grant access again.")
    }
}

// A checkout with a different bundle ID can still register the same shortcut.
let running = NSWorkspace.shared.runningApplications.filter {
    $0.bundleIdentifier == identifier ||
        ($0.executableURL?.lastPathComponent == "Sotto" && $0.bundleURL?.pathExtension == "app")
}
if let other = running.first(where: { $0.bundleURL?.path != target || $0.bundleIdentifier != identifier }) {
    fail("Quit the other copy at \(other.bundleURL?.path ?? identifier) and retry.")
}
if updating {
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
