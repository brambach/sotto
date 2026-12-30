import AVFoundation
import SwiftUI

struct DictationAccess: Equatable {
    var microphone: AVAuthorizationStatus = .notDetermined
    var accessibility = false
    var listening = false

    var ready: Bool { microphone == .authorized && accessibility && listening }
    var shortcutFailed: Bool { microphone == .authorized && accessibility && !listening }

    static func check(microphone: AVAuthorizationStatus, accessibility: Bool,
                      start: () -> Bool, stop: () -> Void) -> Self {
        let allowed = microphone == .authorized && accessibility
        if !allowed { stop() }
        return Self(microphone: microphone, accessibility: accessibility, listening: allowed && start())
    }
}

struct PermissionRows: View {
    let model: Dictation

    var body: some View {
        VStack(spacing: SottoDesign.gap) {
            row("mic", "Microphone", microphoneReason, model.access.microphone == .authorized,
                model.access.microphone == .notDetermined ? "Allow" : "Open Settings", model.requestMic)
            Divider().padding(.leading, 36)
            row("accessibility", "Accessibility", "Detect \(model.shortcut.label) and paste at the cursor.",
                model.access.accessibility, "Open Settings", model.requestAccessibility)
        }
    }

    private var microphoneReason: String {
        switch model.access.microphone {
        case .restricted: "A restriction on this Mac blocks the mic. Check with your administrator."
        case .denied: "Turn on Sotto in Microphone settings."
        default: "Hear you while you dictate."
        }
    }

    private func row(_ symbol: String, _ name: String, _ reason: String, _ allowed: Bool,
                     _ title: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: SottoDesign.gap) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.headline)
                Text(reason).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            if allowed {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                    .accessibilityLabel("\(name) allowed")
            } else {
                Button(title, action: action)
                    .accessibilityLabel("\(title) for \(name)")
            }
        }
    }
}

struct PermissionHelp: View {
    let model: Dictation
    @State private var checked = false

    var body: some View {
        VStack(spacing: 8) {
            if !model.access.accessibility {
                Text("If Sotto’s already on in Accessibility, macOS may remember an older build. Remove that entry, then drag in this copy and turn it on.")
            } else if model.access.shortcutFailed {
                Text("Both permissions are on, but the shortcut didn’t start. Try again or turn Sotto off and back on in Accessibility.")
            } else if model.access.microphone == .denied {
                Text("If Sotto’s already on in Microphone, turn it off and back on for this copy.")
            }
            HStack(spacing: SottoDesign.gap) {
                if !model.access.accessibility {
                    Button("Show This Copy in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }
                } else if model.access.shortcutFailed {
                    Button("Open Accessibility", action: model.requestAccessibility)
                }
                if checked { Text("Still blocked").foregroundStyle(.secondary) }
                Button("Check Again") {
                    model.refreshPermissions()
                    checked = !model.access.ready
                }
            }
            .buttonStyle(.link)
        }
        .font(.callout)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: model.access) { checked = false }
    }
}
