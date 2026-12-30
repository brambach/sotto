import Accessibility
import AppKit
import SwiftUI
import SottoCore

struct GitHubLink: View {
    var body: some View {
        Link(destination: URL(string: "https://github.com/brambach/sotto")!) {
            Label("Star on GitHub", systemImage: "star")
        }
        .labelStyle(.titleAndIcon)
        .buttonStyle(.borderless)
        .font(.callout)
        .help("Open Sotto on GitHub")
    }
}

struct MenuContent: View {
    let model: Dictation
    let settings: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var copied: UUID?
    @State private var resetFeedback: Task<Void, Never>?

    init(model: Dictation, settings: @escaping () -> Void) {
        self.model = model
        self.settings = settings
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SottoDesign.gap) {
            header
            if let message = model.message {
                notice(message)
            }
            if let rule = model.learnedNotice {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.badge.plus")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Button { model.teach(nil) } label: {
                        Text("Learned “\(Text(rule.replacement).fontWeight(.medium))”")
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help("Show learned spellings")
                    Spacer(minLength: 0)
                    Button("Undo") { model.forget(rule) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Forget “\(rule.replacement)”")
                }
            }
            recent
            HStack(spacing: 16) {
                Button("Corrections…") { model.teach(nil) }
                    .disabled(model.phase != .idle)
                Button("Settings…", action: settings)
                    .keyboardShortcut(",")
                Spacer()
                Button("Quit Sotto") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
            .controlSize(.regular)
        }
        .padding(SottoDesign.inset)
        .frame(width: 360)
        .onDisappear { resetFeedback?.cancel() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 36))
                .foregroundStyle(model.phase == .recording ? Color.red : Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Sotto").font(.title3.weight(.semibold))
                if model.ready || model.downloading != nil || model.phase != .idle {
                    Text(model.status).font(.callout).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let progress = model.downloading {
                ProgressView(value: progress)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                    .accessibilityLabel("Setting up Parakeet")
            }
            if !model.ready {
                Button("Finish setup") { model.setup() }
            } else if model.downloading == nil {
                shortcut
            }
        }
    }

    private var shortcut: some View {
        HStack(spacing: 6) {
            Text(model.toggle ? "Hold or tap" : "Hold")
            Text(model.shortcut.label)
                .fontWeight(.medium)
                .foregroundStyle(.primary)
                .padding(.horizontal, 7)
                .frame(minWidth: 26, minHeight: 22)
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(contrast == .increased ? Color.primary : Color(nsColor: .separatorColor))
                }
            if !model.toggle { Text("to talk") }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private func notice(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.message = nil } label: {
                Label("Dismiss message", systemImage: "xmark.circle.fill")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help("Dismiss message")
        }
        .font(.callout)
    }

    private var recent: some View {
        let entries = model.history.entries
        let shape = RoundedRectangle(cornerRadius: SottoDesign.radius)
        return VStack(spacing: 6) {
            HStack {
                Text("Recent").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if !entries.isEmpty {
                    Button("Clear") {
                        resetFeedback?.cancel()
                        copied = nil
                        model.clearRecent()
                    }
                    .buttonStyle(.borderless)
                    .font(.callout)
                    .accessibilityLabel("Clear recent transcripts")
                    .help("Clear recent transcripts")
                }
            }
            Group {
                if entries.isEmpty {
                    Text("Your last 10 transcripts appear here until you quit Sotto.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 32)
                        .frame(maxWidth: .infinity, minHeight: 88)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(entries) { entry in
                                TranscriptRow(model: model, entry: entry, copied: copied == entry.id) {
                                    copy($0, for: entry.id)
                                }
                                .overlay(alignment: .bottom) {
                                    if entry.id != entries.last?.id {
                                        Divider().padding(.horizontal, SottoDesign.gap)
                                    }
                                }
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: CGFloat(min(entries.count, 5)) * TranscriptRow.height)
                }
            }
            .background {
                if reduceTransparency {
                    Color(nsColor: .controlBackgroundColor)
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
            .clipShape(shape)
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(.secondary)
                }
            }
        }
    }

    private func copy(_ text: String, for id: UUID) {
        resetFeedback?.cancel()
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(text, forType: .string) else {
            copied = nil
            model.message = "Couldn’t copy the transcript. Try again."
            return
        }
        copied = id
        AccessibilityNotification.Announcement("Copied").post()
        resetFeedback = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { copied = nil }
        }
    }
}

private struct TranscriptRow: View {
    static let height: CGFloat = 52

    let model: Dictation
    let entry: History.Entry
    let copied: Bool
    let copy: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            Button { copy(entry.text) } label: {
                HStack(spacing: 8) {
                    Text(entry.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .foregroundStyle(copied ? Color.accentColor : Color.secondary)
                        .frame(width: 20)
                        .contentTransition(.opacity)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: copied)
                        .accessibilityHidden(true)
                }
                .padding(.leading, SottoDesign.gap)
                .padding(.trailing, 4)
                .frame(height: Self.height)
                .contentShape(Rectangle())
            }
            .help("Copy transcript")
            .accessibilityHint("Copy transcript")
            .accessibilityActions {
                if model.phase == .idle {
                    Button("Teach a correction") { model.teach(entry) }
                }
                copyOptions
            }
            .contextMenu { copyOptions }

            Button { model.teach(entry) } label: {
                Label("Teach a correction", systemImage: "pencil")
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.medium))
                    .frame(width: 32, height: Self.height)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(.secondary)
            .disabled(model.phase != .idle)
            .help("Teach a correction")
            .padding(.trailing, 4)
        }
        .buttonStyle(.plain)
        .background {
            if hovering { Color(nsColor: .unemphasizedSelectedContentBackgroundColor) }
        }
        .onHover { hovering = $0 }
    }

    @ViewBuilder private var copyOptions: some View {
        Button("Copy original") { copy(entry.source) }
        Button("Copy with current corrections") { copy(model.corrections.apply(entry.source)) }
    }
}
