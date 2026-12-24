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

// MARK: - Multi-Command Voice Detector (Anti-Doubling)

public enum VoiceCommandType: String, Equatable, Sendable {
    case note
    case scrub
    case edit
    case draw
    case newTopic
    case vocab
}

public struct VoiceCommandMatch: Equatable, Sendable {
    public let command: VoiceCommandType
    /// 1-based total count of command occurrences in the utterance text up to this match.
    /// Used for per-utterance deduplication so a single "note that" never fires twice in a long sentence.
    public let occurrenceIndex: Int
    public let matchedPhrase: String
    public let textBeforePhrase: String
    public let textAfterPhrase: String

    public init(
        command: VoiceCommandType,
        occurrenceIndex: Int,
        matchedPhrase: String = "",
        textBeforePhrase: String,
        textAfterPhrase: String
    ) {
        self.command = command
        self.occurrenceIndex = occurrenceIndex
        self.matchedPhrase = matchedPhrase
        self.textBeforePhrase = textBeforePhrase
        self.textAfterPhrase = textAfterPhrase
    }
}

/// Detects classroom voice commands ("note that", "scrub that", "let's change that", "draw that",
/// "new topic", and "vocab"/"vocabulary word") with contraction tolerance and deterministic occurrence
/// indexing so cumulative volatile speech from `SpeechTranscriber` can never double-fire the same spoken trigger.
public final class VoiceCommandDetector: @unchecked Sendable {
    private let lock = NSLock()
    private var notePhrase: String
    private var scrubPhrase: String
    private var editPhrase: String
    private var drawPhrase: String
    private var newTopicPhrase: String
    private var vocabPhrase: String
    private var noteRegex: NSRegularExpression
    private var scrubRegex: NSRegularExpression
    private var editRegex: NSRegularExpression
    private var drawRegex: NSRegularExpression
    private var newTopicRegex: NSRegularExpression
    private var vocabRegex: NSRegularExpression

    public init(
        notePhrase: String = "note that",
        scrubPhrase: String = "scrub that",
        editPhrase: String = "let's change that",
        drawPhrase: String = "draw that",
        newTopicPhrase: String = "new topic",
        vocabPhrase: String = "vocab"
    ) {
        let effNote = Self.normalizedPhrase(notePhrase, fallback: "note that")
        let effScrub = Self.normalizedPhrase(scrubPhrase, fallback: "scrub that")
        let effEdit = Self.normalizedPhrase(editPhrase, fallback: "let's change that")
        let effDraw = Self.normalizedPhrase(drawPhrase, fallback: "draw that")
        let effTopic = Self.normalizedPhrase(newTopicPhrase, fallback: "new topic")
        let effVocab = Self.normalizedPhrase(vocabPhrase, fallback: "vocab")
        self.notePhrase = effNote
        self.scrubPhrase = effScrub
        self.editPhrase = effEdit
        self.drawPhrase = effDraw
        self.newTopicPhrase = effTopic
        self.vocabPhrase = effVocab
        self.noteRegex = Self.buildCommandRegex(for: effNote)
        self.scrubRegex = Self.buildCommandRegex(for: effScrub)
        self.editRegex = Self.buildCommandRegex(for: effEdit)
        self.drawRegex = Self.buildCommandRegex(for: effDraw)
        self.newTopicRegex = Self.buildNewTopicRegex(for: effTopic)
        self.vocabRegex = Self.buildVocabRegex(for: effVocab)
    }

    public func updatePhrases(
        note: String,
        scrub: String,
        edit: String,
        draw: String,
        newTopic: String,
        vocab: String
    ) {
        let effNote = Self.normalizedPhrase(note, fallback: "note that")
        let effScrub = Self.normalizedPhrase(scrub, fallback: "scrub that")
        let effEdit = Self.normalizedPhrase(edit, fallback: "let's change that")
        let effDraw = Self.normalizedPhrase(draw, fallback: "draw that")
        let effTopic = Self.normalizedPhrase(newTopic, fallback: "new topic")
        let effVocab = Self.normalizedPhrase(vocab, fallback: "vocab")
        lock.lock()
        notePhrase = effNote
        scrubPhrase = effScrub
        editPhrase = effEdit
        drawPhrase = effDraw
        newTopicPhrase = effTopic
        vocabPhrase = effVocab
        noteRegex = Self.buildCommandRegex(for: effNote)
        scrubRegex = Self.buildCommandRegex(for: effScrub)
        editRegex = Self.buildCommandRegex(for: effEdit)
        drawRegex = Self.buildCommandRegex(for: effDraw)
        newTopicRegex = Self.buildNewTopicRegex(for: effTopic)
        vocabRegex = Self.buildVocabRegex(for: effVocab)
        lock.unlock()
    }

