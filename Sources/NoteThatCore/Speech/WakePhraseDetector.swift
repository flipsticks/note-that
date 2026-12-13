import Foundation

public struct WakePhraseMatch: Equatable, Sendable {
    /// Speech spoken immediately BEFORE the wake phrase in the same utterance.
    public let textBeforePhrase: String
    /// Speech spoken immediately AFTER the wake phrase in the same utterance (e.g. "note that gravity pulls downward").
    public let textAfterPhrase: String

    public init(textBeforePhrase: String, textAfterPhrase: String) {
        self.textBeforePhrase = textBeforePhrase
        self.textAfterPhrase = textAfterPhrase
    }
}

/// Detects the customizable wake phrase ("note that" by default) with punctuation tolerance and cooldown.
public final class WakePhraseDetector: @unchecked Sendable {
    private let lock = NSLock()
    private var wakePhrase: String
    private var regex: NSRegularExpression
    private var lastTriggerDate: Date?
    public let cooldownSeconds: TimeInterval

    public init(wakePhrase: String = "note that", cooldownSeconds: TimeInterval = 3.5) {
        let cleaned = wakePhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        self.wakePhrase = cleaned.isEmpty ? "note that" : cleaned
        self.cooldownSeconds = cooldownSeconds
        self.regex = Self.buildRegex(for: self.wakePhrase)
    }

    public func updateWakePhrase(_ newPhrase: String) {
        let cleaned = newPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = cleaned.isEmpty ? "note that" : cleaned
        lock.lock()
        wakePhrase = effective
        regex = Self.buildRegex(for: effective)
        lock.unlock()
    }

    public func resetCooldown() {
        lock.lock()
        lastTriggerDate = nil
        lock.unlock()
    }

    /// Non-mutating check used to debounce live volatile speech without consuming cooldown.
    public func containsPhrase(in text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        lock.lock()
        let currentRegex = regex
        lock.unlock()
        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        return currentRegex.firstMatch(in: trimmed, options: [], range: nsRange) != nil
    }

    public func detect(in text: String, now: Date = Date()) -> WakePhraseMatch? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        lock.lock()
        defer { lock.unlock() }

        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        let matches = regex.matches(in: trimmed, options: [], range: nsRange)
        guard let lastMatch = matches.last,
              let swiftRange = Range(lastMatch.range, in: trimmed) else {
            return nil
        }

        if let lastDate = lastTriggerDate, now.timeIntervalSince(lastDate) < cooldownSeconds {
            return nil
        }
        lastTriggerDate = now

        let before = String(trimmed[..<swiftRange.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:-"))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let after = String(trimmed[swiftRange.upperBound...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:-"))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return WakePhraseMatch(textBeforePhrase: before, textAfterPhrase: after)
    }

    private static func buildRegex(for phrase: String) -> NSRegularExpression {
        let words = phrase
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map { NSRegularExpression.escapedPattern(for: String($0)) }

        let pattern: String
        if words.isEmpty {
            pattern = #"\bnote[,\.\s]+that\b"#
        } else {
            // Allow optional comma/pause between wake-phrase words (e.g., "note, that")
            pattern = #"\b"# + words.joined(separator: #"[,\.\-\s]+"#) + #"\b"#
        }

        return (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]))
            ?? (try! NSRegularExpression(pattern: #"\bnote\s+that\b"#, options: [.caseInsensitive]))
    }
}
