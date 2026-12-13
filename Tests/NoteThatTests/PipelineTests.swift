import Foundation
import Testing
@testable import NoteThatCore

@Suite("Note That Offline Pipeline Tests")
struct PipelineTests {

    @Test("WakePhraseDetector catches natural variations and ignores false positives")
    func wakePhraseDetection() {
        let detector = WakePhraseDetector(wakePhrase: "note that", cooldownSeconds: 3.5)
        let t0 = Date(timeIntervalSince1970: 1_000)

        #expect(detector.containsPhrase(in: "You all know that cells need energy.") == false)
        #expect(detector.detect(in: "You all know that cells need energy.", now: t0) == nil)

        #expect(detector.containsPhrase(in: "Photosynthesis turns sunlight into glucose. Note that.") == true)
        let m1 = detector.detect(
            in: "So photosynthesis turns sunlight into chemical energy. Note that.",
            now: t0.addingTimeInterval(1)
        )
        #expect(m1 != nil)
        #expect(m1?.textBeforePhrase == "So photosynthesis turns sunlight into chemical energy")
        #expect(m1?.textAfterPhrase == "")

        // Cooldown prevents duplicate firing
        let dup = detector.detect(
            in: "chemical energy. Note that.",
            now: t0.addingTimeInterval(2.5)
        )
        #expect(dup == nil)

        let m2 = detector.detect(
            in: "Note, that mitochondria generate ATP for the cell.",
            now: t0.addingTimeInterval(6.0)
        )
        #expect(m2 != nil)
        #expect(m2?.textBeforePhrase == "")
        #expect(m2?.textAfterPhrase == "mitochondria generate ATP for the cell")
    }

    @Test("RollingTranscriptBuffer enforces privacy retention window and post-note focus")
    func rollingTranscriptPrivacyAndFocus() {
        let buffer = RollingTranscriptBuffer(retentionSeconds: 45)
        let t0 = Date(timeIntervalSince1970: 10_000)

        buffer.append("Old announcement about homework due Friday.", at: t0)
        buffer.append("First point about tectonic plates shifting.", at: t0.addingTimeInterval(30))
        buffer.markNoteCaptured(at: t0.addingTimeInterval(31))
        buffer.append("Second point about earthquakes at fault lines.", at: t0.addingTimeInterval(40))

        let recent = buffer.recentContext(windowSeconds: 45, now: t0.addingTimeInterval(50))
        #expect(!recent.contains("homework"))
        #expect(!recent.contains("tectonic"))
        #expect(recent.contains("earthquakes at fault lines"))

        buffer.clear()
        #expect(buffer.segmentCount == 0)
        #expect(buffer.recentContext(now: t0.addingTimeInterval(51)).isEmpty)
    }

    @Test("NoteExporter produces clean Markdown, Cornell Notes PDF across all 4 fonts, and transcript")
    func exportMarkdownAndPDF() {
        let notes = [
            ClassroomNote(
                heading: "Photosynthesis Converts Light Energy",
                takeaway: "Chloroplasts use sunlight, water, and carbon dioxide to synthesize glucose."
            ),
            ClassroomNote(
                heading: "Always Check Units Before Plugging In Numbers",
                takeaway: ""
            ),
            ClassroomNote(
                heading: "Stomata Regulate Gas Exchange",
                takeaway: "Tiny leaf pores open to absorb carbon dioxide while minimizing water loss."
            )
        ]

        let md = NoteExporter.renderMarkdown(lessonTitle: "Biology — Plant Energy", notes: notes)
        #expect(md.contains("# Biology — Plant Energy"))
        #expect(md.contains("## 1. Photosynthesis Converts Light Energy"))
        #expect(md.contains("## 3. Stomata Regulate Gas Exchange"))

        for layout in NoteLayoutStyle.allCases {
            for style in BoardFontStyle.allCases {
                let pdfData = NoteExporter.renderPDFData(
                    lessonTitle: "Biology — Plant Energy",
                    notes: notes,
                    includeTakeaways: true,
                    fontStyle: style,
                    showNumbers: true,
                    layoutStyle: layout
                )
                #expect(pdfData != nil)
                #expect((pdfData?.count ?? 0) > 1000)
                if let pdfData {
                    let header = String(decoding: pdfData.prefix(5), as: UTF8.self)
                    #expect(header == "%PDF-")
                }
            }
        }

        let transcript = NoteExporter.renderTranscriptText(
            lessonTitle: "Biology — Plant Energy",
            entries: [
                LiveTranscriptEntry(text: "Let's talk about how plants make food.", triggeredNote: false),
                LiveTranscriptEntry(text: "Photosynthesis turns sunlight into glucose. Note that.", triggeredNote: true)
            ]
        )
        #expect(transcript.contains("[NOTE]"))
        #expect(transcript.contains("Photosynthesis turns sunlight into glucose"))
    }

