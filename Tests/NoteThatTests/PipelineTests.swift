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
        let v2 = detector.scanLatest(in: "So note that a conqueror means to take")
        let v3 = detector.scanLatest(in: "So note that a conqueror means to take control of a land by force.")
        #expect(v1?.command == .note)
        #expect(v1?.occurrenceIndex == 1)
        #expect(v2?.occurrenceIndex == 1)
        #expect(v3?.occurrenceIndex == 1)
        #expect(v3?.textAfterPhrase == "a conqueror means to take control of a land by force")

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

    @Test("VoiceCommandDetector handles vocab cues, ignores bare vocabulary, and merges trailing note that")
    func vocabVoiceCommandDetection() {
        let detector = VoiceCommandDetector()
        #expect(detector.scanLatest(in: "We should build our vocabulary this week.") == nil)

        let v1 = detector.scanLatest(in: "Vocab word, conqueror means a person who takes control of land by force.")
        #expect(v1?.command == .vocab)
        #expect(v1?.textAfterPhrase.contains("conqueror means") == true)

        let v2 = detector.scanLatest(in: "Vocabulary word: bauble is a round Christmas tree ornament.")
        #expect(v2?.command == .vocab)
        #expect(v2?.textAfterPhrase.contains("bauble is a round") == true)

        // Smart non-doubling merge: trailing "Note that." keeps occurrenceIndex == 1 and emits .vocab
        let merged = detector.scanLatest(in: "Vocab: bauble means an ornament. Note that.")
        #expect(merged?.command == .vocab)
        #expect(merged?.occurrenceIndex == 1)
        #expect(merged?.textAfterPhrase == "bauble means an ornament")
    }

    @Test("NoteDistiller parses multi-action edits, ADD_VOCAB, vocab entries, and protects vocab sections")
    func multiActionEditsAndVocabDistillation() {
        let twoActionRaw = """
        OP: MOVE_POINT
        SECTION: 1
        POINT_INDEX: 2
        TARGET_SECTION: 2
        HEADING: NONE
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        ---
        OP: DELETE_POINT
        SECTION: 2
        POINT_INDEX: 1
        TARGET_SECTION: NONE
        HEADING: NONE
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Moved point and removed note
        END
        """
        let twoParsed = NoteDistiller.parseEditResponse(twoActionRaw)
        #expect(twoParsed.actions.count == 2)
        #expect(twoParsed.actions[0].operation == .movePoint)
        #expect(twoParsed.actions[0].sectionIndex == 1)
        #expect(twoParsed.actions[0].pointIndex == 2)
        #expect(twoParsed.actions[0].targetSectionIndex == 2)
        #expect(twoParsed.actions[1].operation == .deletePoint)
        #expect(twoParsed.actions[1].sectionIndex == 2)
        #expect(twoParsed.actions[1].pointIndex == 1)
        #expect(twoParsed.summaryMessage == "Moved point and removed note")

        let threeActionRaw = """
        OP: DELETE_POINT
        SECTION: 1
        POINT_INDEX: 2
        ---
        OP: MOVE_POINT
        SECTION: 2
        POINT_INDEX: 1
        TARGET_SECTION: 1
        ---
        OP: UPDATE_HEADING
        SECTION: 1
        HEADING: Medieval Society
        ---
        OP: ADD_VOCAB
        HEADING: Vassal
        POINT: A person granted land in exchange for loyalty.
        END
        """
        let multiParsed = NoteDistiller.parseEditResponse(threeActionRaw)
        #expect(multiParsed.actions.count == 4)
        #expect(multiParsed.actions[2].operation == .updateHeading)
        #expect(multiParsed.actions[2].heading == "Medieval Society")
        #expect(multiParsed.actions[3].operation == .addVocab)
        #expect(multiParsed.actions[3].isVocabulary == true)
        #expect(multiParsed.summaryMessage == "Applied 4 changes")

        // Compound heuristic fallback handles "move ... and remove ..."
        let sections = [
            ClassroomNote(heading: "Pagan Tree Origins", points: [NotePoint(text: "Boniface cut down Thor's tree.")]),
            ClassroomNote(heading: "Replacement Tree", points: [NotePoint(text: "Wrong stub.")])
        ]
        let fbCompound = NoteDistiller.heuristicEditFallback(
            instruction: "move the Boniface point to the replacement tree heading and remove the note under replacement tree",
            currentSections: sections
        )
        #expect(fbCompound.actions.count == 2)
        #expect(fbCompound.actions[0].operation == .movePoint)
        #expect(fbCompound.actions[1].operation == .deletePoint)

        // Vocab parsing & heuristic fallback
        let vocabParsed = NoteDistiller.parseVocabCapture("WORD: Bauble\nDEFINITION: A glossy round ornament hung on a Christmas tree.\nSIMPLE: Glossy tree ornament.\nEND")
        #expect(vocabParsed.word == "Bauble")
        #expect(vocabParsed.definition.contains("ornament"))

        let vocabFB = NoteDistiller.heuristicVocabFallback(source: "Vocab word: conqueror means a person who takes control of land by force")
        #expect(vocabFB.isVocabulary == true)
        #expect(vocabFB.heading == "Conqueror")
        #expect(vocabFB.takeaway == "A person who takes control of land by force.")

        // Guard against appending regular notes into [VOCAB] sections
        let mixed = [
            ClassroomNote(heading: "Pagan Tree Origins", points: [NotePoint(text: "Thor's oak.")]),
            ClassroomNote(heading: "Conqueror", points: [NotePoint(text: "Takes land by force.")], isVocabulary: true)
        ]
        #expect(NoteDistiller.applyActionConstraints(.appendToSection(2), existingSections: mixed, forceAppendToLastSection: false, forceNewHeading: false) == .newSection)
        #expect(NoteDistiller.applyActionConstraints(.newSection, existingSections: mixed, forceAppendToLastSection: true, forceNewHeading: false) == .appendToSection(1))

        // Revised Concise Summary prompt includes fluff-stripping guidance and examples
        let prompt = NoteDistiller.systemPrompt(for: .conciseSummary)
        #expect(prompt.contains("most notably"))
        #expect(prompt.contains("Fruit hung on early Christmas trees"))
        #expect(prompt.contains("Boniface tells the Norse people"))
    }

    @Test("ClassroomSessionController executes multi-action edits safely with snapshot UUIDs and single undo")
    @MainActor
    func controllerMultiActionBatchAndUndo() {
        let controller = ClassroomSessionController()
        let p1 = NotePoint(text: "Saint Boniface cut down Thor's oak tree.")
        let p2 = NotePoint(text: "Boniface tells the Norse people about the pine tree.")
        let pBad = NotePoint(text: "So it didn't originally take my new topic.")
        controller.notes = [
            ClassroomNote(heading: "Pagan Tree Origins", points: [p1, p2]),
            ClassroomNote(heading: "Replacement Tree", points: [pBad])
        ]

        // Exact Christmas transcript scenario: move [1.2] -> [2] AND delete original [2.1]
        let christmasBatch = VoiceEditResult(
            actions: [
                VoiceEditAction(operation: .movePoint, sectionIndex: 1, pointIndex: 2, targetSectionIndex: 2),
                VoiceEditAction(operation: .deletePoint, sectionIndex: 2, pointIndex: 1)
            ],
            summaryMessage: "Moved point and removed note",
            engineUsed: "Test"
        )
        controller.applyVoiceEdit(christmasBatch)
        #expect(controller.notes[0].points.count == 1)
        #expect(controller.notes[0].points[0].id == p1.id)
        #expect(controller.notes[1].points.count == 1)
        #expect(controller.notes[1].points[0].id == p2.id)

        // Single undo reverts the entire multi-action batch
        controller.undo()
        #expect(controller.notes[0].points.count == 2)
        #expect(controller.notes[1].points.count == 1)
        #expect(controller.notes[1].points[0].id == pBad.id)

        // Delete [1] + Rename [2] avoids index shift bug
        let shiftSafeBatch = VoiceEditResult(
            actions: [
                VoiceEditAction(operation: .deleteHeading, sectionIndex: 1),
                VoiceEditAction(operation: .updateHeading, sectionIndex: 2, heading: "Pine Tree Tradition")
            ],
            summaryMessage: "Applied 2 changes",
            engineUsed: "Test"
        )
        controller.applyVoiceEdit(shiftSafeBatch)
        #expect(controller.notes.count == 1)
        #expect(controller.notes[0].heading == "Pine Tree Tradition")

        // ADD_HEADING (synthetic #3) + MOVE_POINT into newly created heading
        controller.undo()
        let createAndMoveBatch = VoiceEditResult(
            actions: [
                VoiceEditAction(operation: .addHeading, heading: "Christmas Ornaments"),
                VoiceEditAction(operation: .movePoint, sectionIndex: 1, pointIndex: 2, targetSectionIndex: 3)
            ],
            summaryMessage: "Created heading and moved point",
            engineUsed: "Test"
        )
        controller.applyVoiceEdit(createAndMoveBatch)
        #expect(controller.notes.count == 3)
        #expect(controller.notes[2].heading == "Christmas Ornaments")
        #expect(controller.notes[2].points.first?.id == p2.id)
    }

    @Test("AppUpdater semver comparison handles leading v and differing lengths")
    func updaterVersionComparison() {
        #expect(AppUpdater.isVersion("2.3.0", newerThan: "2.2.2") == true)
        #expect(AppUpdater.isVersion("2.2.2", newerThan: "2.2.1") == true)
        #expect(AppUpdater.isVersion("2.2.0", newerThan: "2.1.0") == true)
        #expect(AppUpdater.isVersion("2.1.0", newerThan: "2.0.0") == true)
        #expect(AppUpdater.isVersion("v2.10.0", newerThan: "2.2.0") == true)
        #expect(AppUpdater.isVersion("2.1", newerThan: "2.0.9") == true)
        #expect(AppUpdater.isVersion("2.1.0", newerThan: "2.1.0") == false)
        #expect(AppUpdater.isVersion("2.0.9", newerThan: "2.1.0") == false)
    }

    @Test("LLMQualityTier orders smallest to largest with RAM estimates, migrates legacy names, and validates GGUF header")
    func modelTiersAndGGUFHeader() throws {
        #expect(LLMQualityTier.allCases == [.light, .standard, .highQuality])
        for tier in LLMQualityTier.allCases {
            #expect(tier.rawValue.contains("RAM"))
            #expect(LLMQualityTier.fromStoredValue(tier.rawValue) == tier)
        }
        #expect(LLMQualityTier.fromStoredValue("Light (Apple On-Device)") == .light)
        #expect(LLMQualityTier.fromStoredValue("Standard (Qwen 3 4B)") == .standard)
        #expect(LLMQualityTier.fromStoredValue("High Quality (16 GB+)") == .highQuality)
        #expect(LLMQualityTier.recommendedForCurrentMac(hasLocalModel: false) == .light)

        let tmpDir = FileManager.default.temporaryDirectory
        let validURL = tmpDir.appendingPathComponent("notethat_valid_\(UUID().uuidString).gguf")
        let invalidURL = tmpDir.appendingPathComponent("notethat_invalid_\(UUID().uuidString).gguf")
        defer {
            try? FileManager.default.removeItem(at: validURL)
            try? FileManager.default.removeItem(at: invalidURL)
        }
        try Data("GGUF\u{03}\u{00}\u{00}\u{00}".utf8).write(to: validURL)
        try Data("<!DOCTYPE html>".utf8).write(to: invalidURL)
        #expect(LocalModelManager.hasGGUFMagicHeader(at: validURL) == true)
        #expect(LocalModelManager.hasGGUFMagicHeader(at: invalidURL) == false)
    }

    @Test("VoiceCommandDetector supports natural variations, leading edit ownership, and false-positive guards")
    func naturalCommandVariationsAndOwnership() {
        let detector = VoiceCommandDetector()

        // Note variations
        #expect(detector.scanLatest(in: "Let's note that gravity pulls objects down")?.command == .note)
        #expect(detector.scanLatest(in: "Write that down please")?.command == .note)
        #expect(detector.scanLatest(in: "Let's pop that on the board")?.command == .note)
        #expect(detector.scanLatest(in: "Put that on the board")?.command == .note)
        #expect(detector.scanLatest(in: "Make a note of that")?.command == .note)
        #expect(detector.scanLatest(in: "Capture that")?.command == .note)

        // New topic variations + guard on bare "moved on"
        #expect(detector.scanLatest(in: "Let's move on")?.command == .newTopic)
        #expect(detector.scanLatest(in: "Time to move on to the next section")?.command == .newTopic)
        #expect(detector.scanLatest(in: "Switch topics")?.command == .newTopic)
        #expect(detector.scanLatest(in: "The knights moved on the castle at dawn.") == nil)

        // Scrub variations
        #expect(detector.scanLatest(in: "Scratch that")?.command == .scrub)
        #expect(detector.scanLatest(in: "Erase that")?.command == .scrub)
        #expect(detector.scanLatest(in: "Take that off the board")?.command == .scrub)
        #expect(detector.scanLatest(in: "Remove the last heading")?.command == .scrub)

        // Edit variations + preserveMatchedPhrase + negation guards
        #expect(detector.scanLatest(in: "Let's fix that")?.command == .edit)
        #expect(detector.scanLatest(in: "Update the board")?.command == .edit)
        #expect(detector.scanLatest(in: "Make a change to the board")?.command == .edit)
        let ch2 = detector.scanLatest(in: "Change heading 2 to Feudal Society")
        #expect(ch2?.command == .edit)
        #expect(ch2?.preserveMatchedPhrase == true)
        #expect(ch2?.textAfterPhrase == "Change heading 2 to Feudal Society")
        #expect(detector.scanLatest(in: "They couldn't change that law easily.") == nil)
        #expect(detector.scanLatest(in: "Climate change affects sea levels.") == nil)

        // Draw variations + preserveMatchedPhrase + trailing note merge
        #expect(detector.scanLatest(in: "Sketch that")?.command == .draw)
        #expect(detector.scanLatest(in: "Leave a blank space for the timeline")?.command == .draw)
        let rectDraw = detector.scanLatest(in: "Draw a rectangle of a castle. Write that down.")
        #expect(rectDraw?.command == .draw)
        #expect(rectDraw?.occurrenceIndex == 1)
        #expect(rectDraw?.textAfterPhrase == "Draw a rectangle of a castle")

        // Vocab variations + bare "vocabulary" guard
        #expect(detector.scanLatest(in: "Key term: vassal means a lord holding land")?.command == .vocab)
        #expect(detector.scanLatest(in: "Define the word feudalism")?.command == .vocab)
        #expect(detector.scanLatest(in: "Glossary word: moat")?.command == .vocab)
        #expect(detector.scanLatest(in: "We should build our vocabulary this week.") == nil)

        // Leading edit owns nested command words in the same utterance
        let nestedEdit = detector.scanLatest(in: "Let's change that: add a new heading called Homework")
        #expect(nestedEdit?.command == .edit)
        #expect(nestedEdit?.textAfterPhrase == "add a new heading called Homework")
    }

    @Test("Explicit numbered headings, strict heading scoping, and fuller 1-line differentiated notes")
    func explicitHeadingsStrictScopingAndDifferentiated() {
        // Digits, spoken cardinals, ordinals, and false-positive guard
        #expect(NoteDistiller.extractExplicitHeadingNumber(in: "Add under heading 2 that knights wore armour", maxSection: 4) == 2)
        #expect(NoteDistiller.extractExplicitHeadingNumber(in: "Put that back to number two", maxSection: 4) == 2)
        #expect(NoteDistiller.extractExplicitHeadingNumber(in: "In the third section please", maxSection: 4) == 3)
        #expect(NoteDistiller.extractExplicitHeadingNumber(in: "second heading", maxSection: 4) == 2)
        #expect(NoteDistiller.extractExplicitHeadingNumber(in: "The number one reason Rome fell was inflation.", maxSection: 4) == nil)
        #expect(NoteDistiller.extractExplicitHeadingNumber(in: "under heading 9", maxSection: 3) == nil)

        let sections = [
            ClassroomNote(heading: "Medieval Kings", points: [NotePoint(text: "Kings ruled the land.")]),
            ClassroomNote(heading: "Castles", points: [NotePoint(text: "Stone walls protected towns.")]),
            ClassroomNote(heading: "Conqueror", points: [NotePoint(text: "Takes land by force.")], isVocabulary: true)
        ]

        // Immediately prior topical heading (#2 Castles) is allowed by default
        #expect(NoteDistiller.applyActionConstraints(.appendToSection(2), existingSections: sections, forceAppendToLastSection: false, forceNewHeading: false) == .appendToSection(2))
        // Jumping backward to older heading #1 without naming or numbering it clamps to .newSection
        #expect(NoteDistiller.applyActionConstraints(.appendToSection(1), existingSections: sections, forceAppendToLastSection: false, forceNewHeading: false) == .newSection)
        // Explicit heading number overrides backward guard (even for #1 or #3)
        #expect(NoteDistiller.applyActionConstraints(.newSection, existingSections: sections, forceAppendToLastSection: false, forceNewHeading: false, explicitTargetSection: 1) == .appendToSection(1))
        #expect(NoteDistiller.applyActionConstraints(.newSection, existingSections: sections, forceAppendToLastSection: false, forceNewHeading: false, explicitTargetSection: 3) == .appendToSection(3))
        // Mentioning older heading title explicitly also permits appending back
        #expect(NoteDistiller.applyActionConstraints(.appendToSection(1), existingSections: sections, forceAppendToLastSection: false, forceNewHeading: false, sourceText: "add to Medieval Kings") == .appendToSection(1))

        // Fuller 1-line plain-language differentiated note passes cleanly
        let fullerSimple = NoteDistiller.contextualDifferentiated(
            simple: "The tall pine tree points toward heaven, inspiring the star or angel.",
            original: "Boniface tells the Norse people about how the pine tree standing tall points to heaven, inspiring the star or angel on top.",
            isDiagram: false
        )
        #expect(fullerSimple == "The tall pine tree points toward heaven, inspiring the star or angel.")

        // Longer-than-original or exact duplicates stay suppressed
        #expect(NoteDistiller.contextualDifferentiated(
            simple: "Kings were the main rulers who ruled over all the land.",
            original: "Kings ruled the land.",
            isDiagram: false
        ) == "")

        // Heuristic edit handles "add under heading 1 that ..."
        let addEdit = NoteDistiller.heuristicEditFallback(
            instruction: "add under heading 1 that knights trained from age seven",
            currentSections: sections
        )
        #expect(addEdit.actions.first?.operation == .addPoint)
        #expect(addEdit.actions.first?.sectionIndex == 1)

        // Heuristic edit handles numbered heading renames
        let renameEdit = NoteDistiller.heuristicEditFallback(
            instruction: "Change heading 2 to Feudal Society",
            currentSections: sections
        )
        #expect(renameEdit.actions.first?.operation == .updateHeading)
        #expect(renameEdit.actions.first?.sectionIndex == 2)
        #expect(renameEdit.actions.first?.heading == "Feudal Society")
    }

    @Test("NoteExporter produces multi-point Markdown, vocab highlights, Cornell/Standard PDFs across all fonts and Ruled Paper theme")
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
                heading: "Chloroplast",
                points: [
                    NotePoint(text: "The organelle inside plant cells where photosynthesis occurs.")
                ],
                isVocabulary: true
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
        #expect(md.contains("## 2. **Chloroplast** _(Vocab)_"))
        #expect(md.contains("The organelle inside plant cells where photosynthesis occurs."))
        #expect(!md.contains("- The organelle inside plant cells"))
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
                LiveTranscriptEntry(text: "Vocab word chloroplast.", triggeredNote: true, commandKind: .vocab),
                LiveTranscriptEntry(text: "Scrub that.", triggeredNote: true, commandKind: .scrub),
                LiveTranscriptEntry(text: "New topic.", triggeredNote: true, commandKind: .newTopic)
            ]
        )
        #expect(transcript.contains("[NOTE]"))
        #expect(transcript.contains("[VOCAB]"))
        #expect(transcript.contains("[SCRUB]"))
        #expect(transcript.contains("[TOPIC]"))
    }

    @Test("NoteDistiller runs Qwen 3 4B Metal worker when installed, or falls back cleanly when model-free")
    func qwen3MetalWorkerDistillation() async {
        let distiller = NoteDistiller()
        let hasLocalGGUF = LocalLLMWorker.locateInstalledModelURL() != nil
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
        print("Distillation Economics (\(elapsed)) -> Action:", result.action, "| Heading:", result.heading, "| Point:", result.takeaway, "| Simple:", result.differentiatedText, "| Engine:", result.engineUsed)

        #expect(!result.heading.isEmpty || !result.takeaway.isEmpty)
        if hasLocalGGUF {
            #expect(result.engineUsed.contains("Qwen"))
        } else {
            #expect(result.engineUsed == "Apple Foundation Models" || result.engineUsed == "Fallback")
        }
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