    public func updatePhrases(
        note: String,
        scrub: String,
        edit: String,
        draw: String,
        newTopic: String
    ) {
        lock.lock()
        let currentVocab = vocabPhrase
        lock.unlock()
        updatePhrases(note: note, scrub: scrub, edit: edit, draw: draw, newTopic: newTopic, vocab: currentVocab)
    }

    public func updatePhrases(note: String, scrub: String, edit: String) {
        lock.lock()
        let currentDraw = drawPhrase
        let currentTopic = newTopicPhrase
        let currentVocab = vocabPhrase
        lock.unlock()
        updatePhrases(note: note, scrub: scrub, edit: edit, draw: currentDraw, newTopic: currentTopic, vocab: currentVocab)
    }

    public func allContextualHints() -> [String] {
        lock.lock()
        let n = notePhrase
        let s = scrubPhrase
        let e = editPhrase
        let d = drawPhrase
        let t = newTopicPhrase
        let v = vocabPhrase
        lock.unlock()

        var hints: [String] = [
            n, n.capitalized,
            s, s.capitalized,
            e, e.capitalized,
            d, d.capitalized,
            t, t.capitalized,
            v, v.capitalized
        ]
        let lowerEdit = e.lowercased()
        if lowerEdit.hasPrefix("let's ") {
            let suffix = String(e.dropFirst(6))
            hints.append("lets \(suffix)")
            hints.append("let us \(suffix)")
        } else if lowerEdit.hasPrefix("lets ") {
            let suffix = String(e.dropFirst(5))
            hints.append("let's \(suffix)")
            hints.append("let us \(suffix)")
        }
        if t.lowercased() == "new topic" {
            hints.append(contentsOf: ["new heading", "next topic", "next heading", "move on to a new topic"])
        }
        let lowerVocab = v.lowercased()
        if lowerVocab == "vocab" || lowerVocab == "vocabulary word" {
            hints.append(contentsOf: ["vocab", "Vocab", "vocab word", "vocabulary word", "Vocabulary word"])
        }
        return hints
    }

    /// Strips the latest occurrence of `command`'s trigger phrase from cumulative volatile speech
    /// and returns only what was spoken after it (used to avoid duplicating "let's change that" in drafts).
    public func stripLeadingCommandPhrase(from text: String, command: VoiceCommandType) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        lock.lock()
        let targetRegex: NSRegularExpression
        switch command {
        case .note: targetRegex = noteRegex
        case .scrub: targetRegex = scrubRegex
        case .edit: targetRegex = editRegex
        case .draw: targetRegex = drawRegex
        case .newTopic: targetRegex = newTopicRegex
        case .vocab: targetRegex = vocabRegex
        }
        lock.unlock()

        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        guard let lastMatch = targetRegex.matches(in: trimmed, options: [], range: nsRange).last,
              let swiftRange = Range(lastMatch.range, in: trimmed) else {
            return trimmed
        }

