import AppKit
import SwiftUI
import SottoCore

struct GitHubLink: View {
    var body: some View {
        Link(destination: URL(string: "https://github.com/brambach/sotto")!) {
            HStack(spacing: 5) {
                Image(systemName: "star").imageScale(.small)
                Text("Star on GitHub")
            }
        }
        .buttonStyle(.plain)
        .font(.callout)
        .foregroundStyle(.secondary)
        .help("Open Sotto on GitHub")
    }
}

struct MenuContent: View {
    @Bindable var model: Dictation
    @State var settings = false
    @State private var copied: Int?
    @State private var hovering: Int?

    var body: some View {
        VStack(spacing: 15) {
            HStack(spacing: 9) {
                if settings {
                    Button { settings = false } label: {
                        Image(systemName: "chevron.left").frame(width: 18, height: 19)
                    }.help("Back")
                    Text("Settings").font(.headline)
                } else {
                    Emblem()
                    Text("Sotto").font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Text(model.status).font(.callout).foregroundStyle(.secondary)
                    Button { settings = true } label: {
                        Image(systemName: "gearshape").font(.system(size: 15))
                    }.help("Settings")
                }
                if settings { Spacer() }
            }.buttonStyle(.plain)
            if let message = model.message {
                HStack(alignment: .top) {
                    Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { model.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                }.foregroundStyle(.secondary)
            }
            if settings {
                preferences
            } else {
                recent
            }
            Divider()
            HStack {
                if !model.ready {
                    Button("Finish setup") { model.setup() }
                    Spacer()
                } else if !settings {
                    Text(model.shortcut.label).font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                    Text(model.toggle ? "Hold or tap" : "Hold to talk").foregroundStyle(.secondary)
                }
                if settings { GitHubLink() }
                Spacer()
                Button("Quit Sotto") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }.buttonStyle(.plain).font(.callout)
        }
        .padding(18).frame(width: 346)
        .environment(\.colorScheme, .dark)
    }

    private var recent: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Recent").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Button("Corrections") { model.teach(nil) }.buttonStyle(.plain).padding(.trailing, 6)
                    .font(.callout).disabled(model.phase != .idle)
                if !model.history.entries.isEmpty {
                    Button("Clear") { model.history = History() }.buttonStyle(.plain)
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if model.history.entries.isEmpty {
                Text("Your last 10 transcripts will appear here until you quit Sotto.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(model.history.entries.enumerated()), id: \.element.id) { index, entry in
                            let text = entry.text
                            HStack(spacing: 0) {
                                Button {
                                    copy(text)
                                    copied = index
                                    Task {
                                        try? await Task.sleep(for: .seconds(1))
                                        if copied == index { copied = nil }
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Text(text).lineLimit(2).multilineTextAlignment(.leading).lineSpacing(2)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Image(systemName: copied == index ? "checkmark" : "doc.on.doc")
                                            .foregroundStyle(.secondary)
                                    }.padding(.horizontal, 11).frame(height: 55).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).help("Copy transcript")
                                .accessibilityAction(named: "Teach a correction") { model.teach(entry) }
                                .contextMenu {
                                    Button("Copy original") { copy(entry.source) }
                                    Button("Copy with current corrections") { copy(model.corrections.apply(entry.source)) }
                                }
                                Button { model.teach(entry) } label: {
                                    Image(systemName: "pencil").frame(width: 26, height: 34)
                                }
                                .buttonStyle(.plain).foregroundStyle(.secondary).padding(.trailing, 6)
                                .disabled(model.phase != .idle).help("Teach a correction")
                                .accessibilityLabel("Teach a correction")
                            }
                            .background(.white.opacity(hovering == index ? 0.07 : 0))
                            .onHover { hovering = $0 ? index : nil }
                            if index < model.history.entries.count - 1 { Divider().padding(.horizontal, 11) }
                        }
                    }
                }
                .frame(height: min(280, CGFloat(model.history.entries.count) * 56))
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
                .clipShape(RoundedRectangle(cornerRadius: 13))
            }
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private var preferences: some View {
        VStack(spacing: 13) {
            HStack {
                Text("Shortcut")
                Spacer()
                if model.shortcut != .globe {
                    Button("Use fn") { model.shortcut = .globe }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Button(model.picking ? "Press keys…" : model.shortcut.label) { model.picking.toggle() }
            }
            if model.picking {
                Text("Use ⌃, ⌥ or ⌘ with a key. Esc cancels.").foregroundStyle(.secondary).font(.callout)
            }
            HStack {
                Text("Dictation")
                Spacer()
                Picker("Dictation", selection: $model.toggle) {
                    Text("Hold to talk").tag(false)
                    Text("Hold or toggle").tag(true)
                }.labelsHidden().frame(width: 158, alignment: .trailing)
            }
            MicrophonePicker(uid: $model.microphoneUID)
            Divider()
            HStack {
                Text("Parakeet TDT v3")
                Spacer()
                if model.loaded {
                    Button("Unload now") { model.unload() }
                } else { Text(model.installed ? "On disk" : "Not installed").foregroundStyle(.secondary) }
            }
            HStack {
                Text("Unload after")
                Spacer()
                Picker("Unload after", selection: $model.timeout) {
                    ForEach(IdleTimeout.allCases) { option in Text(option.label).tag(option) }
                }.labelsHidden().frame(width: 158, alignment: .trailing)
            }
            HStack {
                Text("Text cleanup")
                Spacer()
                Picker("Text cleanup", selection: $model.cleanup) {
                    ForEach(Cleanup.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }.labelsHidden().frame(width: 158, alignment: .trailing)
            }
            if model.cleanup == .apple {
                Text("Uses Apple’s on-device model when available. Otherwise Sotto only removes fillers.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Text("Tactile sounds")
                Spacer()
                Slider(value: $model.sounds.volume, in: 0...1) { editing in
                    if !editing { Task { await model.sounds.play(.start) } }
                }
                .accessibilityLabel("Tactile sound volume")
                .accessibilityValue(model.sounds.volume.formatted(.percent.precision(.fractionLength(0))))
                .controlSize(.small).tint(.white).frame(width: 105)
                .disabled(!model.sounds.enabled)
                Toggle("Tactile sounds", isOn: $model.sounds.enabled)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            HStack {
                Text("Launch at login")
                Spacer()
                Toggle("Launch at login", isOn: Binding(get: { model.launch }, set: { model.setLogin($0) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            HStack {
                Button("Review setup") { model.setup() }
                Spacer()
                if model.installed {
                    Button("Verify model") { model.install() }.disabled(model.downloading != nil)
                }
            }.font(.callout)
            if let progress = model.downloading { ProgressView(value: progress) }
        }
        .disabled(model.phase != .idle)
        .onDisappear { model.picking = false }
    }
}

private struct MicrophonePicker: View {
    @Binding var uid: String?
    @State private var inputs = AudioInput.available()

    var body: some View {
        let selected = AudioInput.select(from: inputs, uid: uid)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Microphone")
                Spacer()
                if uid == nil, let selected {
                    Text(selected.name).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Picker("Microphone", selection: $uid) {
                Text("Auto (preserve Bluetooth audio)").tag(String?.none)
                Divider()
                if let uid, selected == nil {
                    Text("Disconnected microphone").tag(Optional(uid)).disabled(true)
                }
                ForEach(inputs) { input in
                    Text(input.name).tag(Optional(input.id))
                }
            }
            .labelsHidden().frame(maxWidth: .infinity)
            if selected == nil {
                Text(uid == nil ? "Connect a wired mic or choose an input." : "Reconnect your mic or choose another input.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if selected?.bluetooth == true {
                Text("A Bluetooth mic can lower headphone audio quality.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                let devices = AudioInput.available()
                if devices != inputs { inputs = devices }
            }
        }
    }
}
