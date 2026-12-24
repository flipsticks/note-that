import Foundation

public struct TranscriptSegment: Equatable, Sendable {
    public let text: String
    public let timestamp: Date

    public init(text: String, timestamp: Date = Date()) {
        self.text = text
        self.timestamp = timestamp
    }
}

public struct SplitTranscriptContext: Equatable, Sendable {
    public let earlierContext: String
    public let sinceLastCapture: String

    public init(earlierContext: String, sinceLastCapture: String) {
        self.earlierContext = earlierContext
        self.sinceLastCapture = sinceLastCapture
    }
}

/// Strictly in-memory rolling transcript buffer designed for classroom privacy.
/// Automatically purges speech older than `retentionSeconds` and never writes to disk.
public final class RollingTranscriptBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var segments: [TranscriptSegment] = []
    private var lastCapturedCutoff: Date?
    public var retentionSeconds: TimeInterval

    public init(retentionSeconds: TimeInterval = 600) {
        self.retentionSeconds = retentionSeconds
    }

    public func append(_ text: String, at timestamp: Date = Date()) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }
        pruneLocked(referenceDate: timestamp)
        segments.append(TranscriptSegment(text: trimmed, timestamp: timestamp))
    }

    /// Separates earlier background discussion from speech spoken strictly AFTER the last note capture,
    /// so the LLM knows what came before without re-capturing an older remark over a new explicit point.
    public func splitContext(
        windowSeconds: TimeInterval? = nil,
        now: Date = Date()
    ) -> SplitTranscriptContext {
        lock.lock()
        defer { lock.unlock() }

        pruneLocked(referenceDate: now)
        let effectiveWindow = windowSeconds ?? retentionSeconds
        let windowStart = now.addingTimeInterval(-effectiveWindow)

        guard let cutoff = lastCapturedCutoff, cutoff > windowStart else {
            let all = segments
                .filter { $0.timestamp >= windowStart }
                .map(\.text)
                .joined(separator: " ")
            return SplitTranscriptContext(earlierContext: "", sinceLastCapture: all)
        }

        let earlier = segments
            .filter { $0.timestamp >= windowStart && $0.timestamp <= cutoff }
            .map(\.text)
            .joined(separator: " ")
        let since = segments
            .filter { $0.timestamp > cutoff }
            .map(\.text)
            .joined(separator: " ")
        return SplitTranscriptContext(earlierContext: earlier, sinceLastCapture: since)
    }

    /// Returns recent speech spoken within the last `seconds` right before a trailing "let's change that" cue,
    /// prioritising speech spoken after the last captured note when non-empty.
    public func recentTrailingSpeech(seconds: TimeInterval = 20, now: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }

        pruneLocked(referenceDate: now)
        let windowStart = now.addingTimeInterval(-seconds)
        if let cutoff = lastCapturedCutoff, cutoff > windowStart {
            let postCutoff = segments.filter { $0.timestamp > cutoff }
            if !postCutoff.isEmpty {
                return postCutoff.map(\.text).joined(separator: " ")
            }
        }
        return segments
            .filter { $0.timestamp >= windowStart }
            .map(\.text)
            .joined(separator: " ")
    }

    /// Returns recent speech within `windowSeconds`, focusing on speech spoken AFTER
    /// the last captured note. If nothing new was said—or the post-cutoff snippet is shorter
    /// than `minimumChars`—automatically widens back to the full `windowSeconds`.
    public func recentContext(
        windowSeconds: TimeInterval? = nil,
        minimumChars: Int = 28,
        now: Date = Date()
    ) -> String {
        lock.lock()
        defer { lock.unlock() }

        pruneLocked(referenceDate: now)
        let effectiveWindow = windowSeconds ?? retentionSeconds
        let windowStart = now.addingTimeInterval(-effectiveWindow)

        if let cutoff = lastCapturedCutoff, cutoff > windowStart {
            let sinceCutoff = segments.filter { $0.timestamp > cutoff }
            let sinceText = sinceCutoff.map(\.text).joined(separator: " ")
            if sinceText.count >= minimumChars {
                return sinceText
            }
        }

        let relevant = segments.filter { $0.timestamp >= windowStart }
        return relevant.map(\.text).joined(separator: " ")
    }

    /// Returns all speech within `windowSeconds` ignoring the last note cutoff.
    public func fullRecentContext(windowSeconds: TimeInterval? = nil, now: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }

        pruneLocked(referenceDate: now)
        let effectiveWindow = windowSeconds ?? retentionSeconds
        let windowStart = now.addingTimeInterval(-effectiveWindow)
        let relevant = segments.filter { $0.timestamp >= windowStart }
        return relevant.map(\.text).joined(separator: " ")
    }

    /// Marks that a note was just captured so the next "note that" focuses cleanly on subsequent speech.
    public func markNoteCaptured(at timestamp: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        lastCapturedCutoff = timestamp
        pruneLocked(referenceDate: timestamp)
    }

    /// Immediately wipes all buffered speech from memory.
    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        segments.removeAll(keepingCapacity: false)
        lastCapturedCutoff = nil
    }

    public var segmentCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return segments.count
    }

    public var totalBufferedCharacterCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return segments.reduce(0) { $0 + $1.text.count + 1 }
    }

    private func pruneLocked(referenceDate: Date) {
        let cutoff = referenceDate.addingTimeInterval(-retentionSeconds)
        segments.removeAll { $0.timestamp < cutoff }
    }
}
