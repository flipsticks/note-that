import Foundation

public struct TranscriptSegment: Equatable, Sendable {
    public let text: String
    public let timestamp: Date

    public init(text: String, timestamp: Date = Date()) {
        self.text = text
        self.timestamp = timestamp
    }
}

/// Strictly in-memory rolling transcript buffer designed for classroom privacy.
/// Automatically purges speech older than `retentionSeconds` and never writes to disk.
public final class RollingTranscriptBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var segments: [TranscriptSegment] = []
    private var lastCapturedCutoff: Date?
    public var retentionSeconds: TimeInterval

    public init(retentionSeconds: TimeInterval = 60) {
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

    /// Returns recent speech within `windowSeconds`, focusing on speech spoken AFTER
    /// the last captured note (unless nothing new was said since, in which case it falls back
    /// to the full window).
    public func recentContext(windowSeconds: TimeInterval? = nil, now: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }

        pruneLocked(referenceDate: now)
        let effectiveWindow = windowSeconds ?? retentionSeconds
        let windowStart = now.addingTimeInterval(-effectiveWindow)

        let effectiveStart: Date
        if let cutoff = lastCapturedCutoff, cutoff > windowStart {
            let sinceCutoff = segments.filter { $0.timestamp > cutoff }
            effectiveStart = sinceCutoff.isEmpty ? windowStart : cutoff
        } else {
            effectiveStart = windowStart
        }

        let relevant = segments.filter { $0.timestamp >= effectiveStart }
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

    private func pruneLocked(referenceDate: Date) {
        let cutoff = referenceDate.addingTimeInterval(-retentionSeconds)
        segments.removeAll { $0.timestamp < cutoff }
    }
}
