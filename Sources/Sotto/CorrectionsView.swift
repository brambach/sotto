import Accessibility
import AppKit
import SwiftUI
import SottoCore

struct CorrectionsView: View {
    let model: Dictation
    @State var draft: CorrectionDraft?
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SottoDesign.gap) {
            if let draft {
                HStack(spacing: 10) {
                    Button { self.draft = nil } label: {
                        Image(systemName: "chevron.backward")
                            .font(.body.weight(.semibold))
                            .frame(width: 30, height: 30)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .sottoGlass(model.glassStyle, in: Circle())
                    .keyboardShortcut("[")
                    .help("All corrections")
                    .accessibilityLabel("All corrections")

                    Text(draft.original == nil ? "Teach Sotto" : "Edit correction")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                }
                LessonView(draft: draft, store: model.corrections, edit: { rule in
                    self.draft = CorrectionDraft(entries: model.history.entries, source: draft.source, rule: rule)
                }, done: { self.draft = nil })
                .id(draft.id)
            } else {
                library
            }
        }
        .padding(SottoDesign.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onExitCommand(perform: close)
        .onChange(of: model.history.entries.isEmpty) { if model.history.entries.isEmpty { close() } }
    }

    private func spelling(_ rule: Correction) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(rule.heard).foregroundStyle(.secondary)
                Image(systemName: "arrow.right").imageScale(.small).foregroundStyle(.secondary)
                Text(rule.replacement).fontWeight(.semibold)
            }
            Text(scope(rule)).font(.callout).foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }

    @ViewBuilder private var library: some View {
        if model.corrections.rules.isEmpty && model.corrections.learned.isEmpty {
            VStack(spacing: SottoDesign.gap) {
                Image(systemName: "textformat")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("Call \(Text("Rose").bold()) and bring a rose.")
                    .font(.title2)
                Text("Teach Sotto which “rose” is a name. Add a correction here or click the pencil in Recent to start with a dictation.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 340)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                if !model.corrections.learned.isEmpty {
                    Section(model.learningEnabled ? "Learned from your edits" : "Learned from your edits (off)") {
                        ForEach(model.corrections.learned) { rule in
                            HStack(spacing: SottoDesign.gap) {
                                spelling(rule)
                                Spacer(minLength: 0)
                                Button("Undo") { model.forget(rule) }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Forget “\(rule.replacement)”")
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }
                if !model.corrections.rules.isEmpty {
                    Section("Added by you") {
                        ForEach(model.corrections.rules) { rule in
                            Button {
                                draft = CorrectionDraft(entries: model.history.entries, rule: rule)
                            } label: {
                                HStack(spacing: SottoDesign.gap) {
                                    spelling(rule)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.forward").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Change “\(rule.heard)” to “\(rule.replacement)”. \(scope(rule))")
                            .accessibilityHint("Edit this correction")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .correctionGroup()
        }
        HStack {
            Text("Saved on this Mac").font(.callout).foregroundStyle(.secondary)
            Spacer()
            Button("Add correction", systemImage: "plus") {
                draft = CorrectionDraft(entries: model.history.entries)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("n")
        }
    }
}

private extension View {
    func correctionGroup() -> some View {
        let shape = RoundedRectangle(cornerRadius: SottoDesign.radius, style: .continuous)
        return background(Color(nsColor: .controlBackgroundColor))
            .clipShape(shape)
            .overlay(shape.strokeBorder(.separator, lineWidth: 0.5).allowsHitTesting(false))
    }
}

private func scope(_ rule: Correction) -> String {
    if rule.contexts.isEmpty { return "Everywhere this phrase appears" }
    return "Only in " + rule.contexts.map { "“\($0.example(rule.replacement))”" }.joined(separator: " or ")
}

private struct LessonView: View {
    @Bindable var draft: CorrectionDraft
    let store: CorrectionStore
    let edit: (Correction) -> Void
    let done: () -> Void
    @State private var example = ""
    @State private var invalidExample = false
    @State private var copied = false
    @State private var deleting = false
    @FocusState private var writing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let problem = draft.problem(store.rules)
        VStack(alignment: .leading, spacing: SottoDesign.gap) {
            if let source = draft.source {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Select a word or phrase").font(.headline)
                    SelectableTranscript(text: source.source) { selection in
                        draft.heard = selection
                        writing = true
                    }
                    .frame(maxWidth: .infinity, minHeight: 48, maxHeight: 48)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 9)
                    .correctionGroup()
                }
            }
            HStack(alignment: .bottom, spacing: SottoDesign.gap) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sotto heard").font(.headline)
                    TextField("rose", text: $draft.heard).accessibilityLabel("Sotto heard")
                }
                Image(systemName: "arrow.right").frame(height: 24)
                    .foregroundStyle(.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Write instead").font(.headline)
                    TextField("Rose", text: $draft.replacement).accessibilityLabel("Write instead").focused($writing)
                }
            }
            .textFieldStyle(.roundedBorder)
            examples
            exception
            Divider()
            summary(problem)
            actions(problem)
        }
    }

    private var examples: some View {
        let count = draft.lesson.examples.count
        let selected = count - draft.unchanged.count
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Choose which uses to change").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if count > 0 {
                    Text("\(selected) of \(count)")
                        .monospacedDigit()
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText(value: Double(selected)))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: selected)
                        .accessibilityLabel("\(selected) of \(count) selected")
                }
            }
            if count == 0 {
                Text("Matches from your last ten dictations will appear here.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .correctionGroup()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(draft.lesson.examples) { row in
                            let checked = !draft.unchanged.contains(row.id)
                            let word = checked && !draft.replacement.isEmpty ? draft.replacement : row.match
                            let match = Text(word).bold().foregroundStyle(Color.primary)
                            Toggle(isOn: Binding(get: { checked }, set: { draft.change(row, to: $0) })) {
                                Text("\(row.leading)\(match)\(row.trailing)")
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .toggleStyle(.checkbox)
                            .padding(.vertical, 7)
                            .accessibilityLabel("Word \(row.id.position + 1), “\(row.match)”. \(row.leading)\(word)\(row.trailing)")
                        }
                    }
                    .padding(.horizontal, SottoDesign.gap)
                    .padding(.vertical, 5)
                }
                .scrollBounceBehavior(.basedOnSize)
                .correctionGroup()
            }
        }
    }

    private var exception: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Example to leave unchanged, like “bring a rose”", text: $example)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Example to leave unchanged")
                    .onSubmit(addExample)
                    .onChange(of: example) { invalidExample = false }
                Button("Keep", action: addExample)
                    .disabled(example.isEmpty || draft.heard.isEmpty)
            }
            if invalidExample {
                Label("Include the exact phrase Sotto heard.", systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .onAppear { AccessibilityNotification.Announcement("Include the exact phrase Sotto heard.").post() }
            }
        }
    }

    private func addExample() {
        guard !example.isEmpty else { return }
        if draft.addException(example) { example = "" }
        else { invalidExample = true }
    }

    private func summary(_ problem: String?) -> some View {
        HStack(spacing: 8) {
            if problem != nil && !draft.heard.isEmpty && !draft.replacement.isEmpty {
                Image(systemName: "exclamationmark.triangle").accessibilityLabel("Can’t save correction")
            }
            ScrollView {
                Text(problem ?? draft.candidate.map(scope) ?? "")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: 38)
            if let saved = store.rules.first(where: { $0.id != draft.id && $0.heard == Correction.normalize(draft.heard) }) {
                Button("Edit saved rule") { edit(saved) }
            }
        }
    }

    private func actions(_ problem: String?) -> some View {
        HStack {
            if let rule = draft.original {
                Button("Delete", role: .destructive) { deleting = true }
                    .confirmationDialog("Delete this correction?", isPresented: $deleting) {
                        Button("Delete correction", role: .destructive) {
                            store.remove(rule)
                            done()
                        }
                    }
            }
            Spacer()
            if let text = draft.preview(store.rules, learned: store.learningEnabled ? store.learned : []), text != draft.source?.text {
                Button(copied ? "Copied" : "Copy corrected text", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(text, forType: .string)
                    if copied { AccessibilityNotification.Announcement("Copied").post() }
                }
                .help(text)
                .onChange(of: text) { copied = false }
            }
            Button("Save correction") {
                if let rule = draft.candidate, problem == nil {
                    store.save(rule)
                    done()
                }
            }
            .keyboardShortcut("s")
            .buttonStyle(.borderedProminent)
            .disabled(problem != nil)
        }
    }
}

private struct SelectableTranscript: NSViewRepresentable {
    let text: String
    let select: (String) -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        let view = SelectionView(frame: NSRect(x: 0, y: 0, width: 480, height: 48))
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = view
        view.isRichText = false
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isGrammarCheckingEnabled = false
        view.string = text
        view.font = .preferredFont(forTextStyle: .body, options: [:])
        view.textColor = .labelColor
        view.isEditable = false
        view.isSelectable = true
        view.setAccessibilityLabel("Original dictation")
        view.setAccessibilityHelp("Select a word or phrase and press Return to use it as the text Sotto heard.")
        view.drawsBackground = false
        view.select = select
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {}
}

private final class SelectionView: NSTextView {
    var select: (String) -> Void = { _ in }
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        useSelection()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 { useSelection() }
        else { super.keyDown(with: event) }
    }

    private func useSelection() {
        let range = selectedRange()
        if range.length > 0 {
            select((string as NSString).substring(with: range).trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines)))
        }
    }
}
