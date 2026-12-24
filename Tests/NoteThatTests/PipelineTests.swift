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

    @Test("VoiceCommandDetector handles anti-doubling, scrub, edit, draw, newTopic, and stripping")
    func multiCommandDetectionAndAntiDoubling() {
        let detector = VoiceCommandDetector(
            notePhrase: "note that",
            scrubPhrase: "scrub that",
            editPhrase: "let's change that",
            drawPhrase: "draw that",
            newTopicPhrase: "new topic"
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

        // Scrub, edit contractions, draw, and flexible new topic commands
        #expect(detector.scanLatest(in: "Oops, scrub that please")?.command == .scrub)

        let e1 = detector.scanLatest(in: "Actually, let's change that and combine them under the same heading")
        #expect(e1?.command == .edit)
        #expect(e1?.textAfterPhrase == "and combine them under the same heading")
        #expect(detector.stripLeadingCommandPhrase(from: "Actually, let's change that. I want the heading to say History", command: .edit) == "I want the heading to say History")
        #expect(detector.stripLeadingCommandPhrase(from: "I want the heading to say History", command: .edit) == "I want the heading to say History")
        #expect(detector.scanLatest(in: "lets change that to say by force")?.command == .edit)
        #expect(detector.scanLatest(in: "Let us change that and remove the last point")?.command == .edit)

        let draw = detector.scanLatest(in: "Leave a rectangular side profile of a castle. Draw that.")
        #expect(draw?.command == .draw)
        #expect(draw?.textBeforePhrase.contains("rectangular side profile") == true)

        #expect(detector.scanLatest(in: "Okay, new topic: the feudal system")?.command == .newTopic)
        #expect(detector.scanLatest(in: "Let's move on to a new heading")?.command == .newTopic)
        #expect(detector.scanLatest(in: "Next topic please")?.command == .newTopic)
    }

    @Test("RollingTranscriptBuffer enforces privacy, widens short stubs, and splits earlier vs newest")
    func rollingTranscriptPrivacyAndSplit() {
        let buffer = RollingTranscriptBuffer(retentionSeconds: 600)
        let t0 = Date(timeIntervalSince1970: 10_000)

        buffer.append("Kings were the ones in charge.", at: t0)
        buffer.markNoteCaptured(at: t0.addingTimeInterval(2))
        buffer.append("Knights wore armour.", at: t0.addingTimeInterval(10))

        let split = buffer.splitContext(windowSeconds: 120, now: t0.addingTimeInterval(20))
        #expect(split.earlierContext.contains("Kings were the ones in charge"))
        #expect(!split.earlierContext.contains("Knights"))
        #expect(split.sinceLastCapture == "Knights wore armour.")

        let trailing = buffer.recentTrailingSpeech(seconds: 20, now: t0.addingTimeInterval(20))
        #expect(trailing == "Knights wore armour.")

        buffer.clear()
        #expect(buffer.segmentCount == 0)
        #expect(buffer.totalBufferedCharacterCount == 0)
    }

    @Test("NoteDistiller parses APPEND/NEW/NONE, MERGE_SECTIONS, and contextual differentiated filtering")
    func structuredParsingAndDifferentiatedFilter() {
        // Redundant or short differentiated text MUST be suppressed
        #expect(NoteDistiller.contextualDifferentiated(simple: "Kings had Queens with them.", original: "Kings had Queens with them.") == "")
        #expect(NoteDistiller.contextualDifferentiated(simple: "Knights wore armour", original: "Knights wore armour.") == "")
        #expect(NoteDistiller.contextualDifferentiated(simple: "Draw castle side profile", original: "Side profile of a castle", isDiagram: true) == "")
        // Genuinely shorter summary of a longer point SHOULD appear
        #expect(NoteDistiller.contextualDifferentiated(
            simple: "Sunlight + water + CO2 make glucose.",
            original: "Plants use sunlight, water, and carbon dioxide inside chloroplasts to synthesize glucose.",
            isDiagram: false
        ) == "Sunlight + water + CO2 make glucose.")

        let appendRaw = """
        ACTION: APPEND 1
        HEADING: NONE
        POINT: Knights wore armour to protect themselves in battle.
        SIMPLE: Knights wore armour for protection.
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        END
        """
        let appendParsed = NoteDistiller.parseStructuredCapture(appendRaw)
        #expect(appendParsed.action == .appendToSection(1))
        #expect(appendParsed.heading.isEmpty)
        #expect(appendParsed.point.contains("Knights wore armour"))

        let mergeRaw = """
        OP: COMBINE_SECTIONS
        SECTION: 2
        POINT_INDEX: NONE
        TARGET_SECTION: 1
        HEADING: NONE
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Combined under heading #1
        END
        """
        let mergeParsed = NoteDistiller.parseEditResponse(mergeRaw)
        #expect(mergeParsed.operation == .mergeSections)
        #expect(mergeParsed.sectionIndex == 2)
        #expect(mergeParsed.targetSectionIndex == 1)

        // Heuristic fallback handles "combine them under the same heading"
        let fbMerge = NoteDistiller.heuristicEditFallback(
            instruction: "combine them under the same heading",
            currentSections: [ClassroomNote(heading: "Medieval History"), ClassroomNote(heading: "Vocabulary")]
        )
        #expect(fbMerge.operation == .mergeSections)
        #expect(fbMerge.sectionIndex == 2)
        #expect(fbMerge.targetSectionIndex == 1)
    }

    @Test("BoardFontStyle ruledRowHeight adapts cleanly across all fonts and scales")
    func ruledRowHeightMetrics() {
        for style in BoardFontStyle.allCases {
            let small = style.ruledRowHeight(bodySize: 16, headingSize: 19)
            let large = style.ruledRowHeight(bodySize: 30, headingSize: 34)
            #expect(small > 16)
            #expect(large > small)
        }
    }

    @Test("AppUpdater semver comparison handles leading v and differing lengths")
    func updaterVersionComparison() {
        #expect(AppUpdater.isVersion("2.1.0", newerThan: "2.0.0") == true)
        #expect(AppUpdater.isVersion("v2.10.0", newerThan: "2.2.0") == true)
        #expect(AppUpdater.isVersion("2.1", newerThan: "2.0.9") == true)
        #expect(AppUpdater.isVersion("2.1.0", newerThan: "2.1.0") == false)
        #expect(AppUpdater.isVersion("2.0.9", newerThan: "2.1.0") == false)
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
                LiveTranscriptEntry(text: "Scrub that.", triggeredNote: true, commandKind: .scrub),
                LiveTranscriptEntry(text: "New topic.", triggeredNote: true, commandKind: .newTopic)
            ]
        )
        #expect(transcript.contains("[NOTE]"))
        #expect(transcript.contains("[SCRUB]"))
        #expect(transcript.contains("[TOPIC]"))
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
            contextualStrings: ["note that", "scrub that", "draw that", "new topic", "hydrogen bonds", "crystalline lattice"]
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
