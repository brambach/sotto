import AppKit
import SwiftUI
import SottoCore

struct CorrectionsView: View {
    let model: Dictation
    @State var draft: CorrectionDraft?
    let close: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26)
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                if draft != nil {
                    Button { draft = nil } label: { Image(systemName: "chevron.left").frame(width: 24, height: 24) }
                        .help("All corrections").accessibilityLabel("All corrections")
                } else { Emblem() }
                Text(draft == nil ? "Corrections" : draft?.original == nil ? "Teach Sotto" : "Edit correction")
                    .font(.system(size: 19, weight: .semibold))
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                        .frame(width: 25, height: 25).background(.white.opacity(0.1), in: Circle())
                }.keyboardShortcut(.cancelAction).accessibilityLabel("Close")
            }.buttonStyle(.plain)
            if let draft {
                LessonView(draft: draft, store: model.corrections, edit: { rule in
                    self.draft = CorrectionDraft(entries: model.history.entries, source: draft.source, rule: rule)
                }, done: { self.draft = nil })
                .id(draft.id)
            } else { library }
        }
        .padding(24)
        .frame(width: 556, height: 548, alignment: .topLeading)
        .background(.black.opacity(0.33), in: shape)
        .glassEffect(.regular.tint(.black.opacity(0.45)), in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        .environment(\.colorScheme, .dark)
        .onChange(of: model.history.entries.isEmpty) { if model.history.entries.isEmpty { close() } }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Teach Sotto how to spell a name and when to leave it alone. Use the pencil in Recent to start with your own words.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.corrections.rules.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Text("“Call rose and bring a rose.”").font(.title3).foregroundStyle(.secondary)
                    Image(systemName: "arrow.down").foregroundStyle(.tertiary)
                    Text("“Call \(Text("Rose").bold()) and bring a rose.”").font(.title3)
                }.frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.corrections.rules) { rule in
                            Button {
                                draft = CorrectionDraft(entries: model.history.entries, rule: rule)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(rule.heard).foregroundStyle(.secondary)
                                            Image(systemName: "arrow.right").imageScale(.small).foregroundStyle(.secondary)
                                            Text(rule.replacement).fontWeight(.medium)
                                        }
                                        Text(scope(rule)).foregroundStyle(.secondary).font(.callout)
                                    }.lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }.padding(13).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Divider().padding(.horizontal, 13)
                        }
                    }
                }.background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
            }
            HStack {
                Text("Saved on this Mac").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Add correction") { draft = CorrectionDraft(entries: model.history.entries) }
                    .buttonStyle(.glass).keyboardShortcut("n")
            }
        }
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

    var body: some View {
        let problem = draft.problem(store.rules)
        VStack(alignment: .leading, spacing: 14) {
            if let source = draft.source {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Select a word or phrase").font(.callout).foregroundStyle(.secondary)
                    SelectableTranscript(text: source.source) { selection in
                        draft.heard = selection
                        writing = true
                    }
                    .frame(height: 48).padding(9)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
                }
            }
            HStack(spacing: 12) {
                field("Sotto heard", "rose", $draft.heard)
                Image(systemName: "arrow.right").foregroundStyle(.secondary).padding(.top, 21)
                field("Write instead", "Rose", $draft.replacement).focused($writing)
            }
            if draft.lesson.examples.isEmpty {
                Text("Matching words from your last ten dictations will appear here. You can also type a sentence to keep unchanged.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
            } else {
                examples
            }
            HStack(spacing: 8) {
                TextField("Add a use to leave alone, like “bring a rose”", text: $example)
                    .textFieldStyle(.plain).onSubmit(addExample)
                    .onChange(of: example) { invalidExample = false }
                Button("Keep", action: addExample).disabled(example.isEmpty || draft.heard.isEmpty)
            }
            .padding(.horizontal, 11).frame(height: 36)
            .background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
            if invalidExample {
                Text("Include the exact phrase Sotto heard.").foregroundStyle(.orange).font(.callout)
            }
            Divider()
            ScrollView {
                HStack {
                    Text(problem ?? draft.candidate.map(scope) ?? "")
                        .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    if let saved = store.rules.first(where: { $0.id != draft.id && $0.heard == Correction.normalize(draft.heard) }) {
                        Button("Edit saved rule") { edit(saved) }
                    }
                }
            }.frame(height: 38)
            HStack {
                if let rule = draft.original {
                    Button("Delete", role: .destructive) { deleting = true }
                        .confirmationDialog("Delete this correction?", isPresented: $deleting) {
                            Button("Delete correction", role: .destructive) { store.remove(rule); done() }
                        }
                }
                Spacer()
                if let text = draft.preview(store.rules), text != draft.source?.text {
                    Button(copied ? "Copied" : "Copy corrected text") {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(text, forType: .string)
                    }.help(text).onChange(of: text) { copied = false }
                }
                Button("Save correction") {
                    if let rule = draft.candidate, problem == nil { store.save(rule); done() }
                }
                .keyboardShortcut("s").buttonStyle(.glassProminent).tint(.white)
                .foregroundStyle(problem == nil ? Color.black : Color.secondary)
                .disabled(problem != nil)
            }.buttonStyle(.glass).controlSize(.large)
        }
    }

    private func addExample() {
        guard !example.isEmpty else { return }
        if draft.addException(example) { example = "" }
        else { invalidExample = true }
    }

    private func field(_ title: String, _ placeholder: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            TextField(placeholder, text: text).textFieldStyle(.plain).accessibilityLabel(title)
                .padding(.horizontal, 12).frame(height: 36)
                .background(.white.opacity(0.085), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var examples: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Check the uses to change")
                Spacer()
                Text("\(draft.lesson.examples.count - draft.unchanged.count) of \(draft.lesson.examples.count)")
                    .monospacedDigit()
            }.font(.callout).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(draft.lesson.examples) { row in
                        let checked = !draft.unchanged.contains(row.id)
                        let word = checked && !draft.replacement.isEmpty ? draft.replacement : row.match
                        Toggle(isOn: Binding(get: { checked }, set: { draft.change(row, to: $0) })) {
                            Text("\(row.leading)\(Text(word).bold().foregroundColor(checked ? .white : .secondary))\(row.trailing)")
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }.toggleStyle(.checkbox)
                    }
                }.padding(.vertical, 2)
            }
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
        scroll.documentView = view
        view.isRichText = false
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isGrammarCheckingEnabled = false
        view.string = text
        view.font = .systemFont(ofSize: 14)
        view.textColor = .labelColor
        view.isEditable = false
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
