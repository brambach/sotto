import CoreAudio
import SottoCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var model: Dictation
    @State private var shortcutMonitor: Any?
    @State private var overShortcut = false
    @FocusState private var shortcutFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let message = model.message {
                HStack(alignment: .firstTextBaseline, spacing: SottoDesign.gap) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(message).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss", systemImage: "xmark.circle.fill") { model.message = nil }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
                .padding(.horizontal, SottoDesign.inset)
                .padding(.top, SottoDesign.gap)
            }
            Form {
                if !model.access.ready {
                    Section("Dictation permissions") {
                        PermissionRows(model: model)
                        PermissionHelp(model: model).frame(maxWidth: .infinity)
                    }
                }
                Section("Dictation") {
                    shortcut
                    Picker("Activation", selection: $model.toggle) {
                        Text("Hold to talk").tag(false)
                        Text("Hold or toggle").tag(true)
                    }
                    MicrophonePicker(uid: $model.microphoneUID)
                    cleanup
                }
                Section("Corrections") {
                    Toggle(isOn: $model.learningEnabled) {
                        Text("Learn from my edits")
                        Text("Sotto remembers repeated spelling fixes on this Mac.")
                    }
                    .toggleStyle(.switch)
                    LabeledContent("Learned spellings") {
                        Button("Review…") { model.teach(nil) }
                    }
                    LabeledContent {
                        Button("Choose App…") {
                            let panel = NSOpenPanel()
                            panel.allowedContentTypes = [.application]
                            panel.directoryURL = URL(filePath: "/Applications")
                            panel.begin { response in
                                guard response == .OK, let url = panel.url,
                                      let id = Bundle(url: url)?.bundleIdentifier else { return }
                                model.excludedApps.insert(id)
                            }
                        }
                    } label: {
                        Text("Excluded apps")
                        Text("Skip learning and Recent in these apps.")
                    }
                    ForEach(model.excludedApps.sorted(), id: \.self) { id in
                        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                        let name = url?.deletingPathExtension().lastPathComponent ?? id
                        LabeledContent(name) {
                            Button("Remove") { model.excludedApps.remove(id) }
                                .accessibilityLabel("Remove \(name) from excluded apps")
                        }
                    }
                }
                Section("General") {
                    appearance
                    sounds
                    Toggle("Launch at login", isOn: Binding(get: { model.launch }, set: { model.setLogin($0) }))
                        .toggleStyle(.switch)
                }
                Section("Speech model") {
                    speechModel
                    Picker("Unload after", selection: $model.timeout) {
                        ForEach(IdleTimeout.allCases) { option in Text(option.label).tag(option) }
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(model.phase != .idle)

            HStack {
                GitHubLink()
                Spacer()
                Button(model.ready ? "Review setup" : "Finish setup") {
                    model.picking = false
                    model.setup()
                }
                .disabled(model.phase != .idle)
            }
            .padding(.horizontal, SottoDesign.inset)
            .padding(.bottom, SottoDesign.gap)
        }
        .onChange(of: shortcutFocused) { if !shortcutFocused { model.picking = false } }
        .onChange(of: model.picking) { updateRecorder() }
        .onDisappear {
            model.picking = false
            stopRecorder()
        }
    }

    private func stopRecorder() {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
        shortcutMonitor = nil
    }

    private func updateRecorder() {
        stopRecorder()
        guard model.picking else { return }
        shortcutFocused = true
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { event in
            guard model.picking else { return event }
            if event.type != .keyDown {
                if !overShortcut || event.type != .leftMouseDown { model.picking = false }
                return event
            }
            if event.keyCode == 53 { model.picking = false }
            else if let shortcut = Shortcut.custom(event) {
                model.shortcut = shortcut
                model.picking = false
            } else { NSSound.beep() }
            return nil
        }
    }

    private var shortcut: some View {
        LabeledContent {
            HStack(spacing: SottoDesign.gap) {
                if model.shortcut != .globe {
                    Button("Use fn") {
                        model.picking = false
                        model.shortcut = .globe
                    }
                }
                Button { model.picking.toggle() } label: {
                    Text(model.picking ? "Press keys…" : model.shortcut.label).frame(minWidth: 44)
                }
                .focused($shortcutFocused)
                .onHover { overShortcut = $0 }
                .help(model.picking ? "Cancel shortcut recording" : "Record a new shortcut")
            }
        } label: {
            Text("Shortcut")
            if model.picking { Text("Use ⌃, ⌥ or ⌘ with a key. Esc cancels.") }
        }
    }

    private var cleanup: some View {
        Picker(selection: $model.cleanup) {
            ForEach(Cleanup.allCases) { mode in
                if #available(macOS 26, *) {
                    Text(mode.rawValue).tag(mode)
                } else {
                    Text(mode.rawValue).tag(mode).disabled(mode == .apple)
                }
            }
        } label: {
            Text("Text cleanup")
            if model.cleanup == .apple {
                Text("Sotto uses Apple’s on-device model when available. Otherwise it only removes fillers.")
            }
        }
    }

    private var appearance: some View {
        LabeledContent {
            HStack(spacing: SottoDesign.gap) {
                Image(systemName: "waveform")
                    .font(.title3.weight(.medium))
                    .frame(width: 72, height: 30)
                    .sottoGlass(model.glassStyle, in: Capsule())
                    .accessibilityHidden(true)
                Picker("Appearance", selection: $model.glassStyle) {
                    ForEach(GlassStyle.allCases) { style in Text(style.label).tag(style) }
                }
                .labelsHidden().pickerStyle(.menu).fixedSize()
            }
        } label: {
            Text("Appearance")
            Text("Recording indicator and glass accents")
        }
    }

    private var sounds: some View {
        LabeledContent("Tactile sounds") {
            HStack(spacing: SottoDesign.gap) {
                Slider(value: $model.sounds.volume, in: 0...1) { editing in
                    if !editing { Task { await model.sounds.play(.start) } }
                }
                .accessibilityLabel("Tactile sound volume")
                .accessibilityValue(model.sounds.volume.formatted(.percent.precision(.fractionLength(0))))
                .frame(width: 128)
                .disabled(!model.sounds.enabled)
                Toggle("Tactile sounds", isOn: $model.sounds.enabled)
                    .labelsHidden().toggleStyle(.switch)
            }
        }
    }

    private var speechModel: some View {
        LabeledContent {
            if let progress = model.downloading {
                ProgressView(value: progress).frame(width: 160)
                    .accessibilityLabel("Setting up Parakeet")
            } else if model.installed {
                HStack(spacing: SottoDesign.gap) {
                    if model.loaded {
                        Button("Unload now") { model.unload() }
                    }
                    Button("Verify model") { model.install() }
                }
            }
        } label: {
            Text("Parakeet TDT v3")
            if model.downloading != nil {
                Text("Setting up…")
            } else {
                Text(model.loaded ? "Loaded" : model.installed ? "On disk" : "Not installed")
            }
        }
    }
}

