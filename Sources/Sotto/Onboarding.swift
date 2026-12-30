import SwiftUI

struct Onboarding: View {
    @Bindable var model: Dictation
    var close: () -> Void
    var finish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var busy: Bool { model.downloading != nil || model.phase != .idle }
    private var hasAccess: Bool { model.microphoneAllowed && model.accessible }
    private var testComplete: Bool { model.didTestDictation && model.phase == .idle }
    private var showSuccess: Bool { testComplete && model.message == nil }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: SottoDesign.inset) {
                    heading
                    VStack(spacing: SottoDesign.gap) {
                        switch model.step {
                        case 1: permissions
                        case 2: download
                        default: test
                        }
                        if let message = model.message {
                            Label(message, systemImage: "exclamationmark.triangle")
                                .font(.callout)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.top, 28)
                .padding(.bottom, SottoDesign.inset)
                .frame(maxWidth: .infinity)
                .id(model.step)
                .transition(.opacity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: model.step)

            HStack(spacing: SottoDesign.gap) {
                Text("Step \(model.step) of 3")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if model.step > 1 {
                    Button("Back") { model.step -= 1 }
                        .disabled(busy)
                }
                Button(primaryTitle, action: advance)
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || (model.step == 1 && !(hasAccess && model.listening)))
            }
            .controlSize(.large)
            .padding(SottoDesign.inset)
        }
        .frame(width: 500, height: 450)
        .onExitCommand(perform: close)
    }

    private var heading: some View {
        VStack(spacing: SottoDesign.gap) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .medium))
                .frame(width: 76, height: 76)
                .sottoGlass(model.glassStyle, in: Circle())
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
        }
    }

    private var symbol: String {
        switch model.step {
        case 1: "lock.shield"
        case 2: model.installed && model.downloading == nil ? "checkmark" : "arrow.down.to.line"
        default: showSuccess ? "checkmark" : "waveform"
        }
    }

    private var title: String {
        switch model.step {
        case 1: "Dictation permissions"
        case 2:
            if let progress = model.downloading {
                progress >= 1 ? "Preparing Parakeet" : "Downloading Parakeet"
            } else {
                model.installed ? "Parakeet is ready" : "Download Parakeet"
            }
        default:
            if model.phase != .idle {
                "\(model.phase.rawValue)…"
            } else {
                showSuccess ? "You’re ready to dictate" : "Try dictation"
            }
        }
    }

    private var subtitle: String {
        switch model.step {
        case 1: "Your voice stays on this Mac."
        case 2: "Sotto uses this speech model to transcribe your voice offline."
        default:
            if model.phase == .processing {
                "Sotto is turning your speech into text on this Mac."
            } else if showSuccess {
                "Hold \(model.shortcut.label) in a text field and release to paste your words."
            } else {
                "Hold \(model.shortcut.label) and say a sentence. Release to see your words."
            }
        }
    }

    private var primaryTitle: String {
        switch model.step {
        case 1: "Next"
        case 2:
            if let progress = model.downloading {
                progress >= 1 ? "Preparing…" : "Downloading…"
            } else {
                model.installed ? "Next" : "Download Model"
            }
        default: "Done"
        }
    }

    private func advance() {
        if model.step == 3 { finish() }
        else if model.step == 2 && !model.installed { model.install() }
        else { model.step += 1 }
    }

    @ViewBuilder private var permissions: some View {
        GroupBox {
            VStack(spacing: SottoDesign.gap) {
                permission("mic", "Microphone", "Hear you while you dictate.",
                           model.microphoneAllowed, model.requestMic)
                Divider().padding(.leading, 36)
                permission("accessibility", "Accessibility", "Detect \(model.shortcut.label) and paste at the cursor.",
                           model.accessible, model.requestAccessibility)
            }
            .padding(6)
        }
        if hasAccess && !model.listening {
            Text("Quit and reopen Sotto to enable the shortcut.")
                .font(.callout)
        } else if model.message == nil {
            Text("Allow clipboard access when asked so Sotto can restore what you copied.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func permission(_ symbol: String, _ name: String, _ reason: String, _ allowed: Bool,
                            _ action: @escaping () -> Void) -> some View {
        HStack(spacing: SottoDesign.gap) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.headline)
                Text(reason).font(.callout).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            if allowed {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                    .accessibilityLabel("\(name) allowed")
            } else {
                Button("Allow", action: action)
                    .accessibilityLabel("Allow \(name)")
            }
        }
    }

    private var download: some View {
        GroupBox {
            VStack(spacing: SottoDesign.gap) {
                HStack(spacing: SottoDesign.gap) {
                    Image(systemName: "cpu")
                        .font(.title2)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Parakeet TDT v3").font(.headline)
                        Text("NVIDIA · Core ML · 483 MB").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let progress = model.downloading {
                        Text(progress, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                            .accessibilityHidden(true)
                    } else if model.installed {
                        Label("Installed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
                if let progress = model.downloading {
                    ProgressView(value: progress)
                        .accessibilityLabel("Parakeet download")
                }
            }
            .padding(SottoDesign.gap)
        }
    }

    @ViewBuilder private var test: some View {
        TextEditor(text: $model.testText)
            .font(.body)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .overlay(alignment: .topLeading) {
                if model.testText.isEmpty && model.phase == .idle {
                    Text("Your words will appear here.")
                        .foregroundStyle(.secondary)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(SottoDesign.gap)
            .frame(height: 120)
            .background(.background, in: RoundedRectangle(cornerRadius: SottoDesign.radius))
            .overlay(RoundedRectangle(cornerRadius: SottoDesign.radius).strokeBorder(.separator))
            .accessibilityLabel("Test dictation")
        if testComplete {
            GitHubLink()
        } else if model.message == nil && model.shortcut == .globe && model.phase == .idle {
            Text("If fn opens emoji, set the Globe key to Do Nothing in Keyboard settings.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}
