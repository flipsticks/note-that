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
    /// True when the matched trigger itself contains essential details (e.g. "change heading 2", "draw a rectangle")
    /// that have been kept inside `textAfterPhrase`.
    public let preserveMatchedPhrase: Bool

    public init(
        command: VoiceCommandType,
        occurrenceIndex: Int,
        matchedPhrase: String = "",
        textBeforePhrase: String,
        textAfterPhrase: String,
        preserveMatchedPhrase: Bool = false
    ) {
        self.command = command
        self.occurrenceIndex = occurrenceIndex
        self.matchedPhrase = matchedPhrase
        self.textBeforePhrase = textBeforePhrase
        self.textAfterPhrase = textAfterPhrase
        self.preserveMatchedPhrase = preserveMatchedPhrase
    }
}

/// Detects classroom voice commands ("note that", "scrub that", "let's change that", "draw that",
/// "new topic", and "vocab"/"vocabulary word") plus distinct natural variations with contraction
/// tolerance, collision protection, and deterministic occurrence indexing so cumulative volatile
/// speech from `SpeechTranscriber` never double-fires the same spoken trigger.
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
        self.noteRegex = Self.buildNoteRegex(for: effNote)
        self.scrubRegex = Self.buildScrubRegex(for: effScrub)
        self.editRegex = Self.buildEditRegex(for: effEdit)
        self.drawRegex = Self.buildDrawRegex(for: effDraw)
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
        noteRegex = Self.buildNoteRegex(for: effNote)
        scrubRegex = Self.buildScrubRegex(for: effScrub)
        editRegex = Self.buildEditRegex(for: effEdit)
        drawRegex = Self.buildDrawRegex(for: effDraw)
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
        let lowerNote = n.lowercased()
        if lowerNote == "note that" || lowerNote == "let's note that" || lowerNote == "lets note that" {
            hints.append(contentsOf: [
                "let's note that", "write that down", "jot that down",
                "pop that on the board", "put that on the board",
                "add that to the board", "capture that", "make a note of that"
            ])
        }
        let lowerScrub = s.lowercased()
        if lowerScrub == "scrub that" {
            hints.append(contentsOf: [
                "scratch that", "erase that", "undo that",
                "delete the last point", "remove the last point",
                "take that off the board", "rub that out"
            ])
        }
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
        if lowerEdit == "let's change that" || lowerEdit == "lets change that" || lowerEdit == "change that" {
            hints.append(contentsOf: [
                "let's fix that", "let's edit that", "let's update that",
                "update the board", "make a change", "change heading", "rename heading"
            ])
        }
        let lowerDraw = d.lowercased()
        if lowerDraw == "draw that" {
            hints.append(contentsOf: [
                "sketch that", "leave a drawing space", "add a drawing box",
                "draw a square", "draw a rectangle", "draw a circle"
            ])
        }
        if t.lowercased() == "new topic" {
            hints.append(contentsOf: [
                "new heading", "next topic", "next heading", "next section",
                "let's move on", "time to move on", "move on to a new topic", "switch topics"
            ])
        }
        let lowerVocab = v.lowercased()
        if lowerVocab == "vocab" || lowerVocab == "vocabulary word" || lowerVocab == "vocab word" {
            hints.append(contentsOf: [
                "vocab", "Vocab", "vocab word", "vocabulary word", "Vocabulary word",
                "key term", "glossary word", "define the word"
            ])
        }
        return hints
    }

    /// Strips the latest occurrence of `command`'s trigger phrase from cumulative volatile speech
    /// and returns only what was spoken after it (keeping detail-bearing triggers like "draw a rectangle"
    /// or "change heading 2" intact).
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
        let matches = targetRegex.matches(in: trimmed, options: [], range: nsRange)
        let chosenMatch: NSTextCheckingResult?
        if command == .edit {
            // For leading edits, strip from the first edit cue in the utterance so nested edit words stay intact.
            chosenMatch = matches.first
        } else {
            chosenMatch = matches.last
        }
        guard let targetMatch = chosenMatch,
              let swiftRange = Range(targetMatch.range, in: trimmed) else {
            return trimmed
        }

        let matchedText = String(trimmed[swiftRange])
        let after = Self.cleanEdgePunctuation(String(trimmed[swiftRange.upperBound...]))
        if Self.shouldPreserveMatchedPhrase(command: command, matchedPhrase: matchedText) {
            return [matchedText, after]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }
        return after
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

        // Leading .edit utterance ownership: when "let's change that ..." starts an edit instruction,
        // keep ownership of the rest of the utterance even if words like "new heading", "delete that",
        // "draw a square", or "vocab word" appear inside the edit instruction itself.
        if let lastEditIdx = ordered.lastIndex(where: { $0.command == .edit }),
           let editRange = Range(ordered[lastEditIdx].range, in: trimmed) {
            let afterEditRaw = Self.cleanEdgePunctuation(String(trimmed[editRange.upperBound...]))
            if !afterEditRaw.isEmpty && lastEditIdx < ordered.count - 1 {
                let matchedEdit = String(trimmed[editRange])
                let preserve = Self.shouldPreserveMatchedPhrase(command: .edit, matchedPhrase: matchedEdit)
                let beforeEdit = Self.cleanEdgePunctuation(String(trimmed[..<editRange.lowerBound]))
                let effectiveAfter = preserve
                    ? [matchedEdit, afterEditRaw].filter { !$0.isEmpty }.joined(separator: " ")
                    : afterEditRaw
                return VoiceCommandMatch(
                    command: .edit,
                    occurrenceIndex: lastEditIdx + 1,
                    matchedPhrase: matchedEdit,
                    textBeforePhrase: beforeEdit,
                    textAfterPhrase: effectiveAfter,
                    preserveMatchedPhrase: preserve
                )
            }
        }

        guard let last = ordered.last,
              let lastRange = Range(last.range, in: trimmed) else {
            return nil
        }

        let afterLastRaw = Self.cleanEdgePunctuation(String(trimmed[lastRange.upperBound...]))

        // Smart non-doubling merge:
        // "Vocab: bauble means an ornament. Note that." -> single .vocab match
        // "Draw a rectangle of a castle. Write that down." -> single .draw match
        if ordered.count >= 2,
           last.command == .note,
           afterLastRaw.isEmpty {
            let prev = ordered[ordered.count - 2]
            if (prev.command == .vocab || prev.command == .draw),
               let prevRange = Range(prev.range, in: trimmed) {
                let prevMatched = String(trimmed[prevRange])
                let preservePrev = Self.shouldPreserveMatchedPhrase(command: prev.command, matchedPhrase: prevMatched)
                let beforePrev = Self.cleanEdgePunctuation(String(trimmed[..<prevRange.lowerBound]))
                let between = Self.cleanEdgePunctuation(String(trimmed[prevRange.upperBound..<lastRange.lowerBound]))
                let effectiveAfter = preservePrev
                    ? [prevMatched, between].filter { !$0.isEmpty }.joined(separator: " ")
                    : between
                return VoiceCommandMatch(
                    command: prev.command,
                    occurrenceIndex: ordered.count - 1,
                    matchedPhrase: prevMatched,
                    textBeforePhrase: beforePrev,
                    textAfterPhrase: effectiveAfter,
                    preserveMatchedPhrase: preservePrev
                )
            }
        }

        let matchedText = String(trimmed[lastRange])
        let preserve = Self.shouldPreserveMatchedPhrase(command: last.command, matchedPhrase: matchedText)
        let before = Self.cleanEdgePunctuation(String(trimmed[..<lastRange.lowerBound]))
        let effectiveAfter = preserve
            ? [matchedText, afterLastRaw].filter { !$0.isEmpty }.joined(separator: " ")
            : afterLastRaw

        return VoiceCommandMatch(
            command: last.command,
            occurrenceIndex: ordered.count,
            matchedPhrase: matchedText,
            textBeforePhrase: before,
            textAfterPhrase: effectiveAfter,
            preserveMatchedPhrase: preserve
        )
    }

    private static func shouldPreserveMatchedPhrase(command: VoiceCommandType, matchedPhrase: String) -> Bool {
        let lower = matchedPhrase.lowercased()
        switch command {
        case .edit:
            return lower.contains("heading") || lower.contains("section") || lower.contains("topic")
        case .draw:
            return lower.contains("square") || lower.contains("rectangle") || lower.contains("rectangular") || lower.contains("circle")
        case .scrub:
            return lower.contains("heading") || lower.contains("section")
        case .note, .newTopic, .vocab:
            return false
        }
    }

    private static func cleanEdgePunctuation(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:-"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedPhrase(_ raw: String, fallback: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fallback : cleaned
    }

    private static func phrasePatternFragment(for phrase: String) -> String {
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
        return tokenPatterns.joined(separator: #"[,\.\-\s]+"#)
    }

    private static func compilePattern(_ alternatives: [String], fallback: String) -> NSRegularExpression {
        let body = alternatives.filter { !$0.isEmpty }.joined(separator: "|")
        let pattern = #"\b(?:"# + body + #")\b"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            return regex
        }
        return (try? NSRegularExpression(pattern: fallback, options: [.caseInsensitive]))
            ?? (try! NSRegularExpression(pattern: #"\bnote\s+that\b"#, options: [.caseInsensitive]))
    }

    private static func buildNoteRegex(for phrase: String) -> NSRegularExpression {
        let custom = phrasePatternFragment(for: phrase)
        let norm = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if norm == "note that" || norm == "let's note that" || norm == "lets note that" {
            let sep = #"[,\.\-\s]+"#
            let optLead = #"(?:(?:let'?s|let"# + sep + #"us)"# + sep + #")?"#
            return compilePattern([
                optLead + #"note"# + sep + #"(?:that|this"# + sep + #"down|that"# + sep + #"down)"#,
                optLead + #"(?:write|jot|get)"# + sep + #"(?:that|this)"# + sep + #"down"#,
                optLead + #"(?:pop|put|add)"# + sep + #"(?:that|this)"# + sep + #"(?:on|onto|to)"# + sep + #"the"# + sep + #"board"#,
                optLead + #"capture"# + sep + #"(?:that|this)"#,
                #"(?:take"# + sep + #"note|make"# + sep + #"a"# + sep + #"note)"# + sep + #"of"# + sep + #"(?:that|this)"#
            ], fallback: #"\bnote[,\.\-\s]+that\b"#)
        }
        return compilePattern([custom], fallback: #"\bnote[,\.\-\s]+that\b"#)
    }

    private static func buildScrubRegex(for phrase: String) -> NSRegularExpression {
        let custom = phrasePatternFragment(for: phrase)
        let norm = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if norm == "scrub that" {
            let sep = #"[,\.\-\s]+"#
            let optLead = #"(?:(?:let'?s|let"# + sep + #"us)"# + sep + #")?"#
            return compilePattern([
                optLead + #"(?:scrub|scratch|erase|undo)"# + sep + #"that"#,
                #"(?:scrub|delete|remove)"# + sep + #"(?:the"# + sep + #")?last"# + sep + #"(?:point|note|one|heading)"#,
                #"(?:delete|remove)"# + sep + #"that(?:"# + sep + #"(?:point|note|one|heading))?"#,
                #"take"# + sep + #"that"# + sep + #"off(?:"# + sep + #"the"# + sep + #"board)?"#,
                #"rub"# + sep + #"that"# + sep + #"out"#
            ], fallback: #"\bscrub[,\.\-\s]+that\b"#)
        }
        return compilePattern([custom], fallback: #"\bscrub[,\.\-\s]+that\b"#)
    }

    private static func buildEditRegex(for phrase: String) -> NSRegularExpression {
        let custom = phrasePatternFragment(for: phrase)
        let norm = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if norm == "let's change that" || norm == "lets change that" || norm == "let us change that" || norm == "change that" {
            let sep = #"[,\.\-\s]+"#
            let numTok = #"(?:#?\d+|one|two|three|four|five|six|seven|eight|nine|ten)"#
            return compilePattern([
                #"(?:let'?s|let"# + sep + #"us|can"# + sep + #"we|please|actually)"# + sep + #"(?:change|edit|fix|update|revise|modify)"# + sep + #"(?:that|this|the"# + sep + #"board|the"# + sep + #"notes?)"#,
                #"(?:edit|fix|revise|modify)"# + sep + #"(?:that|the"# + sep + #"board)"#,
                #"(?:update|change)"# + sep + #"the"# + sep + #"board"#,
                #"make"# + sep + #"a"# + sep + #"change(?:"# + sep + #"to"# + sep + #"(?:that|the"# + sep + #"board))?"#,
                #"(?:change|edit|rename|update|fix)"# + sep + #"(?:heading|section|topic)"# + sep + numTok
            ], fallback: #"\b(?:let'?s|let\s+us)\s+change\s+that\b"#)
        }
        return compilePattern([custom], fallback: #"\b(?:let'?s|let\s+us)\s+change\s+that\b"#)
    }

    private static func buildDrawRegex(for phrase: String) -> NSRegularExpression {
        let custom = phrasePatternFragment(for: phrase)
        let norm = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if norm == "draw that" {
            let sep = #"[,\.\-\s]+"#
            let optLead = #"(?:(?:let'?s|let"# + sep + #"us)"# + sep + #")?"#
            return compilePattern([
                optLead + #"(?:draw|sketch)"# + sep + #"(?:that|this)"#,
                #"(?:leave|make|add|reserve)"# + sep + #"(?:a"# + sep + #")?(?:blank"# + sep + #")?(?:drawing"# + sep + #")?space"# + sep + #"(?:for|to"# + sep + #"(?:draw|sketch))"#,
                #"(?:add|insert|put|leave)"# + sep + #"(?:a"# + sep + #")?(?:drawing|sketch|diagram)"# + sep + #"(?:box|space)"#,
                #"(?:(?:let'?s|let"# + sep + #"us|please)"# + sep + #")?(?:draw|sketch)"# + sep + #"(?:a"# + sep + #"|in"# + sep + #"(?:a"# + sep + #")?)?(?:square|rectangle|rectangular|circle)"#
            ], fallback: #"\bdraw[,\.\-\s]+that\b"#)
        }
        return compilePattern([custom], fallback: #"\bdraw[,\.\-\s]+that\b"#)
    }

    private static func buildVocabRegex(for phrase: String) -> NSRegularExpression {
        let custom = phrasePatternFragment(for: phrase)
        let normalized = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized == "vocab" || normalized == "vocabulary word" || normalized == "vocab word" {
            let sep = #"[,\.\-\s]+"#
            return compilePattern([
                #"(?:(?:new|add"# + sep + #"(?:a"# + sep + #")?)"# + sep + #")?vocab(?:ulary)?"# + sep + #"(?:word|term)"#,
                #"vocab"#,
                #"(?:glossary|key)"# + sep + #"(?:word|term)"#,
                #"define"# + sep + #"(?:the"# + sep + #")?(?:word|term)"#
            ], fallback: #"\b(?:vocab(?:[,\.\-\s]+word)?|vocabulary[,\.\-\s]+word)\b"#)
        }
        return compilePattern([custom], fallback: #"\bvocab\b"#)
    }

    private static func buildNewTopicRegex(for phrase: String) -> NSRegularExpression {
        let custom = phrasePatternFragment(for: phrase)
        let normalized = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized == "new topic" {
            let sep = #"[,\.\-\s]+"#
            return compilePattern([
                #"(?:let'?s|let"# + sep + #"us|time"# + sep + #"to)"# + sep + #"move"# + sep + #"on(?:"# + sep + #"to(?:"# + sep + #"(?:a|the))?"# + sep + #"(?:new|next)"# + sep + #"(?:topic|heading|section|point))?"#,
                #"(?:move|moving)"# + sep + #"on"# + sep + #"to(?:"# + sep + #"(?:a|the))?"# + sep + #"(?:new|next)"# + sep + #"(?:topic|heading|section|point)"#,
                #"(?:(?:let'?s|let"# + sep + #"us|start"# + sep + #"(?:a"# + sep + #")?)"# + sep + #")?(?:new|next)"# + sep + #"(?:topic|heading|section)"#,
                #"(?:let'?s|let"# + sep + #"us)"# + sep + #"(?:switch|change)"# + sep + #"(?:the"# + sep + #")?topics?"#,
                #"switch"# + sep + #"topics"#
            ], fallback: #"\b(?:new|next)[,\.\-\s]+(?:topic|heading)\b"#)
        }
        return compilePattern([custom], fallback: #"\bnew[,\.\-\s]+topic\b"#)
    }

    private static func buildCommandRegex(for phrase: String) -> NSRegularExpression {
        compilePattern([phrasePatternFragment(for: phrase)], fallback: #"\bnote[,\.\-\s]+that\b"#)
    }
}

