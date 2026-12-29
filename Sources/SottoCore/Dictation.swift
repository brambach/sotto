import Foundation
import NaturalLanguage

public enum IdleTimeout: Int, CaseIterable, Identifiable, Sendable {
    case five = 300, fifteen = 900, hour = 3600, never = 0
    public var id: Int { rawValue }
    public var label: String {
        switch self {
        case .five: "5 minutes"
        case .fifteen: "15 minutes"
        case .hour: "1 hour"
        case .never: "Never"
        }
    }
}

public struct KeyGesture {
    public enum Action { case start, stop, cancel }
    private var downAt: TimeInterval?
    private var latched = false
    public init() {}

    public mutating func down(at time: TimeInterval) -> Action? {
        guard downAt == nil else { return nil }
        if latched {
            latched = false
            return .stop
        }
        downAt = time
        return .start
    }

    public mutating func up(at time: TimeInterval, toggle: Bool) -> Action? {
        guard let downAt else { return nil }
        self.downAt = nil
        if toggle && time - downAt < 0.28 {
            latched = true
            return nil
        }
        return .stop
    }

    public mutating func cancel() -> Action? {
        let running = latched || downAt != nil
        self = Self()
        return running ? .cancel : nil
    }
}

public enum Cleanup: String, CaseIterable, Identifiable, Sendable {
    case off = "Off", fillers = "Remove fillers", apple = "Apple Intelligence"
    public var id: String { rawValue }

    public static func stripFillers(_ input: String) -> String {
        let result = input.replacingOccurrences(
            of: #"(?i)(?<![\p{L}\p{N}'’-])(?:uh+|um+|erm+|ah+)(?![\p{L}\p{N}'’-])(?:[,]|\.{3})?\h*"#,
            with: "", options: .regularExpression
        ).replacingOccurrences(of: #",?\h+([.!?])"#, with: "$1", options: .regularExpression)
        let cleaned = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty, cleaned != input,
           NLLanguageRecognizer.dominantLanguage(for: input) != .english,
           NLLanguageRecognizer.dominantLanguage(for: cleaned) != .english { return input }
        return cleaned
    }

    public static func preservesWords(_ original: String, _ proposed: String) -> Bool {
        func words(_ value: String) -> [Substring] {
            value.lowercased().split { !$0.isLetter && !$0.isNumber }
        }
        return !proposed.isEmpty && words(original) == words(proposed)
    }
}

public struct Reply: Codable, Sendable {
    public let progress: Double?
    public let text: String?
    public let error: String?

    public init(progress: Double? = nil, text: String? = nil, error: String? = nil) {
        self.progress = progress
        self.text = text
        self.error = error
    }
}

public struct History {
    public struct Entry: Identifiable, Sendable {
        public let id = UUID()
        public let source: String
        public let text: String
        public init(source: String, text: String) {
            self.source = source
            self.text = text
        }
    }
    public private(set) var entries: [Entry] = []
    public var items: [String] { entries.map(\.text) }
    public init() {}
    public mutating func insert(_ text: String, source: String? = nil) {
        guard !text.isEmpty else { return }
        entries.insert(Entry(source: source ?? text, text: text), at: 0)
        if entries.count > 10 { entries.removeLast() }
    }
}