    @Test("NoteDistiller runs Qwen 3 4B Metal worker fast and accurately on messy classroom speech")
    func qwen3MetalWorkerDistillation() async {
        let distiller = NoteDistiller()
        let status = await distiller.configure(tier: .standard, customModelURL: nil)
        defer { Task { await distiller.shutdown() } }

        print("Configured engine status:", status.detail)
        let messyTranscript = """
        Okay everyone settle down for a second, great question Maya. So what Maya just pointed out \
        is super important—when the Federal Reserve raises interest rates, borrowing money becomes \
        more expensive for banks and businesses, which tends to cool down spending and slow inflation.
        """

        let t0 = ContinuousClock.now
        let result = await distiller.distill(
            recentTranscript: messyTranscript,
            existingHeadings: ["Supply and Demand Equilibrium"],
            lessonTitle: "Economics — Monetary Policy"
        )
        let elapsed = t0.duration(to: .now)
        print("Qwen3-4B Economics (\(elapsed)) -> Heading:", result.heading, "| Takeaway:", result.takeaway, "| Engine:", result.engineUsed)

        #expect(!result.heading.isEmpty)
        #expect(result.heading.split(separator: " ").count <= 12)
        #expect(result.engineUsed.contains("Qwen"))

        // Verify casual teacher point stays faithful to speaker's own simple words
        let casualTranscript = "Yeah so like always read the whole question twice before you start writing your answer."
        let t1 = ContinuousClock.now
        let casual = await distiller.distill(
            recentTranscript: casualTranscript,
            existingHeadings: [result.heading],
            lessonTitle: "Exam Skills"
        )
        print("Qwen3-4B Casual (\(t1.duration(to: .now))) -> Heading:", casual.heading, "| Takeaway:", casual.takeaway)
        #expect(!casual.heading.isEmpty)
        #expect(casual.heading.lowercased().contains("read") || casual.heading.lowercased().contains("question"))
    }

    @Test("End-to-end offline audio: SpeechTranscriber -> WakePhrase -> Qwen 3 4B Metal worker")
    func endToEndSpeechTranscriberToDistilledNote() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
        let aiffURL = tmpDir.appendingPathComponent("notethat_e2e_\(UUID().uuidString).aiff")
        defer { try? FileManager.default.removeItem(at: aiffURL) }

        let spokenLine = "So remember class, when water freezes, hydrogen bonds form a crystalline lattice that takes up more space than liquid water, which is why ice floats. Note that."
        let sayProc = Process()
        sayProc.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        sayProc.arguments = ["-o", aiffURL.path, spokenLine]
        try sayProc.run()
        sayProc.waitUntilExit()
        #expect(sayProc.terminationStatus == 0)

        let tSpeech = ContinuousClock.now
        let transcript = try await LiveSpeechEngine.transcribeAudioFile(
            at: aiffURL,
            contextualStrings: ["note that", "hydrogen bonds", "crystalline lattice"]
        )
        print("E2E SpeechTranscriber (\(tSpeech.duration(to: .now))):", transcript)
        #expect(!transcript.isEmpty)

        let detector = WakePhraseDetector(wakePhrase: "note that")
        let match = detector.detect(in: transcript)
        #expect(match != nil)

        let distiller = NoteDistiller()
        _ = await distiller.configure(tier: .standard, customModelURL: nil)
        defer { Task { await distiller.shutdown() } }

        let tLLM = ContinuousClock.now
        let distilled = await distiller.distill(
            recentTranscript: match?.textBeforePhrase ?? transcript,
            highlightedAfterPhrase: match?.textAfterPhrase ?? "",
            lessonTitle: "Chemistry — Water Properties"
        )
        print("E2E Qwen3-4B (\(tLLM.duration(to: .now))) -> Heading:", distilled.heading, "| Takeaway:", distilled.takeaway)
        #expect(!distilled.heading.isEmpty)
        #expect(distilled.heading.lowercased().contains("ice") || distilled.heading.lowercased().contains("water") || distilled.heading.lowercased().contains("hydrogen"))
    }
}