private struct MicrophonePicker: View {
    @Binding var uid: String?
    #if SCREENSHOTS
    private static let inputs = [
        AudioInput(id: "built-in", deviceID: 1, name: "MacBook Pro Microphone",
                   transport: kAudioDeviceTransportTypeBuiltIn)
    ]
    #else
    @State private var inputs: [AudioInput] = []
    #endif

    var body: some View {
        #if SCREENSHOTS
        let inputs = Self.inputs
        #endif
        let selected = AudioInput.select(from: inputs, uid: uid)
        Picker(selection: $uid) {
            Text("Automatic").tag(String?.none)
            Divider()
            if let uid, selected == nil {
                Text("Disconnected microphone").tag(Optional(uid)).disabled(true)
            }
            ForEach(inputs) { input in
                Text(input.name).tag(Optional(input.id))
            }
        } label: {
            Text("Microphone")
            if let selected {
                if selected.bluetooth {
                    Text("A Bluetooth mic can lower headphone audio quality.")
                } else if uid == nil {
                    Text(selected.name).lineLimit(1).help("Automatic prefers a wired mic, then the built-in mic, to keep Bluetooth audio quality.")
                }
            } else {
                Text(uid == nil ? "Connect a wired mic or choose an input." : "Reconnect your mic or choose another input.")
            }
        }
        #if !SCREENSHOTS
        .task {
            while !Task.isCancelled {
                let devices = AudioInput.available()
                if devices != inputs { inputs = devices }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        #endif
    }
}
