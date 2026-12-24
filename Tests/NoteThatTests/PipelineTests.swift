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

    @Test("VoiceCommandDetector tracks occurrenceIndex to prevent doubling and recognizes scrub/edit")
    func multiCommandDetectionAndAntiDoubling() {
        let detector = VoiceCommandDetector(
            notePhrase: "note that",
            scrubPhrase: "scrub that",
            editPhrase: "let's change that"
        )

        // Cumulative volatile utterance with ONE "note that" stays at occurrenceIndex == 1
        let v1 = detector.scanLatest(in: "So note that")
        let v2 = detector.scanLatest(in: "So note that vocab conqueror means to take")
        let v3 = detector.scanLatest(in: "So note that vocab conqueror means to take control of a land by force.")
        #expect(v1?.command == .note)
        #expect(v1?.occurrenceIndex == 1)
        #expect(v2?.occurrenceIndex == 1)
        #expect(v3?.occurrenceIndex == 1)
        #expect(v3?.textAfterPhrase == "vocab conqueror means to take control of a land by force")

        // A genuinely second trigger in the same utterance increments occurrenceIndex to 2
        let two = detector.scanLatest(in: "William invaded in 1066. Note that. Also a monarch is a ruler. Note that.")
        #expect(two?.command == .note)
        #expect(two?.occurrenceIndex == 2)

        // Scrub command
        let scrub = detector.scanLatest(in: "Oops, scrub that please")
        #expect(scrub?.command == .scrub)
        #expect(scrub?.occurrenceIndex == 1)

        // Edit command contraction variations ("let's", "lets", "let us")
        let e1 = detector.scanLatest(in: "Let's change that heading to Vocabulary")
        let e2 = detector.scanLatest(in: "lets change that to say by force")
        let e3 = detector.scanLatest(in: "Let us change that and remove the last point")
        #expect(e1?.command == .edit)
        #expect(e1?.textAfterPhrase == "heading to Vocabulary")
        #expect(e2?.command == .edit)
        #expect(e3?.command == .edit)
    }

    @Test("RollingTranscriptBuffer enforces privacy retention window and expands short post-cutoff context")
    func rollingTranscriptPrivacyAndFocus() {
        let buffer = RollingTranscriptBuffer(retentionSeconds: 120)
        let t0 = Date(timeIntervalSince1970: 10_000)

        buffer.append("Old announcement about homework due Friday.", at: t0)
        buffer.append("First point about tectonic plates shifting.", at: t0.addingTimeInterval(30))
        buffer.markNoteCaptured(at: t0.addingTimeInterval(31))
        buffer.append("Second point about earthquakes at fault lines.", at: t0.addingTimeInterval(40))

        let recent = buffer.recentContext(windowSeconds: 45, now: t0.addingTimeInterval(50))
        #expect(!recent.contains("homework"))
        #expect(!recent.contains("tectonic"))
        #expect(recent.contains("earthquakes at fault lines"))

        // Short stub (< 28 chars) widens back to the full window so context isn't starved
        buffer.markNoteCaptured(at: t0.addingTimeInterval(51))
        buffer.append("Yes, by force.", at: t0.addingTimeInterval(55))
        let widened = buffer.recentContext(windowSeconds: 45, minimumChars: 28, now: t0.addingTimeInterval(60))
        #expect(widened.contains("earthquakes at fault lines"))
        #expect(widened.contains("Yes, by force."))

        buffer.clear()
        #expect(buffer.segmentCount == 0)
        #expect(buffer.recentContext(now: t0.addingTimeInterval(61)).isEmpty)
    }

    @Test("NoteDistiller parses APPEND/NEW/NONE, SIMPLE differentiated note, DIAGRAM, and edit commands")
    func structuredParsing() {
        let appendRaw = """
        ACTION: APPEND 2
        HEADING: NONE
        POINT: Monarch: a king or queen who rules a kingdom.
        SIMPLE: Monarch = king or queen ruler.
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        END
        """
        let appendParsed = NoteDistiller.parseStructuredCapture(appendRaw)
        #expect(appendParsed.action == .appendToSection(2))
        #expect(appendParsed.heading.isEmpty)
        #expect(appendParsed.point.contains("Monarch"))
        #expect(appendParsed.differentiated == "Monarch = king or queen ruler.")
        #expect(appendParsed.diagram == nil)

        let diagramRaw = """
        ACTION: NEW
        HEADING: Inflation Over Time
        POINT: NONE
        SIMPLE: Draw chart of inflation over time.
        DIAGRAM: RECTANGLE
        DIAGRAM_LABEL: Chart of inflation over time
        END
        """
        let diagParsed = NoteDistiller.parseStructuredCapture(diagramRaw)
        #expect(diagParsed.action == .newSection)
        #expect(diagParsed.heading == "Inflation Over Time")
        #expect(diagParsed.diagram == DiagramPlaceholder(shape: .rectangle, label: "Chart of inflation over time"))

        let dupRaw = """
        ACTION: NONE
        HEADING: NONE
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        END
        """
        let dupParsed = NoteDistiller.parseStructuredCapture(dupRaw)
        #expect(dupParsed.action == .noChange)

        let editRaw = """
        OP: UPDATE_HEADING
        SECTION: LAST
        POINT_INDEX: NONE
        TARGET_SECTION: NONE
        HEADING: Vocabulary
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Renamed heading
        END
        """
        let editParsed = NoteDistiller.parseEditResponse(editRaw)
        #expect(editParsed.operation == .updateHeading)
        #expect(editParsed.sectionIndex == -1)
        #expect(editParsed.heading == "Vocabulary")
        #expect(editParsed.summaryMessage == "Renamed heading")

        let moveRaw = """
        OP: MOVE_POINT
        SECTION: 2
        POINT_INDEX: 1
        TARGET_SECTION: 1
        HEADING: NONE
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Moved point
        END
        """
        let moveParsed = NoteDistiller.parseEditResponse(moveRaw)
        #expect(moveParsed.operation == .movePoint)
        #expect(moveParsed.sectionIndex == 2)
        #expect(moveParsed.pointIndex == 1)
        #expect(moveParsed.targetSectionIndex == 1)
    }

    @Test("NoteExporter produces multi-point Markdown, Cornell/Standard PDFs across all fonts and Ruled Paper theme")
    func exportMarkdownAndPDF() {
        let notes = [
            ClassroomNote(
                heading: "Photosynthesis Converts Light Energy",
                points: [
                    NotePoint(
                        text: "Chloroplasts use sunlight, water, and carbon dioxide to synthesize glucose.",
                        differentiatedText: "Sunlight + water + CO2 make glucose."
                    ),
                    NotePoint(
                        text: "Oxygen is released as a byproduct through tiny leaf pores."
                    )
                ]
            ),
            ClassroomNote(
                heading: "Leaf Structure Sketch",
                points: [
                    NotePoint(
                        diagram: DiagramPlaceholder(shape: .rectangle, label: "Cross-section diagram of a leaf")
                    ),
                    NotePoint(
                        diagram: DiagramPlaceholder(shape: .circle, label: "Stoma pore zoomed in")
                    )
                ]
            ),
            ClassroomNote(
                heading: "Always Check Units Before Plugging In Numbers",
                points: []
            )
        ]

        let md = NoteExporter.renderMarkdown(lessonTitle: "Biology — Plant Energy", notes: notes)
        #expect(md.contains("# Biology — Plant Energy"))
        #expect(md.contains("## 1. Photosynthesis Converts Light Energy"))
        #expect(md.contains("- Chloroplasts use sunlight"))
        #expect(md.contains("[Rectangle drawing space: Cross-section diagram of a leaf]"))

        for theme in [BoardTheme.whiteboard, BoardTheme.ruledPaper] {
            for layout in NoteLayoutStyle.allCases {
                for style in BoardFontStyle.allCases {
                    let pdfData = NoteExporter.renderPDFData(
                        lessonTitle: "Biology — Plant Energy",
                        notes: notes,
                        includeTakeaways: true,
                        fontStyle: style,
                        showNumbers: true,
                        layoutStyle: layout,
                        theme: theme
                    )
                    #expect(pdfData != nil)
                    #expect((pdfData?.count ?? 0) > 1000)
                    if let pdfData {
                        let header = String(decoding: pdfData.prefix(5), as: UTF8.self)
                        #expect(header == "%PDF-")
                    }
                }
            }
        }

        let transcript = NoteExporter.renderTranscriptText(
            lessonTitle: "Biology — Plant Energy",
            entries: [
                LiveTranscriptEntry(text: "Let's talk about how plants make food.", triggeredNote: false),
                LiveTranscriptEntry(text: "Photosynthesis turns sunlight into glucose. Note that.", triggeredNote: true, commandKind: .note),
                LiveTranscriptEntry(text: "Scrub that.", triggeredNote: true, commandKind: .scrub)
            ]
        )
        #expect(transcript.contains("[NOTE]"))
        #expect(transcript.contains("[SCRUB]"))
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
        print("Qwen3-4B Economics (\(elapsed)) -> Action:", result.action, "| Heading:", result.heading, "| Point:", result.takeaway, "| Simple:", result.differentiatedText, "| Engine:", result.engineUsed)

        #expect(!result.heading.isEmpty || !result.takeaway.isEmpty)
        #expect(result.engineUsed.contains("Qwen"))

        // Verify casual teacher point stays faithful to speaker's own simple words
        let casualTranscript = "Yeah so like always read the whole question twice before you start writing your answer."
        let t1 = ContinuousClock.now
        let casual = await distiller.distill(
            recentTranscript: casualTranscript,
            existingHeadings: [result.heading],
            lessonTitle: "Exam Skills"
        )
        print("Qwen3-4B Casual (\(t1.duration(to: .now))) -> Heading:", casual.heading, "| Point:", casual.takeaway, "| Simple:", casual.differentiatedText)
        let combined = (casual.heading + " " + casual.takeaway).lowercased()
        #expect(combined.contains("read") || combined.contains("question"))
    }

    @Test("End-to-end offline audio: SpeechTranscriber -> VoiceCommandDetector -> Qwen 3 4B Metal worker")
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
            contextualStrings: ["note that", "scrub that", "hydrogen bonds", "crystalline lattice"]
        )
        print("E2E SpeechTranscriber (\(tSpeech.duration(to: .now))):", transcript)
        #expect(!transcript.isEmpty)

        let detector = VoiceCommandDetector()
        let match = detector.scanLatest(in: transcript)
        #expect(match != nil)
        #expect(match?.command == .note)

        let distiller = NoteDistiller()
        _ = await distiller.configure(tier: .standard, customModelURL: nil)
        defer { Task { await distiller.shutdown() } }

        let tLLM = ContinuousClock.now
        let distilled = await distiller.distill(
            recentTranscript: match?.textBeforePhrase ?? transcript,
            highlightedAfterPhrase: match?.textAfterPhrase ?? "",
            lessonTitle: "Chemistry — Water Properties"
        )
        print("E2E Qwen3-4B (\(tLLM.duration(to: .now))) -> Heading:", distilled.heading, "| Point:", distilled.takeaway, "| Simple:", distilled.differentiatedText)
        let combined = (distilled.heading + " " + distilled.takeaway).lowercased()
        #expect(combined.contains("ice") || combined.contains("water") || combined.contains("hydrogen"))
    }
}