        return String(trimmed[swiftRange.upperBound...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:-"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func containsAnyCommand(in text: String) -> Bool {
        scanLatest(in: text) != nil
    }

    public func scanLatest(in text: String) -> VoiceCommandMatch? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        lock.lock()
        let rules: [(VoiceCommandType, NSRegularExpression)] = [
            (.edit, editRegex),
            (.scrub, scrubRegex),
            (.draw, drawRegex),
            (.newTopic, newTopicRegex),
            (.vocab, vocabRegex),
            (.note, noteRegex)
        ]
        lock.unlock()

        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        var candidates: [(range: NSRange, command: VoiceCommandType)] = []
        for (command, regex) in rules {
            for m in regex.matches(in: trimmed, options: [], range: nsRange) {
                candidates.append((m.range, command))
            }
        }
        guard !candidates.isEmpty else { return nil }

        // Sort by start position ascending, preferring longer matches when two overlap.
        candidates.sort { lhs, rhs in
            if lhs.range.location != rhs.range.location {
                return lhs.range.location < rhs.range.location
            }
            return lhs.range.length > rhs.range.length
        }

        var ordered: [(range: NSRange, command: VoiceCommandType)] = []
        for item in candidates {
            if let prev = ordered.last, item.range.location < (prev.range.location + prev.range.length) {
                continue
            }
            ordered.append(item)
        }

        guard let last = ordered.last,
              let lastRange = Range(last.range, in: trimmed) else {
            return nil
        }

        let afterLast = String(trimmed[lastRange.upperBound...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:-"))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Smart non-doubling merge: "Vocab: bauble means an ornament. Note that." -> single .vocab match
        // using the vocab occurrence index so the trailing "note that" never fires a duplicate capture.
        if ordered.count >= 2,
           last.command == .note,
           afterLast.isEmpty {
            let prev = ordered[ordered.count - 2]
            if prev.command == .vocab,
               let prevRange = Range(prev.range, in: trimmed) {
                let beforePrev = String(trimmed[..<prevRange.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:-"))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let between = String(trimmed[prevRange.upperBound..<lastRange.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:-"))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return VoiceCommandMatch(
                    command: .vocab,
                    occurrenceIndex: ordered.count - 1,
                    matchedPhrase: String(trimmed[prevRange]),
                    textBeforePhrase: beforePrev,
                    textAfterPhrase: between
                )
            }
        }

        let before = String(trimmed[..<lastRange.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:-"))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return VoiceCommandMatch(
            command: last.command,
            occurrenceIndex: ordered.count,
            matchedPhrase: String(trimmed[lastRange]),
            textBeforePhrase: before,
            textAfterPhrase: afterLast
        )
    }

    private static func normalizedPhrase(_ raw: String, fallback: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fallback : cleaned
    }

    private static func buildVocabRegex(for phrase: String) -> NSRegularExpression {
        let normalized = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized == "vocab" || normalized == "vocabulary word" || normalized == "vocab word" {
            let pattern = #"\b(?:vocab(?:[,\.\-\s]+word)?|vocabulary[,\.\-\s]+word)\b"#
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                return regex
            }
        }
        return buildCommandRegex(for: phrase)
    }

    private static func buildNewTopicRegex(for phrase: String) -> NSRegularExpression {
        let normalized = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized == "new topic" {
            let pattern = #"\b(?:(?:move[,\.\-\s]+on[,\.\-\s]+to[,\.\-\s]+(?:a[,\.\-\s]+)?)?(?:new|next)[,\.\-\s]+(?:topic|heading))\b"#
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                return regex
            }
        }
        return buildCommandRegex(for: phrase)
    }

    private static func buildCommandRegex(for phrase: String) -> NSRegularExpression {
        // Keep apostrophes attached to tokens so "let's" / "don't" become flexible contraction patterns.
        let rawTokens = phrase
            .lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" })
            .map(String.init)

        var tokenPatterns: [String] = []
        var idx = 0
        while idx < rawTokens.count {
            let tok = rawTokens[idx]
            if idx == 0 && (tok == "let's" || tok == "lets") {
                tokenPatterns.append(#"(?:let'?s|let[,\.\-\s]+us)"#)
            } else if idx == 0 && tok == "let" && rawTokens.count > 1 && rawTokens[1] == "us" {
                tokenPatterns.append(#"(?:let'?s|let[,\.\-\s]+us)"#)
                idx += 2
                continue
            } else if tok.contains("'") {
                let escaped = NSRegularExpression.escapedPattern(for: tok)
                    .replacingOccurrences(of: "'", with: "'?")
                tokenPatterns.append(escaped)
            } else {
                tokenPatterns.append(NSRegularExpression.escapedPattern(for: tok))
            }
            idx += 1
        }

        let pattern: String
        if tokenPatterns.isEmpty {
            pattern = #"\bnote[,\.\-\s]+that\b"#
        } else {
            pattern = #"\b"# + tokenPatterns.joined(separator: #"[,\.\-\s]+"#) + #"\b"#
        }

        return (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]))
            ?? (try! NSRegularExpression(pattern: #"\bnote\s+that\b"#, options: [.caseInsensitive]))
    }
}

