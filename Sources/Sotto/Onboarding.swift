import SwiftUI

struct Emblem: View {
    var body: some View {
        HStack(spacing: 2.25) {
            ForEach([6, 16, 9, 12, 5], id: \.self) { height in
                Capsule().frame(width: 3, height: CGFloat(height))
            }
        }
    }
}

private struct Signal: View {
    var body: some View {
        Canvas { context, size in
            let center = size.height / 2
            for strand in 0..<30 {
                let t = Double(strand) / 29
                var path = Path()
                for x in 0...Int(size.width) {
                    let u = Double(x) / size.width
                    let envelope = pow(sin(u * .pi), 2.2)
                    let phase = u * .pi * 4.8 + t * 2.7
                    let y = center + envelope * (sin(phase) * 29 + (t - 0.5) * 28 + cos(phase * 2 - t * 4) * 7)
                    let point = CGPoint(x: Double(x), y: y)
                    if x == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                let alpha = 0.12 + 0.52 * pow(t, 3)
                context.stroke(path, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(alpha), .clear]),
                                                          startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)),
                               lineWidth: 0.65)
            }
        }
        .accessibilityHidden(true)
    }
}

struct Onboarding: View {
    @Bindable var model: Dictation
    var close: () -> Void
    var finish: () -> Void

    private var title: String {
        switch model.step {
        case 1: "Give Sotto access"
        case 2: "Download Parakeet"
        default: "Try dictation"
        }
    }
    private var subtitle: String {
        switch model.step {
        case 1: "Your voice stays on this Mac."
        case 2: "Sotto uses this model to turn speech into text offline."
        default: "Hold \(model.shortcut.label) and say something. Release to see your words."
        }
    }

    var body: some View {
        let card = RoundedRectangle(cornerRadius: 30)
        VStack(spacing: 0) {
            HStack {
                Emblem().foregroundStyle(.white)
                Text("Sotto").font(.system(size: 16, weight: .semibold))
                Spacer()
                HStack(spacing: 5) {
                    ForEach(1...3, id: \.self) { page in
                        Capsule().fill(.white.opacity(page <= model.step ? 0.86 : 0.17))
                            .frame(width: page == model.step ? 18 : 6, height: 6)
                    }
                }
                .accessibilityLabel("Step \(model.step) of 3")
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                        .frame(width: 25, height: 25).background(.white.opacity(0.08), in: Circle())
                }.buttonStyle(.plain).help("Close setup").keyboardShortcut(.cancelAction)
                    .frame(width: 72, alignment: .trailing)
            }.padding(.top, 22)
            Signal().frame(height: 102)
            Text(title).font(.system(size: 28, weight: .semibold)).tracking(-0.7)
            Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary).padding(.top, 6)
            Group {
                switch model.step {
                case 1: permissions
                case 2: download
                default: test
                }
            }
            .frame(height: 123).padding(.top, 24)
            Spacer(minLength: 0)
            if let message = model.message {
                Text(message).font(.callout).foregroundStyle(.secondary).lineLimit(2).help(message)
            } else if model.step == 1 && model.accessible && model.microphoneAllowed && !model.listening {
                Text("Quit and reopen Sotto so macOS can enable the shortcut.").font(.callout)
            } else if model.step == 1 {
                Text("Allow clipboard access when asked so Sotto can restore what you copied.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } else if model.step == 3 && !model.didTestDictation && model.shortcut == .globe {
                Text("If fn opens emoji, set the Globe key to Do Nothing in Keyboard settings.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack {
                if model.step > 1 {
                    Button("Back") { model.step -= 1 }.buttonStyle(.plain).foregroundStyle(.secondary)
                        .disabled(model.downloading != nil || model.phase != .idle)
                }
                Spacer()
                Button(primaryTitle, action: advance)
                    .buttonStyle(.glassProminent).tint(.white).foregroundStyle(blocked ? Color.white : Color.black)
                    .controlSize(.large).keyboardShortcut(.defaultAction)
                    .disabled(blocked)
            }
            .overlay {
                if model.step == 3 && model.didTestDictation && model.phase == .idle {
                    GitHubLink()
                }
            }
            .padding(.bottom, 26)
        }
        .frame(width: 416, height: 456)
        .padding(.horizontal, 32)
        .background(LinearGradient(colors: [Color(white: 0.23).opacity(0.62), Color(white: 0.08).opacity(0.72)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), in: card)
        .glassEffect(.regular.tint(.black.opacity(0.52)), in: card)
        .clipShape(card)
        .overlay(card.strokeBorder(.white.opacity(0.16), lineWidth: 0.5))
        .environment(\.colorScheme, .dark)
    }

    var primaryTitle: String {
        switch model.step {
        case 1: "Continue"
        case 2: model.installed ? "Continue" : model.downloading != nil ? "Downloading…" : "Download model"
        default: "Done"
        }
    }
    var blocked: Bool {
        if model.downloading != nil || model.phase != .idle { return true }
        return model.step == 1 && !(model.microphoneAllowed && model.accessible && model.listening)
    }
    func advance() {
        if model.step == 3 { finish() }
        else if model.step == 2 && !model.installed { model.install() }
        else { model.step += 1 }
    }

    var permissions: some View {
        VStack(spacing: 0) {
            row("mic", "Microphone", "Hear you while you dictate.", model.microphoneAllowed, model.requestMic)
            Divider().padding(.leading, 54)
            row("accessibility", "Accessibility", "Listen for \(model.shortcut.label) and paste at your cursor.", model.accessible, model.requestAccessibility)
        }.background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 18))
    }

    func row(_ symbol: String, _ title: String, _ detail: String, _ enabled: Bool,
             _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 13) {
            Image(systemName: symbol).font(.system(size: 19)).frame(width: 25)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            if enabled {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title2)
                    .accessibilityLabel("Allowed")
            } else {
                Button("Allow", action: action).buttonStyle(.glass).accessibilityLabel("Allow \(title)")
            }
        }.padding(.horizontal, 16).frame(maxHeight: .infinity)
    }

    var download: some View {
        VStack(spacing: 14) {
            HStack {
                Image(systemName: "cpu").font(.title)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Parakeet TDT v3").font(.headline)
                    Text("NVIDIA  ·  Core ML  ·  483 MB").foregroundStyle(.secondary)
                }
                Spacer()
                if let value = model.downloading {
                    Text(value >= 1 ? "Preparing…" : value.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                } else if model.installed {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title2)
                }
            }
            if let progress = model.downloading { ProgressView(value: progress).tint(.white) }
        }.padding(22).background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 18))
    }

    var test: some View {
        TextEditor(text: $model.testText)
            .font(.system(size: 16)).scrollContentBackground(.hidden).scrollIndicators(.hidden)
            .overlay(alignment: .topLeading) {
                if model.testText.isEmpty {
                    Text(model.phase == .idle ? "Your words will appear here." : model.phase.rawValue + "…")
                        .foregroundStyle(.secondary).padding(.leading, 5).allowsHitTesting(false)
                }
            }.padding(16).background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12)))
    }
}
