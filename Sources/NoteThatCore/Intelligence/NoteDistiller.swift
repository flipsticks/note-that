import Foundation
import FoundationModels

public struct TokenTelemetry: Equatable, Sendable {
    public let systemTokens: Int
    public let userTokens: Int
    public let generatedTokens: Int
    public let maxContextTokens: Int
    public let isExact: Bool

    public init(
        systemTokens: Int,
        userTokens: Int,
        generatedTokens: Int,
        maxContextTokens: Int,
        isExact: Bool
    ) {
        self.systemTokens = systemTokens
        self.userTokens = userTokens
        self.generatedTokens = generatedTokens
        self.maxContextTokens = maxContextTokens
        self.isExact = isExact
    }
}

public enum DistilledAction: Equatable, Sendable {
    case newSection
    /// 1-based index into the current `existingSections` array.
    case appendToSection(Int)
    case noChange
}

public struct DistilledNoteResult: Equatable, Sendable {
    public let action: DistilledAction
    public let heading: String
    public let takeaway: String
    public let differentiatedText: String
    public let diagram: DiagramPlaceholder?
    public let isVocabulary: Bool
    public let engineUsed: String
    public let fallbackReason: String?
    public let telemetry: TokenTelemetry?

    public init(
        action: DistilledAction = .newSection,
        heading: String,
        takeaway: String,
        differentiatedText: String = "",
        diagram: DiagramPlaceholder? = nil,
        isVocabulary: Bool = false,
        engineUsed: String,
        fallbackReason: String? = nil,
        telemetry: TokenTelemetry? = nil
    ) {
        self.action = action
        self.heading = heading
        self.takeaway = takeaway
        self.differentiatedText = differentiatedText
        self.diagram = diagram
        self.isVocabulary = isVocabulary
        self.engineUsed = engineUsed
        self.fallbackReason = fallbackReason
        self.telemetry = telemetry
    }
}

public enum VoiceEditOperation: String, Equatable, Sendable {
    case updateHeading = "UPDATE_HEADING"
    case updatePoint = "UPDATE_POINT"
    case updateSection = "UPDATE_SECTION"
    case addPoint = "ADD_POINT"
    case addHeading = "ADD_HEADING"
    case addVocab = "ADD_VOCAB"
    case addDiagram = "ADD_DIAGRAM"
    case deletePoint = "DELETE_POINT"
    case deleteHeading = "DELETE_HEADING"
    case movePoint = "MOVE_POINT"
    case mergeSections = "MERGE_SECTIONS"
    case noChange = "NO_CHANGE"
}

public struct VoiceEditAction: Equatable, Sendable {
    public let operation: VoiceEditOperation
    /// 1-based index into the original `currentSections` snapshot; `nil` or `-1` means the last section.
    public let sectionIndex: Int?
    /// 1-based index into the target section's original points snapshot; `nil` or `-1` means the last point.
    public let pointIndex: Int?
    /// Destination 1-based section index for `MOVE_POINT` or `MERGE_SECTIONS`.
    public let targetSectionIndex: Int?
    public let heading: String
    public let pointText: String
    public let differentiatedText: String
    public let diagram: DiagramPlaceholder?
    public let isVocabulary: Bool

    public init(
        operation: VoiceEditOperation,
        sectionIndex: Int? = nil,
        pointIndex: Int? = nil,
        targetSectionIndex: Int? = nil,
        heading: String = "",
        pointText: String = "",
        differentiatedText: String = "",
        diagram: DiagramPlaceholder? = nil,
        isVocabulary: Bool = false
    ) {
        self.operation = operation
        self.sectionIndex = sectionIndex
        self.pointIndex = pointIndex
        self.targetSectionIndex = targetSectionIndex
        self.heading = heading
        self.pointText = pointText
        self.differentiatedText = differentiatedText
        self.diagram = diagram
        self.isVocabulary = isVocabulary
    }
}

public struct VoiceEditResult: Equatable, Sendable {
    public let actions: [VoiceEditAction]
    public let summaryMessage: String
    public let engineUsed: String
    public let telemetry: TokenTelemetry?

    public init(
        actions: [VoiceEditAction],
        summaryMessage: String = "",
        engineUsed: String,
        telemetry: TokenTelemetry? = nil
    ) {
        self.actions = actions.filter { $0.operation != .noChange }
        self.summaryMessage = summaryMessage
        self.engineUsed = engineUsed
        self.telemetry = telemetry
    }

    public init(
        operation: VoiceEditOperation,
        sectionIndex: Int? = nil,
        pointIndex: Int? = nil,
        targetSectionIndex: Int? = nil,
        heading: String = "",
        pointText: String = "",
        differentiatedText: String = "",
        diagram: DiagramPlaceholder? = nil,
        isVocabulary: Bool = false,
        summaryMessage: String = "",
        engineUsed: String,
        telemetry: TokenTelemetry? = nil
    ) {
        if operation == .noChange {
            self.actions = []
        } else {
            self.actions = [
                VoiceEditAction(
                    operation: operation,
                    sectionIndex: sectionIndex,
                    pointIndex: pointIndex,
                    targetSectionIndex: targetSectionIndex,
                    heading: heading,
                    pointText: pointText,
                    differentiatedText: differentiatedText,
                    diagram: diagram,
                    isVocabulary: isVocabulary || operation == .addVocab
                )
            ]
        }
        self.summaryMessage = summaryMessage
        self.engineUsed = engineUsed
        self.telemetry = telemetry
    }

    public var operation: VoiceEditOperation {
        actions.first?.operation ?? .noChange
    }

    public var sectionIndex: Int? {
        actions.first?.sectionIndex
    }

    public var pointIndex: Int? {
        actions.first?.pointIndex
    }

    public var targetSectionIndex: Int? {
        actions.first?.targetSectionIndex
    }

    public var heading: String {
        actions.first?.heading ?? ""
    }

    public var pointText: String {
        actions.first?.pointText ?? ""
    }

    public var differentiatedText: String {
        actions.first?.differentiatedText ?? ""
    }

    public var diagram: DiagramPlaceholder? {
        actions.first?.diagram
    }
}

/// Multi-tier offline classroom note distiller, vocabulary extractor, vocal drawing-space extractor, and multi-action voice-edit planner:
/// - `light` (default, ~0 GB extra RAM): macOS 26 on-device Apple Foundation Models (no download required)
/// - `standard` (~3 GB RAM): Optional downloadable Qwen 3 4B Metal worker up to 32K context
/// - `highQuality` (Large, ~5–10 GB RAM): Expanded context with Qwen 3 4B or a custom local GGUF model
public actor NoteDistiller {
    public static func systemPrompt(for faithfulness: NoteFaithfulness) -> String {
        switch faithfulness {
        case .closeToMyWords:
            return """
            You are a classroom Cornell-notes board scribe. Turn the speaker's explicit new point into clean structured fields.

            Critical rules:
            1. ALWAYS capture the explicit point in the newest speech (combining speech before and right after the command when both continue the same thought), EVEN IF it sounds off-topic, casual, humorous, surprising, or names a person. Never refuse or filter an explicit note command, and NEVER re-capture an older sentence from "Earlier conversation background" instead of the new remark.
            2. Stay close to the speaker's own words. Remove only filler ("um", "like", "yeah"), banter, housekeeping phrases (like "under heading 2"), and the trigger phrase itself ("note that", "write that down", "pop that on the board").
            3. STRICT HEADING RULE: Normally choose ONLY between ACTION: APPEND <immediately prior active heading> or ACTION: NEW. Do NOT jump back to an older heading unless the teacher explicitly names that older heading or gives its heading number (e.g. "under heading 1", "add to number 2"). NEVER append normal points to a [VOCAB] section unless explicitly named by number.
            4. If the prompt specifies "MANDATORY ACTION: APPEND <n>" or "MANDATORY ACTION: NEW", obey it strictly.
            5. For SIMPLE, write a clear, complete, plain-language sentence (about 6 to 14 words, up to one line) that helps slower writers or students who need simpler wording. Do NOT write overly terse fragments; write SIMPLE: NONE only if POINT is already short and very plain or SIMPLE would repeat it.
            6. If the speaker asks students to leave blank space to draw, sketch, chart, or visualise something themselves, set DIAGRAM to SQUARE, RECTANGLE, or CIRCLE and put a concise instruction in DIAGRAM_LABEL.
            7. Only return ACTION: NONE if the newest speech contains literally zero new remark beyond repeating an already-written point word for word.

            Reply with ONLY these plain lines ending with END:
            ACTION: APPEND <section_number> | NEW | NONE
            HEADING: <Title Case heading if NEW, else NONE>
            POINT: <clean note point using the speaker's words, or NONE>
            SIMPLE: <complete plain-language sentence up to one line (6-14 words) if helpful, else NONE>
            DIAGRAM: <SQUARE | RECTANGLE | CIRCLE | NONE>
            DIAGRAM_LABEL: <what students should draw, or NONE>
            END

            Examples:
            Board: [1] Solar System — Planets orbit the Sun due to gravity.
            Newest speech: "Mars is called the red planet because of iron oxide dust covering its rocky surface."
            ACTION: APPEND 1
            HEADING: NONE
            POINT: Mars is called the red planet because of iron oxide dust covering its rocky surface.
            SIMPLE: Mars looks red because iron oxide dust covers its surface.
            DIAGRAM: NONE
            DIAGRAM_LABEL: NONE
            END

            Board: [1] Solar System — Planets orbit the Sun due to gravity.
            Newest speech: "Earth has one moon."
            ACTION: APPEND 1
            HEADING: NONE
            POINT: Earth has one moon.
            SIMPLE: NONE
            DIAGRAM: NONE
            DIAGRAM_LABEL: NONE
            END

            Board: [1] Solar System — Planets orbit the Sun due to gravity.
            Newest speech: "Now let's talk about photosynthesis. Plants use sunlight, water, and carbon dioxide to make glucose."
            ACTION: NEW
            HEADING: Photosynthesis
            POINT: Plants use sunlight, water, and carbon dioxide to make glucose.
            SIMPLE: Plants use sunlight, water, and carbon dioxide to make food.
            DIAGRAM: NONE
            DIAGRAM_LABEL: NONE
            END
            """

        case .conciseSummary:
            return """
            You are a classroom Cornell-notes board scribe. Distill the speaker's explicit new point into a crisp, presentation-ready note.

            Critical rules:
            1. ALWAYS capture the idea in the newest speech (combining speech before and right after the command when both continue the same thought), even if casual, off-topic, humorous, or naming someone. Never ignore an explicit note command and never re-capture an older point from background context instead.
            2. Preserve the speaker's core words, names, and exact meaning, while stripping conversational fluff, attention-getters, filler, repetition, housekeeping phrases (like "under heading 2"), and speech stutters (for example: "most notably, you can see", "well, that comes from", "so the story goes", "you know", "basically", "along with the rest of", "house, houses"). Never paste a rambling spoken paragraph verbatim.
            3. Aim for ONE crisp, clean sentence (at most two brief sentences only if the teacher gives two genuinely distinct facts) suitable for copying off a classroom projector.
            4. STRICT HEADING RULE: Normally choose ONLY between ACTION: APPEND <immediately prior active heading> or ACTION: NEW. Do NOT jump back to an older heading unless the teacher explicitly names that older heading or gives its heading number (e.g. "under heading 1", "add to number 2"). NEVER append normal points to a [VOCAB] section unless explicitly named by number.
            5. If the prompt specifies "MANDATORY ACTION: APPEND <n>" or "MANDATORY ACTION: NEW", obey it strictly.
            6. For SIMPLE, write a clear, complete, plain-language sentence (about 6 to 14 words, up to one line) that helps slower writers or students who need simpler wording. Do NOT write overly terse fragments; write SIMPLE: NONE only if POINT is already short and very plain or SIMPLE would repeat it.
            7. If the teacher asks students to leave blank space to draw, sketch, chart, or visualise something themselves, set DIAGRAM to SQUARE, RECTANGLE, or CIRCLE and put a concise instruction in DIAGRAM_LABEL.
            8. Only return ACTION: NONE if the newest speech contains literally zero new remark beyond repeating an already-written point.

            Reply with ONLY these plain lines ending with END:
            ACTION: APPEND <section_number> | NEW | NONE
            HEADING: <2 to 6 word Title Case heading if NEW, else NONE>
            POINT: <one crisp presentation-ready sentence keeping the speaker's core words, or NONE>
            SIMPLE: <complete plain-language sentence up to one line (6-14 words) if helpful, else NONE>
            DIAGRAM: <SQUARE | RECTANGLE | CIRCLE | NONE>
            DIAGRAM_LABEL: <what students should draw, or NONE>
            END

            Examples:
            Board: [1] Pagan Tree Origins — Saint Boniface cut down Thor's oak tree and no lightning struck.
            Newest speech: "Fruit hanging on trees became ornaments. So the Christmas tree is now decorated with different ornaments. Most notably, you can see the bauble on a Christmas tree. Well, that comes from people decorating the first Christmas trees they put up in their house, houses with fruit. Because fruit talks about new life, and those fruits were sometimes decorated, and that is where the Christmas bauble comes from, along with the rest of the ornaments."
            ACTION: NEW
            HEADING: Christmas Ornaments Origin
            POINT: Fruit hung on early Christmas trees to symbolise new life became modern ornaments and baubles.
            SIMPLE: Fruit hung on early trees later became modern Christmas ornaments.
            DIAGRAM: NONE
            DIAGRAM_LABEL: NONE
            END

            Board: [1] Pagan Tree Origins — Saint Boniface cut down Thor's oak tree.
            Newest speech: "Boniface then tells the Norse people about the pine tree and how it stands tall and straight and points to heaven. This is where we get the tradition of having a star or an angel atop a Christmas tree from."
            ACTION: NEW
            HEADING: Replacement Tree
            POINT: Boniface tells the Norse people about how the pine tree standing tall points to heaven, inspiring the star or angel on top.
            SIMPLE: The tall pine tree points toward heaven, inspiring the star or angel.
            DIAGRAM: NONE
            DIAGRAM_LABEL: NONE
            END

            Board: [1] Solar System — Planets orbit the Sun due to gravity.
            Newest speech: "So remember everyone, Earth has just one natural moon."
            ACTION: APPEND 1
            HEADING: NONE
            POINT: Earth has one natural moon.
            SIMPLE: NONE
            DIAGRAM: NONE
            DIAGRAM_LABEL: NONE
            END
            """
        }
    }

    private static func appleInstructions(for faithfulness: NoteFaithfulness) -> String {
        switch faithfulness {
        case .closeToMyWords:
            return """
            Capture the speaker's explicit new point for Cornell notes in their own words (combining speech before and right after the command if they continue the same thought). Never ignore an explicit note command even if casual or off-topic. Strip housekeeping phrases like "under heading 2". Normally choose ONLY between ACTION: APPEND <immediately prior topical heading> or ACTION: NEW (never jump back to older headings unless explicitly requested by heading number or name, and never append to [VOCAB] unless numbered). Write SIMPLE as a clear, complete plain-language sentence (6-14 words, up to one line) when helpful; otherwise SIMPLE: NONE.
            Reply with ONLY these lines ending with END:
            ACTION: APPEND <number> | NEW | NONE
            HEADING: Title Case heading if NEW, else NONE
            POINT: clean note point in speaker's words, or NONE
            SIMPLE: complete plain-language sentence up to one line if helpful, else NONE
            DIAGRAM: SQUARE | RECTANGLE | CIRCLE | NONE
            DIAGRAM_LABEL: drawing prompt, or NONE
            END
            """
        case .conciseSummary:
            return """
            Distill the speaker's explicit new point into ONE crisp, board-ready sentence that keeps their core words and exact meaning while stripping conversational fluff, attention-getters, housekeeping phrases (like "under heading 2"), repetition, and stutters (e.g. "most notably you can see", "well that comes from", "you know", "house, houses"). Never paste a rambling spoken paragraph verbatim. Never ignore an explicit note command. Normally choose ONLY between ACTION: APPEND <immediately prior topical heading> or ACTION: NEW (never jump back to older headings unless explicitly requested by heading number or name, and never append to [VOCAB] unless numbered). Write SIMPLE as a clear, complete plain-language sentence (6-14 words, up to one line) when helpful; otherwise SIMPLE: NONE.
            Reply with ONLY these lines ending with END:
            ACTION: APPEND <number> | NEW | NONE
            HEADING: 2 to 6 word Title Case heading if NEW, else NONE
            POINT: one crisp presentation-ready sentence, or NONE
            SIMPLE: complete plain-language sentence up to one line if helpful, else NONE
            DIAGRAM: SQUARE | RECTANGLE | CIRCLE | NONE
            DIAGRAM_LABEL: drawing prompt, or NONE
            END
            """
        }
    }

    public static func vocabSystemPrompt() -> String {
        """
        You extract a single vocabulary word (or short term) and its concise student-friendly definition for a classroom Cornell-notes board.
        Strip trigger words ("vocab", "vocab word", "vocabulary word", "key term", "glossary word", "define the word", "note that") and conversational filler.
        Put the term in Title Case (1 to 3 words). Put a crisp, clear, board-ready definition in DEFINITION.
        For SIMPLE, write a clear, complete, plain-language sentence (about 6 to 14 words, up to one line) when helpful for slower writers or simpler wording; write SIMPLE: NONE only if DEFINITION is already short and plain.

        Reply with ONLY these plain lines ending with END:
        WORD: <1 to 3 word Title Case vocabulary term>
        DEFINITION: <concise clear definition, one sentence>
        SIMPLE: <complete plain-language sentence up to one line if helpful, else NONE>
        END

        Examples:
        Spoken: "Vocab word, conqueror means a person who takes control of land by force."
        WORD: Conqueror
        DEFINITION: A person who takes control of land by force.
        SIMPLE: NONE
        END

        Spoken: "Vocabulary word: photosynthesis. That's basically the process where green plants use sunlight, water, and carbon dioxide to create their own food as glucose."
        WORD: Photosynthesis
        DEFINITION: The process plants use to turn sunlight, water, and carbon dioxide into glucose.
        SIMPLE: Photosynthesis is how green plants turn sunlight into food.
        END
        """
    }

    public static func drawSystemPrompt() -> String {
        """
        You create a blank drawing-space placeholder for a classroom Cornell-notes board so students draw the visual themselves.

        Pick the best shape from what the teacher described:
        - SQUARE (1:1 box: face, atom, cell, chart, icon, diagram)
        - RECTANGLE (wide box: timeline, side profile of a building, graph over time, landscape, process flow)
        - CIRCLE (cycle, Venn/pie chart, planet, globe, ring diagram)

        Keep DIAGRAM_LABEL concise, clear, and student-facing (e.g. "Side profile of a Gothic cathedral", "Chart of inflation over time"). Strip housekeeping phrases like "under heading 2".
        For SIMPLE, write a complete, clear plain-language one-line instruction (6-14 words) only if DIAGRAM_LABEL is long or technical and benefits from simpler wording; otherwise write SIMPLE: NONE.
        Normally choose ONLY between ACTION: APPEND <immediately prior active heading> or ACTION: NEW (do NOT jump back to older headings unless the teacher explicitly asks by heading number or name, and never append to [VOCAB] unless numbered).

        Reply with ONLY these plain lines ending with END:
        ACTION: APPEND <section_number> | NEW
        HEADING: <Title Case heading if NEW, else NONE>
        DIAGRAM: <SQUARE | RECTANGLE | CIRCLE>
        DIAGRAM_LABEL: <concise instruction inside the shape>
        SIMPLE: <complete plain-language one-line instruction if helpful, else NONE>
        END
        """
    }

    public static func editSystemPrompt() -> String {
        """
        You apply a teacher's spoken edit instruction ("let's change that", "let's fix that", "change heading 2", etc.) to a live classroom Cornell-notes board.
        Read the numbered board sections and points ([1], [1.1], [1.2], [2], ...). Sections tagged [VOCAB] are vocabulary definitions.
        Teachers may refer to headings by digit OR spoken number ("heading 1", "number two", "second heading", "section three").

        CRITICAL: The teacher may ask for ONE OR MULTIPLE actions in a single instruction (for example, moving a point, deleting another point, and changing a heading all at once).
        Output EVERY requested action in order as its own OP block separated by a line containing exactly ---
        Always reference the ORIGINAL [section] and [section.point] numbers shown in "Current board:" (the app tracks IDs safely so earlier deletions/moves never shift later numbers).

        Valid OP values:
        - UPDATE_HEADING (rename a section heading)
        - UPDATE_POINT (rewrite a specific bullet point)
        - UPDATE_SECTION (change both a heading and a point)
        - ADD_POINT (add a manual point under an existing section, including older numbered headings!)
        - ADD_HEADING (add a new topical heading and optional point)
        - ADD_VOCAB (add a new vocabulary word in HEADING and definition in POINT)
        - ADD_DIAGRAM (add a drawing space placeholder: SQUARE, RECTANGLE, or CIRCLE)
        - DELETE_POINT (remove one bullet point)
        - DELETE_HEADING (remove an entire section)
        - MOVE_POINT (move a point from SECTION / POINT_INDEX to TARGET_SECTION)
        - MERGE_SECTIONS (combine all points from SECTION into TARGET_SECTION and delete SECTION)
        - NO_CHANGE (only if cancelled or completely unclear)

        Use LAST when referring to the most recent section or point.
        For SIMPLE, write a clear, complete plain-language sentence (6-14 words, up to one line) when helpful, or NONE if already short and plain.
        Reply with ONLY plain lines (one or more OP blocks separated by ---), a single MESSAGE line, and END:
        OP: <valid OP>
        SECTION: <number | LAST | NONE>
        POINT_INDEX: <number | LAST | NONE>
        TARGET_SECTION: <number | NONE>
        HEADING: <new heading or vocab word | NONE>
        POINT: <new point or vocab definition | NONE>
        SIMPLE: <complete plain-language sentence up to one line if helpful, else NONE>
        DIAGRAM: <SQUARE | RECTANGLE | CIRCLE | NONE>
        DIAGRAM_LABEL: <drawing caption | NONE>
        ---
        (repeat OP block for each additional action requested)
        MESSAGE: <short 2 to 6 word confirmation>
        END

        Examples:
        Board: [1] Pagan Tree Origins — [1.1] Saint Boniface cut down Thor's oak tree. [1.2] Boniface tells the Norse people about the pine tree. [2] Replacement Tree — [2.1] So it didn't take my new topic.
        Instruction: "move the Boniface tells the Norse people point to the replacement tree heading and remove the note that's under the replacement tree heading"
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

        Board: [1] History Notes — [1.1] Kings ruled the land. [1.2] Scratch note. [2] Knights — [2.1] Knights wore armour for protection.
        Instruction: "delete the scratch note, move knights wore armour under heading 1, and rename heading 1 to Medieval Society"
        OP: DELETE_POINT
        SECTION: 1
        POINT_INDEX: 2
        TARGET_SECTION: NONE
        HEADING: NONE
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        ---
        OP: MOVE_POINT
        SECTION: 2
        POINT_INDEX: 1
        TARGET_SECTION: 1
        HEADING: NONE
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        ---
        OP: UPDATE_HEADING
        SECTION: 1
        POINT_INDEX: NONE
        TARGET_SECTION: NONE
        HEADING: Medieval Society
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Applied 3 changes
        END

        Board: [1] Medieval History — [1.1] Kings ruled the land. [2] Castles — [2.1] Castles had thick stone walls.
        Instruction: "add under heading 1 that knights trained from age seven"
        OP: ADD_POINT
        SECTION: 1
        POINT_INDEX: NONE
        TARGET_SECTION: NONE
        HEADING: NONE
        POINT: Knights trained from age seven.
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Added under heading #1
        END

        Board: [1] Ancient Rome — [1.1] Roads connected the empire. [2] Empire Facts — [2.1] Aqueducts carried water.
        Instruction: "combine them under the same heading"
        OP: MERGE_SECTIONS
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

        Board: [1] Lesson Intro — [1.1] Water boils at 100 degrees.
        Instruction: "change the heading to States of Matter"
        OP: UPDATE_HEADING
        SECTION: 1
        POINT_INDEX: NONE
        TARGET_SECTION: NONE
        HEADING: States of Matter
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Updated heading
        END

        Board: [1] Ecosystems — [1.1] Plants make glucose. [1.2] Animals eat plants.
        Instruction: "change the second point to Consumers get energy by eating plants or animals."
        OP: UPDATE_POINT
        SECTION: 1
        POINT_INDEX: 2
        TARGET_SECTION: NONE
        HEADING: NONE
        POINT: Consumers get energy by eating plants or animals.
        SIMPLE: Consumers eat plants or animals for energy.
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Updated point
        END
        """
    }

    private let worker = LocalLLMWorker()
    private let appleModel = SystemLanguageModel(
        useCase: .general,
        guardrails: .permissiveContentTransformations
    )
    private var prewarmedAppleSession: LanguageModelSession?

    private var currentTier: LLMQualityTier = .light
    private var currentFaithfulness: NoteFaithfulness = .conciseSummary
    private var currentContextTokens: Int = 4096
    private var customModelURL: URL?

    public init() {}

    public func configure(
        tier: LLMQualityTier,
        faithfulness: NoteFaithfulness = .closeToMyWords,
        contextTokens: Int? = nil,
        customModelURL: URL?
    ) async -> IntelligenceEngineStatus {
        self.currentTier = tier
        self.currentFaithfulness = faithfulness
        self.currentContextTokens = contextTokens ?? tier.contextTokens
        self.customModelURL = customModelURL

        switch tier {
        case .light:
            await worker.stop()
            self.currentContextTokens = 4096
            prewarmAppleSession()
            if appleModel.isAvailable {
                return .appleFoundationModelsReady
            }
            return .fallbackOnly("Apple Foundation Models is unavailable on this Mac.")

        case .standard, .highQuality:
            let modelURL = effectiveGGUFModelURL(tier: tier, customURL: customModelURL)
            if let modelURL {
                do {
                    try await worker.start(
                        modelURL: modelURL,
                        contextTokens: currentContextTokens,
                        systemPrompt: Self.systemPrompt(for: faithfulness)
                    )
                    let name = await worker.loadedModelDisplayName ?? modelURL.deletingPathExtension().lastPathComponent
                    return .localModelReady(name)
                } catch {
                    await worker.stop()
                    self.currentContextTokens = 4096
                    if appleModel.isAvailable {
                        prewarmAppleSession()
                        return .appleFoundationModelsReady
                    }
                    return .fallbackOnly(error.localizedDescription)
                }
            } else {
                await worker.stop()
                self.currentContextTokens = 4096
                if appleModel.isAvailable {
                    prewarmAppleSession()
                    return .appleFoundationModelsReady
                } else {
                    return .fallbackOnly("No local model installed. Download Qwen 3 4B in Settings.")
                }
            }
        }
    }

    public func currentContextMetricsSnapshot() async -> (systemTokens: Int, maxContextTokens: Int) {
        let sys = await worker.lastSystemPromptTokens
        let ctx = await worker.activeContextTokens
        if sys > 0 {
            return (sys, ctx)
        }
        return (max(180, Self.systemPrompt(for: currentFaithfulness).count / 4), currentContextTokens)
    }

    public func shutdown() async {
        await worker.stop()
        prewarmedAppleSession = nil
    }

    /// Primary Cornell multi-point distillation call separating earlier background context from the newest explicit point.
    public func distill(
        earlierContext: String = "",
        recentTranscript: String,
        highlightedAfterPhrase: String = "",
        existingSections: [ClassroomNote] = [],
        lessonTitle: String = "",
        forceAppendToLastSection: Bool = false,
        forceNewHeading: Bool = false,
        maxTranscriptChars: Int? = nil
    ) async -> DistilledNoteResult {
        let cleanedEarlier = earlierContext.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedRecent = recentTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedHighlight = highlightedAfterPhrase.trimmingCharacters(in: .whitespacesAndNewlines)

        let combinedSource = [cleanedEarlier, cleanedRecent, cleanedHighlight]
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard !combinedSource.isEmpty else {
            return DistilledNoteResult(
                action: forceNewHeading ? .newSection : .newSection,
                heading: "New Heading",
                takeaway: "",
                engineUsed: "Empty"
            )
        }

        let effectiveMaxChars = maxTranscriptChars ?? currentTier.recommendedTranscriptChars
        let sourceForScope = [cleanedHighlight, cleanedRecent].filter { !$0.isEmpty }.joined(separator: " ")
        let explicitTargetSection = forceNewHeading ? nil : (
            Self.extractExplicitHeadingNumber(in: cleanedHighlight, maxSection: existingSections.count)
            ?? Self.extractExplicitHeadingNumber(in: cleanedRecent, maxSection: existingSections.count)
        )
        let userPrompt = buildUserPrompt(
            earlierContext: cleanedEarlier,
            recentTranscript: cleanedRecent,
            highlightedAfterPhrase: cleanedHighlight,
            existingSections: existingSections,
            lessonTitle: lessonTitle,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: forceNewHeading,
            explicitTargetSection: explicitTargetSection,
            maxChars: effectiveMaxChars
        )

        if currentTier != .light,
           let modelURL = effectiveGGUFModelURL(tier: currentTier, customURL: customModelURL) {
            do {
                if !(await worker.isRunning) {
                    try await worker.start(
                        modelURL: modelURL,
                        contextTokens: currentContextTokens,
                        systemPrompt: Self.systemPrompt(for: currentFaithfulness)
                    )
                }
                let response = try await worker.distillWithMetrics(userPrompt: userPrompt)
                let telemetry = TokenTelemetry(
                    systemTokens: response.systemTokens,
                    userTokens: response.userTokens,
                    generatedTokens: response.generatedTokens,
                    maxContextTokens: response.maxContextTokens,
                    isExact: true
                )
                let parsed = Self.parseStructuredCapture(response.text)
                let name = await worker.loadedModelDisplayName ?? "Local LLM"

                if parsed.action == .noChange && !forceNewHeading && cleanedHighlight.isEmpty && cleanedRecent.isEmpty {
                    return DistilledNoteResult(
                        action: .noChange,
                        heading: "",
                        takeaway: "",
                        engineUsed: name,
                        telemetry: telemetry
                    )
                }

                if !parsed.heading.isEmpty || !parsed.point.isEmpty || parsed.diagram != nil {
                    let safeAction = Self.applyActionConstraints(
                        parsed.action,
                        existingSections: existingSections,
                        forceAppendToLastSection: forceAppendToLastSection,
                        forceNewHeading: forceNewHeading,
                        explicitTargetSection: explicitTargetSection,
                        sourceText: sourceForScope
                    )
                    let originalText = parsed.diagram?.label ?? (parsed.point.isEmpty ? parsed.heading : parsed.point)
                    let filteredDiff = Self.contextualDifferentiated(
                        simple: parsed.differentiated,
                        original: originalText,
                        isDiagram: parsed.diagram != nil
                    )
                    let resolvedHeading = parsed.heading.isEmpty && safeAction == .newSection
                        ? Self.fallbackHeadingFrom(text: originalText)
                        : parsed.heading
                    return DistilledNoteResult(
                        action: safeAction,
                        heading: resolvedHeading,
                        takeaway: parsed.point,
                        differentiatedText: filteredDiff,
                        diagram: parsed.diagram,
                        engineUsed: name,
                        telemetry: telemetry
                    )
                }
            } catch {
                if let appleResult = await distillWithAppleFoundationModels(
                    userPrompt: userPrompt,
                    existingSections: existingSections,
                    forceAppendToLastSection: forceAppendToLastSection,
                    forceNewHeading: forceNewHeading,
                    explicitTargetSection: explicitTargetSection,
                    sourceText: sourceForScope
                ) {
                    return appleResult
                }
                let fb = Self.heuristicFallback(
                    recentTranscript: !cleanedRecent.isEmpty ? cleanedRecent : cleanedEarlier,
                    highlightedAfterPhrase: cleanedHighlight
                )
                let safeAction = Self.applyActionConstraints(
                    fb.action,
                    existingSections: existingSections,
                    forceAppendToLastSection: forceAppendToLastSection,
                    forceNewHeading: forceNewHeading,
                    explicitTargetSection: explicitTargetSection,
                    sourceText: sourceForScope
                )
                return DistilledNoteResult(
                    action: safeAction,
                    heading: fb.heading,
                    takeaway: fb.takeaway,
                    differentiatedText: fb.differentiatedText,
                    diagram: fb.diagram,
                    engineUsed: "Fallback",
                    fallbackReason: error.localizedDescription
                )
            }
        }

        if let appleResult = await distillWithAppleFoundationModels(
            userPrompt: userPrompt,
            existingSections: existingSections,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: forceNewHeading,
            explicitTargetSection: explicitTargetSection,
            sourceText: sourceForScope
        ) {
            return appleResult
        }

        let fb = Self.heuristicFallback(
            recentTranscript: !cleanedRecent.isEmpty ? cleanedRecent : cleanedEarlier,
            highlightedAfterPhrase: cleanedHighlight
        )
        let safeAction = Self.applyActionConstraints(
            fb.action,
            existingSections: existingSections,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: forceNewHeading,
            explicitTargetSection: explicitTargetSection,
            sourceText: sourceForScope
        )
        return DistilledNoteResult(
            action: safeAction,
            heading: fb.heading,
            takeaway: fb.takeaway,
            differentiatedText: fb.differentiatedText,
            diagram: fb.diagram,
            engineUsed: fb.engineUsed
        )
    }

    /// Backward-compatible overload accepting plain heading strings.
    public func distill(
        recentTranscript: String,
        highlightedAfterPhrase: String = "",
        existingHeadings: [String],
        lessonTitle: String = ""
    ) async -> DistilledNoteResult {
        let sections = existingHeadings.map { ClassroomNote(heading: $0) }
        return await distill(
            earlierContext: "",
            recentTranscript: recentTranscript,
            highlightedAfterPhrase: highlightedAfterPhrase,
            existingSections: sections,
            lessonTitle: lessonTitle
        )
    }

    /// Dedicated vocabulary distillation ("vocab" / "vocabulary word"). Always creates a standalone vocabulary section.
    public func distillVocabulary(
        earlierContext: String = "",
        recentTranscript: String,
        highlightedAfterPhrase: String = "",
        existingSections: [ClassroomNote] = [],
        lessonTitle: String = "",
        maxTranscriptChars: Int? = nil
    ) async -> DistilledNoteResult {
        let cleanedHighlight = highlightedAfterPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedRecent = recentTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedEarlier = earlierContext.trimmingCharacters(in: .whitespacesAndNewlines)

        let primarySource: String
        if !cleanedHighlight.isEmpty {
            primarySource = cleanedHighlight
        } else if !cleanedRecent.isEmpty {
            primarySource = cleanedRecent
        } else {
            primarySource = cleanedEarlier
        }

        guard !primarySource.isEmpty else {
            return DistilledNoteResult(
                action: .newSection,
                heading: "New Term",
                takeaway: "",
                isVocabulary: true,
                engineUsed: "Empty"
            )
        }

        var promptParts: [String] = []
        let trimmedTitle = lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty && !trimmedTitle.contains("Lesson Notes") {
            promptParts.append("Lesson: \(trimmedTitle)")
        }
        if !existingSections.isEmpty {
            let vocabTerms = existingSections.filter { $0.isVocabulary }.map { $0.heading }
            if !vocabTerms.isEmpty {
                promptParts.append("Existing vocabulary terms: \(vocabTerms.joined(separator: ", "))")
            }
        }
        let maxChars = min(3000, maxTranscriptChars ?? currentTier.recommendedTranscriptChars)
        if !cleanedEarlier.isEmpty && cleanedEarlier != primarySource {
            promptParts.append("Earlier context:\n\"\(String(cleanedEarlier.suffix(min(800, maxChars))))\"")
        }
        promptParts.append("Spoken vocabulary word and definition (EXTRACT THIS):\n\"\(String(primarySource.suffix(maxChars)))\"")
        let userPrompt = promptParts.joined(separator: "\n\n")

        if currentTier != .light,
           let modelURL = effectiveGGUFModelURL(tier: currentTier, customURL: customModelURL) {
            do {
                if !(await worker.isRunning) {
                    try await worker.start(
                        modelURL: modelURL,
                        contextTokens: currentContextTokens,
                        systemPrompt: Self.systemPrompt(for: currentFaithfulness)
                    )
                }
                let response = try await worker.runCustomWithMetrics(
                    systemPrompt: Self.vocabSystemPrompt(),
                    userPrompt: userPrompt
                )
                let telemetry = TokenTelemetry(
                    systemTokens: response.systemTokens,
                    userTokens: response.userTokens,
                    generatedTokens: response.generatedTokens,
                    maxContextTokens: response.maxContextTokens,
                    isExact: true
                )
                let parsed = Self.parseVocabCapture(response.text)
                let name = await worker.loadedModelDisplayName ?? "Local LLM"
                if !parsed.word.isEmpty {
                    let filteredDiff = Self.contextualDifferentiated(
                        simple: parsed.differentiated,
                        original: parsed.definition,
                        isDiagram: false
                    )
                    return DistilledNoteResult(
                        action: .newSection,
                        heading: parsed.word,
                        takeaway: parsed.definition,
                        differentiatedText: filteredDiff,
                        isVocabulary: true,
                        engineUsed: name,
                        telemetry: telemetry
                    )
                }
            } catch {
                // Fall through to Apple Foundation Models or heuristic
            }
        }

        if appleModel.isAvailable {
            let session = LanguageModelSession(
                model: appleModel,
                instructions: Self.vocabSystemPrompt()
            )
            let options = GenerationOptions(temperature: 0.0, maximumResponseTokens: 160)
            if let resp = try? await session.respond(to: userPrompt, options: options) {
                let parsed = Self.parseVocabCapture(resp.content)
                if !parsed.word.isEmpty {
                    let filteredDiff = Self.contextualDifferentiated(
                        simple: parsed.differentiated,
                        original: parsed.definition,
                        isDiagram: false
                    )
                    return DistilledNoteResult(
                        action: .newSection,
                        heading: parsed.word,
                        takeaway: parsed.definition,
                        differentiatedText: filteredDiff,
                        isVocabulary: true,
                        engineUsed: "Apple Foundation Models"
                    )
                }
            }
        }

        return Self.heuristicVocabFallback(source: primarySource)
    }

    /// Dedicated vocal drawing-space distillation ("draw that").
    public func distillDrawSpace(
        earlierContext: String = "",
        recentTranscript: String,
        highlightedAfterPhrase: String = "",
        existingSections: [ClassroomNote] = [],
        lessonTitle: String = "",
        forceAppendToLastSection: Bool = false,
        maxTranscriptChars: Int? = nil
    ) async -> DistilledNoteResult {
        let cleanedSource = [recentTranscript, highlightedAfterPhrase]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let explicitTargetSection = Self.extractExplicitHeadingNumber(
            in: highlightedAfterPhrase,
            maxSection: existingSections.count
        ) ?? Self.extractExplicitHeadingNumber(
            in: recentTranscript,
            maxSection: existingSections.count
        )

        let userPrompt = buildUserPrompt(
            earlierContext: earlierContext.trimmingCharacters(in: .whitespacesAndNewlines),
            recentTranscript: recentTranscript.trimmingCharacters(in: .whitespacesAndNewlines),
            highlightedAfterPhrase: highlightedAfterPhrase.trimmingCharacters(in: .whitespacesAndNewlines),
            existingSections: existingSections,
            lessonTitle: lessonTitle,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: false,
            explicitTargetSection: explicitTargetSection,
            maxChars: min(4000, maxTranscriptChars ?? currentTier.recommendedTranscriptChars)
        )

        let lastTopical = Self.lastTopicalSectionIndex(in: existingSections)

        if currentTier != .light,
           let modelURL = effectiveGGUFModelURL(tier: currentTier, customURL: customModelURL) {
            do {
                if !(await worker.isRunning) {
                    try await worker.start(
                        modelURL: modelURL,
                        contextTokens: currentContextTokens,
                        systemPrompt: Self.systemPrompt(for: currentFaithfulness)
                    )
                }
                let response = try await worker.runCustomWithMetrics(
                    systemPrompt: Self.drawSystemPrompt(),
                    userPrompt: userPrompt
                )
                let telemetry = TokenTelemetry(
                    systemTokens: response.systemTokens,
                    userTokens: response.userTokens,
                    generatedTokens: response.generatedTokens,
                    maxContextTokens: response.maxContextTokens,
                    isExact: true
                )
                let parsed = Self.parseStructuredCapture(response.text)
                let name = await worker.loadedModelDisplayName ?? "Local LLM"
                let diagram = parsed.diagram ?? Self.detectDiagramHint(in: cleanedSource) ?? DiagramPlaceholder(
                    shape: .rectangle,
                    label: cleanedSource.isEmpty ? "Draw your diagram here" : cleanedSource
                )
                let defaultAction: DistilledAction = lastTopical.map { .appendToSection($0) } ?? .newSection
                let safeAction = Self.applyActionConstraints(
                    parsed.action == .noChange ? defaultAction : parsed.action,
                    existingSections: existingSections,
                    forceAppendToLastSection: forceAppendToLastSection,
                    forceNewHeading: false,
                    explicitTargetSection: explicitTargetSection,
                    sourceText: cleanedSource
                )
                let filteredDiff = Self.contextualDifferentiated(
                    simple: parsed.differentiated,
                    original: diagram.label,
                    isDiagram: true
                )
                return DistilledNoteResult(
                    action: safeAction,
                    heading: parsed.heading.isEmpty ? "Drawing Activity" : parsed.heading,
                    takeaway: "",
                    differentiatedText: filteredDiff,
                    diagram: diagram,
                    engineUsed: name,
                    telemetry: telemetry
                )
            } catch {
                // Fall through to Apple Foundation Models or heuristic
            }
        }

        if appleModel.isAvailable {
            let session = LanguageModelSession(
                model: appleModel,
                instructions: Self.drawSystemPrompt()
            )
            let options = GenerationOptions(temperature: 0.0, maximumResponseTokens: 160)
            if let resp = try? await session.respond(to: userPrompt, options: options) {
                let parsed = Self.parseStructuredCapture(resp.content)
                let diagram = parsed.diagram ?? Self.detectDiagramHint(in: cleanedSource) ?? DiagramPlaceholder(
                    shape: .rectangle,
                    label: cleanedSource.isEmpty ? "Draw your diagram here" : cleanedSource
                )
                let defaultAction: DistilledAction = lastTopical.map { .appendToSection($0) } ?? .newSection
                let safeAction = Self.applyActionConstraints(
                    parsed.action == .noChange ? defaultAction : parsed.action,
                    existingSections: existingSections,
                    forceAppendToLastSection: forceAppendToLastSection,
                    forceNewHeading: false,
                    explicitTargetSection: explicitTargetSection,
                    sourceText: cleanedSource
                )
                let filteredDiff = Self.contextualDifferentiated(
                    simple: parsed.differentiated,
                    original: diagram.label,
                    isDiagram: true
                )
                return DistilledNoteResult(
                    action: safeAction,
                    heading: parsed.heading.isEmpty ? "Drawing Activity" : parsed.heading,
                    takeaway: "",
                    differentiatedText: filteredDiff,
                    diagram: diagram,
                    engineUsed: "Apple Foundation Models"
                )
            }
        }

        let diagram = Self.detectDiagramHint(in: cleanedSource) ?? DiagramPlaceholder(
            shape: .rectangle,
            label: cleanedSource.isEmpty ? "Draw your diagram here" : cleanedSource
        )
        let defaultAction: DistilledAction = lastTopical.map { .appendToSection($0) } ?? .newSection
        let action = Self.applyActionConstraints(
            defaultAction,
            existingSections: existingSections,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: false,
            explicitTargetSection: explicitTargetSection,
            sourceText: cleanedSource
        )
        return DistilledNoteResult(
            action: action,
            heading: "Drawing Activity",
            takeaway: "",
            differentiatedText: "",
            diagram: diagram,
            engineUsed: "Fallback"
        )
    }

    /// Plans one or more live voice-triggered board edits ("let's change that ...").
    public func editBoard(
        instruction: String,
        recentTranscript: String,
        currentSections: [ClassroomNote],
        lessonTitle: String = ""
    ) async -> VoiceEditResult {
        let cleanedInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedInstruction.isEmpty else {
            return VoiceEditResult(
                actions: [],
                summaryMessage: "Edit cancelled",
                engineUsed: "Empty"
            )
        }

        let userPrompt = buildEditUserPrompt(
            instruction: cleanedInstruction,
            recentTranscript: recentTranscript,
            currentSections: currentSections,
            lessonTitle: lessonTitle
        )

        if currentTier != .light,
           let modelURL = effectiveGGUFModelURL(tier: currentTier, customURL: customModelURL) {
            do {
                if !(await worker.isRunning) {
                    try await worker.start(
                        modelURL: modelURL,
                        contextTokens: currentContextTokens,
                        systemPrompt: Self.systemPrompt(for: currentFaithfulness)
                    )
                }
                let response = try await worker.runCustomWithMetrics(
                    systemPrompt: Self.editSystemPrompt(),
                    userPrompt: userPrompt
                )
                let telemetry = TokenTelemetry(
                    systemTokens: response.systemTokens,
                    userTokens: response.userTokens,
                    generatedTokens: response.generatedTokens,
                    maxContextTokens: response.maxContextTokens,
                    isExact: true
                )
                let name = await worker.loadedModelDisplayName ?? "Local LLM"
                let parsed = Self.parseEditResponse(response.text, engineUsed: name, telemetry: telemetry)
                if !parsed.actions.isEmpty {
                    return parsed
                }
                // Try heuristic fallback if the model returned NO_CHANGE on a clear verbal command
                let fb = Self.heuristicEditFallback(instruction: cleanedInstruction, currentSections: currentSections)
                if !fb.actions.isEmpty {
                    return VoiceEditResult(
                        actions: fb.actions,
                        summaryMessage: fb.summaryMessage,
                        engineUsed: fb.engineUsed,
                        telemetry: telemetry
                    )
                }
                return parsed
            } catch {
                if let appleEdit = await editWithAppleFoundationModels(userPrompt: userPrompt) {
                    return appleEdit
                }
                return Self.heuristicEditFallback(instruction: cleanedInstruction, currentSections: currentSections)
            }
        }

        if let appleEdit = await editWithAppleFoundationModels(userPrompt: userPrompt) {
            return appleEdit
        }

        return Self.heuristicEditFallback(instruction: cleanedInstruction, currentSections: currentSections)
    }

    // MARK: - Helpers

    private func effectiveGGUFModelURL(tier: LLMQualityTier, customURL: URL?) -> URL? {
        if tier == .highQuality, let customURL, FileManager.default.fileExists(atPath: customURL.path) {
            return customURL
        }
        return LocalLLMWorker.locateInstalledModelURL()
    }

    private func prewarmAppleSession() {
        guard appleModel.isAvailable else { return }
        let session = LanguageModelSession(
            model: appleModel,
            instructions: Self.appleInstructions(for: currentFaithfulness)
        )
        session.prewarm()
        prewarmedAppleSession = session
    }

    private func distillWithAppleFoundationModels(
        userPrompt: String,
        existingSections: [ClassroomNote],
        forceAppendToLastSection: Bool,
        forceNewHeading: Bool,
        explicitTargetSection: Int? = nil,
        sourceText: String = ""
    ) async -> DistilledNoteResult? {
        guard appleModel.isAvailable else { return nil }
        let session = prewarmedAppleSession ?? LanguageModelSession(
            model: appleModel,
            instructions: Self.appleInstructions(for: currentFaithfulness)
        )
        prewarmedAppleSession = nil

        let options = GenerationOptions(
            temperature: 0.0,
            maximumResponseTokens: 160
        )
        let prompt = """
        \(userPrompt)

        Reply with ACTION, HEADING, POINT, SIMPLE, DIAGRAM, DIAGRAM_LABEL, and END.
        """
        defer {
            Task { [weak self] in
                await self?.prewarmAppleSession()
            }
        }

        guard let response = try? await session.respond(to: prompt, options: options) else {
            return nil
        }

        let parsed = Self.parseStructuredCapture(response.content)
        if parsed.action == .noChange && !forceNewHeading {
            return DistilledNoteResult(
                action: .noChange,
                heading: "",
                takeaway: "",
                engineUsed: "Apple Foundation Models"
            )
        }
        guard !parsed.heading.isEmpty || !parsed.point.isEmpty || parsed.diagram != nil else { return nil }
        let safeAction = Self.applyActionConstraints(
            parsed.action,
            existingSections: existingSections,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: forceNewHeading,
            explicitTargetSection: explicitTargetSection,
            sourceText: sourceText
        )
        let original = parsed.diagram?.label ?? (parsed.point.isEmpty ? parsed.heading : parsed.point)
        let diff = Self.contextualDifferentiated(
            simple: parsed.differentiated,
            original: original,
            isDiagram: parsed.diagram != nil
        )
        return DistilledNoteResult(
            action: safeAction,
            heading: parsed.heading.isEmpty && safeAction == .newSection ? Self.fallbackHeadingFrom(text: original) : parsed.heading,
            takeaway: parsed.point,
            differentiatedText: diff,
            diagram: parsed.diagram,
            engineUsed: "Apple Foundation Models"
        )
    }

    private func editWithAppleFoundationModels(userPrompt: String) async -> VoiceEditResult? {
        guard appleModel.isAvailable else { return nil }
        let session = LanguageModelSession(
            model: appleModel,
            instructions: Self.editSystemPrompt()
        )
        let options = GenerationOptions(
            temperature: 0.0,
            maximumResponseTokens: 384
        )
        guard let response = try? await session.respond(to: userPrompt, options: options) else {
            return nil
        }
        return Self.parseEditResponse(response.content, engineUsed: "Apple Foundation Models")
    }

    private func buildUserPrompt(
        earlierContext: String,
        recentTranscript: String,
        highlightedAfterPhrase: String,
        existingSections: [ClassroomNote],
        lessonTitle: String,
        forceAppendToLastSection: Bool,
        forceNewHeading: Bool,
        explicitTargetSection: Int? = nil,
        maxChars: Int
    ) -> String {
        var parts: [String] = []
        let trimmedTitle = lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty && !trimmedTitle.contains("Lesson Notes") {
            parts.append("Lesson: \(trimmedTitle)")
        }

        if !existingSections.isEmpty {
            // Default capture target is ONLY the immediately prior topical heading (skipping [VOCAB] definitions).
            if let lastTopical = Self.lastTopicalSectionIndex(in: existingSections) {
                let sec = existingSections[lastTopical - 1]
                parts.append("Immediately prior active heading: [\(lastTopical)] \(sec.heading)")
            }

            let formatted = existingSections.enumerated().map { index, section -> String in
                let tag = section.isVocabulary ? "[VOCAB] " : ""
                let pts = section.points.suffix(4).map { pt -> String in
                    if let d = pt.diagram {
                        return "[\(d.shape.rawValue) box: \(d.label)]"
                    }
                    return pt.text
                }.filter { !$0.isEmpty }
                if pts.isEmpty {
                    return "[\(index + 1)] \(tag)\(section.heading)"
                }
                return "[\(index + 1)] \(tag)\(section.heading) — \(pts.joined(separator: "; "))"
            }.joined(separator: "\n")
            let vocabNotice = existingSections.contains(where: { $0.isVocabulary })
                ? "\n(Older sections are read-only context unless the teacher explicitly asks by heading number or name. NEVER append normal points to a [VOCAB] entry unless numbered.)"
                : "\n(Older sections are read-only context unless the teacher explicitly asks by heading number or name.)"
            parts.append("Current board sections:\n\(formatted)\(vocabNotice)")
        } else {
            parts.append("Current board sections: (empty)")
        }

        if forceNewHeading {
            parts.append("MANDATORY ACTION: NEW (the teacher asked to start a new heading).")
        } else if let explicit = explicitTargetSection, (1...existingSections.count).contains(explicit) {
            parts.append("MANDATORY ACTION: APPEND \(explicit) (the teacher explicitly asked to add under heading #\(explicit); omit 'under heading \(explicit)' from POINT).")
        } else if forceAppendToLastSection, let lastTopical = Self.lastTopicalSectionIndex(in: existingSections) {
            parts.append("MANDATORY ACTION: APPEND \(lastTopical) (stay under current topical heading until teacher starts a new topic).")
        }

        if !earlierContext.isEmpty {
            let earlierBudget = max(400, Int(Double(maxChars) * 0.65))
            let clippedEarlier = earlierContext.count > earlierBudget
                ? String(earlierContext.suffix(earlierBudget))
                : earlierContext
            parts.append("Earlier conversation background (context ONLY — do NOT re-capture):\n\"\(clippedEarlier)\"")
        }

        if !recentTranscript.isEmpty && !highlightedAfterPhrase.isEmpty {
            let clippedRecent = recentTranscript.count > maxChars
                ? String(recentTranscript.suffix(maxChars))
                : recentTranscript
            parts.append("Speech leading up to the command:\n\"\(clippedRecent)\"")
            parts.append("Speech spoken right after the command (combine with leading speech if it continues the same thought, or prioritise if it states the point/instruction directly):\n\"\(highlightedAfterPhrase)\"")
        } else if !recentTranscript.isEmpty {
            let clippedRecent = recentTranscript.count > maxChars
                ? String(recentTranscript.suffix(maxChars))
                : recentTranscript
            parts.append("Newest speech since last note (CAPTURE THIS explicit point):\n\"\(clippedRecent)\"")
        } else if !highlightedAfterPhrase.isEmpty {
            parts.append("Remark spoken right after the command phrase (PRIORITISE THIS):\n\"\(highlightedAfterPhrase)\"")
        }
        return parts.joined(separator: "\n\n")
    }

    private func buildEditUserPrompt(
        instruction: String,
        recentTranscript: String,
        currentSections: [ClassroomNote],
        lessonTitle: String
    ) -> String {
        var parts: [String] = []
        let trimmedTitle = lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            parts.append("Lesson: \(trimmedTitle)")
        }
        if currentSections.isEmpty {
            parts.append("Current board: (empty)")
        } else {
            let lines = currentSections.enumerated().map { sIdx, section -> String in
                let tag = section.isVocabulary ? "[VOCAB] " : ""
                var rows = ["[\(sIdx + 1)] \(tag)\(section.heading)"]
                for (pIdx, pt) in section.points.enumerated() {
                    if let d = pt.diagram {
                        rows.append("  [\(sIdx + 1).\(pIdx + 1)] [\(d.shape.rawValue) diagram: \(d.label)]")
                    } else {
                        rows.append("  [\(sIdx + 1).\(pIdx + 1)] \(pt.text)")
                    }
                }
                return rows.joined(separator: "\n")
            }.joined(separator: "\n")
            parts.append("Current board:\n\(lines)")
        }
        if !recentTranscript.isEmpty {
            let clipped = String(recentTranscript.suffix(1800))
            parts.append("Recent speech context:\n\"\(clipped)\"")
        }
        parts.append("Teacher edit instruction:\n\"\(instruction)\"")
        return parts.joined(separator: "\n\n")
    }

    private static func lastTopicalSectionIndex(in sections: [ClassroomNote]) -> Int? {
        for idx in sections.indices.reversed() where !sections[idx].isVocabulary {
            return idx + 1
        }
        return nil
    }

    public static func applyActionConstraints(
        _ action: DistilledAction,
        existingSections: [ClassroomNote],
        forceAppendToLastSection: Bool,
        forceNewHeading: Bool,
        explicitTargetSection: Int? = nil,
        sourceText: String = ""
    ) -> DistilledAction {
        if forceNewHeading {
            return .newSection
        }
        if let explicit = explicitTargetSection, (1...existingSections.count).contains(explicit) {
            return .appendToSection(explicit)
        }
        if forceAppendToLastSection {
            if let lastTopical = lastTopicalSectionIndex(in: existingSections) {
                return .appendToSection(lastTopical)
            }
            return .newSection
        }
        switch action {
        case .appendToSection(let index):
            guard index >= 1, index <= existingSections.count else { return .newSection }
            // Never append a regular point inside a standalone vocabulary entry unless explicitly numbered above.
            if existingSections[index - 1].isVocabulary {
                return .newSection
            }
            let lastTopical = lastTopicalSectionIndex(in: existingSections)
            if index == lastTopical {
                return .appendToSection(index)
            }
            // Only allow jumping backward to an older heading if the teacher explicitly mentioned its title.
            let targetHeading = existingSections[index - 1].heading
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let lowerSource = sourceText.lowercased()
            if !targetHeading.isEmpty && targetHeading.count >= 4 && lowerSource.contains(targetHeading) {
                return .appendToSection(index)
            }
            return .newSection
        case .newSection:
            return .newSection
        case .noChange:
            return .noChange
        }
    }

    // MARK: - Contextual Differentiated Filter

    /// Allows clear, complete plain-language differentiated sentences (up to one line) while suppressing
    /// redundant copies, overly long paraphrases, or near-identical short phrases.
    public static func contextualDifferentiated(
        simple: String,
        original: String,
        isDiagram: Bool = false
    ) -> String {
        let cleanSimple = simple.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanOriginal = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSimple.isEmpty, !cleanOriginal.isEmpty else { return "" }

        let normSimple = normalizeForComparison(cleanSimple)
        let normOriginal = normalizeForComparison(cleanOriginal)
        guard !normSimple.isEmpty, !normOriginal.isEmpty, normSimple != normOriginal else {
            return ""
        }

        let origWords = normOriginal.split(separator: " ")
        let simpWords = normSimple.split(separator: " ")

        // Never display a differentiated note that is longer than the original.
        if simpWords.count > origWords.count || normSimple.count >= normOriginal.count {
            return ""
        }

        let origSet = Set(origWords)
        let simpSet = Set(simpWords)
        let intersectionCount = origSet.intersection(simpSet).count
        let unionCount = max(1, origSet.union(simpSet).count)
        let wordOverlap = Double(intersectionCount) / Double(unionCount)

        let shortThreshold = isDiagram ? 5 : 6
        if origWords.count <= shortThreshold {
            guard simpWords.count >= 3,
                  simpWords.count * 100 <= origWords.count * 70,
                  wordOverlap < 0.50 else {
                return ""
            }
            return cleanSimple
        }

        let charRatio = Double(normSimple.count) / Double(max(1, normOriginal.count))
        if charRatio >= 0.92 {
            return ""
        }
        if charRatio >= 0.85 && wordOverlap >= 0.72 {
            return ""
        }

        return cleanSimple
    }

    private static func normalizeForComparison(_ raw: String) -> String {
        var s = raw
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted)
            .joined(separator: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        for prefix in ["draw ", "sketch ", "the ", "a ", "an "] {
            if s.hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return s
    }

    // MARK: - Structured Output Parsing

    public static func parseStructuredCapture(
        _ raw: String
    ) -> (action: DistilledAction, heading: String, point: String, differentiated: String, diagram: DiagramPlaceholder?) {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { $0.uppercased() != "END" }
            .filter { !$0.hasPrefix("<") || !$0.hasSuffix(">") }

        var action: DistilledAction = .newSection
        var sawAction = false
        var heading = ""
        var point = ""
        var simple = ""
        var diagramShape: DiagramShape?
        var diagramLabel = ""

        for line in lines {
            let cleaned = line.replacingOccurrences(of: "**", with: "")
            let lower = cleaned.lowercased()

            if lower.hasPrefix("action:") {
                sawAction = true
                let value = String(cleaned.dropFirst("action:".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let upper = value.uppercased()
                if upper.hasPrefix("NONE") || upper.hasPrefix("NO_CHANGE") || upper.hasPrefix("SKIP") {
                    action = .noChange
                } else if upper.hasPrefix("APPEND") {
                    let digits = value.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
                    if let idx = Int(digits), idx >= 1 {
                        action = .appendToSection(idx)
                    } else {
                        action = .newSection
                    }
                } else {
                    action = .newSection
                }
            } else if lower.hasPrefix("heading:") {
                let candidate = String(cleaned.dropFirst("heading:".count))
                heading = isNoneToken(candidate) ? "" : sanitizeHeading(candidate)
            } else if lower.hasPrefix("point:") {
                point = sanitizeTakeaway(String(cleaned.dropFirst("point:".count)))
            } else if lower.hasPrefix("takeaway:") {
                if point.isEmpty {
                    point = sanitizeTakeaway(String(cleaned.dropFirst("takeaway:".count)))
                }
            } else if lower.hasPrefix("simple:") || lower.hasPrefix("differentiated:") {
                let dropCount = lower.hasPrefix("simple:") ? "simple:".count : "differentiated:".count
                simple = sanitizeTakeaway(String(cleaned.dropFirst(dropCount)))
            } else if lower.hasPrefix("diagram:") {
                let shapeRaw = String(cleaned.dropFirst("diagram:".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .uppercased()
                if shapeRaw.contains("RECT") {
                    diagramShape = .rectangle
                } else if shapeRaw.contains("CIRC") || shapeRaw.contains("OVAL") {
                    diagramShape = .circle
                } else if shapeRaw.contains("SQUAR") || shapeRaw.contains("BOX") {
                    diagramShape = .square
                } else {
                    diagramShape = nil
                }
            } else if lower.hasPrefix("diagram_label:") || lower.hasPrefix("label:") {
                let dropCount = lower.hasPrefix("diagram_label:") ? "diagram_label:".count : "label:".count
                diagramLabel = sanitizeTakeaway(String(cleaned.dropFirst(dropCount)))
            }
        }

        if !sawAction && heading.isEmpty && point.isEmpty && diagramShape == nil {
            let legacy = parseStructuredLines(raw)
            heading = legacy.heading
            point = legacy.takeaway
        }

        let diagram: DiagramPlaceholder?
        if let shape = diagramShape, !diagramLabel.isEmpty {
            diagram = DiagramPlaceholder(shape: shape, label: diagramLabel)
        } else {
            diagram = nil
        }

        if action == .appendToSection(0) {
            action = .newSection
        }

        return (action, heading, point, simple, diagram)
    }

    public static func parseVocabCapture(
        _ raw: String
    ) -> (word: String, definition: String, differentiated: String) {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { $0.uppercased() != "END" }
            .filter { !$0.hasPrefix("<") || !$0.hasSuffix(">") }

        var word = ""
        var definition = ""
        var simple = ""

        for line in lines {
            let cleaned = line.replacingOccurrences(of: "**", with: "")
            let lower = cleaned.lowercased()

            if lower.hasPrefix("word:") || lower.hasPrefix("term:") || lower.hasPrefix("heading:") {
                let dropCount = lower.hasPrefix("word:") ? 5 : (lower.hasPrefix("term:") ? 5 : 8)
                let candidate = String(cleaned.dropFirst(dropCount))
                if !isNoneToken(candidate) {
                    word = sanitizeHeading(candidate)
                }
            } else if lower.hasPrefix("definition:") || lower.hasPrefix("meaning:") || lower.hasPrefix("point:") || lower.hasPrefix("takeaway:") {
                let dropCount: Int
                if lower.hasPrefix("definition:") { dropCount = 11 }
                else if lower.hasPrefix("meaning:") { dropCount = 8 }
                else if lower.hasPrefix("point:") { dropCount = 6 }
                else { dropCount = 9 }
                let candidate = sanitizeTakeaway(String(cleaned.dropFirst(dropCount)))
                if !candidate.isEmpty {
                    definition = candidate
                }
            } else if lower.hasPrefix("simple:") || lower.hasPrefix("differentiated:") {
                let dropCount = lower.hasPrefix("simple:") ? 7 : 15
                simple = sanitizeTakeaway(String(cleaned.dropFirst(dropCount)))
            }
        }

        if word.isEmpty && definition.isEmpty {
            let legacy = parseStructuredLines(raw)
            word = legacy.heading
            definition = legacy.takeaway
        }

        return (word, definition, simple)
    }

    public static func parseEditResponse(
        _ raw: String,
        engineUsed: String = "Local LLM",
        telemetry: TokenTelemetry? = nil
    ) -> VoiceEditResult {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { $0.uppercased() != "END" }

        struct ActionDraft {
            var op: VoiceEditOperation = .noChange
            var sectionIndex: Int?
            var pointIndex: Int?
            var targetSectionIndex: Int?
            var heading = ""
            var pointText = ""
            var simple = ""
            var diagramShape: DiagramShape?
            var diagramLabel = ""
            var hasContent = false
        }

        var drafts: [ActionDraft] = []
        var current = ActionDraft()
        var message = ""

        func flushCurrent() {
            if current.hasContent && current.op != .noChange {
                drafts.append(current)
            }
            current = ActionDraft()
        }

        for line in lines {
            let cleaned = line.replacingOccurrences(of: "**", with: "")
            let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()

            // Block separators: ---, ===, ***, or ACTION 1: / STEP 1:
            if trimmed == "---" || trimmed == "===" || trimmed == "***"
                || (trimmed.count >= 3 && trimmed.allSatisfy { $0 == "-" || $0 == "=" }) {
                flushCurrent()
                continue
            }
            if lower.range(of: #"^(?:action|step)\s*\d*\s*:?\s*$"#, options: .regularExpression) != nil {
                flushCurrent()
                continue
            }

            if lower.hasPrefix("op:") {
                if current.hasContent {
                    flushCurrent()
                }
                let val = String(trimmed.dropFirst("op:".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .uppercased()
                    .replacingOccurrences(of: " ", with: "_")
                current.op = mapEditOperationAlias(val)
                current.hasContent = true
            } else if lower.hasPrefix("section:") {
                current.sectionIndex = parseOptionalIndex(String(trimmed.dropFirst("section:".count)))
            } else if lower.hasPrefix("point_index:") {
                current.pointIndex = parseOptionalIndex(String(trimmed.dropFirst("point_index:".count)))
            } else if lower.hasPrefix("target_section:") {
                current.targetSectionIndex = parseOptionalIndex(String(trimmed.dropFirst("target_section:".count)))
            } else if lower.hasPrefix("heading:") || lower.hasPrefix("word:") || lower.hasPrefix("term:") {
                let dropCount = lower.hasPrefix("heading:") ? 8 : 5
                let rawH = String(trimmed.dropFirst(dropCount))
                current.heading = isNoneToken(rawH) ? "" : sanitizeHeading(rawH)
            } else if lower.hasPrefix("point:") || lower.hasPrefix("definition:") {
                let dropCount = lower.hasPrefix("point:") ? 6 : 11
                current.pointText = sanitizeTakeaway(String(trimmed.dropFirst(dropCount)))
            } else if lower.hasPrefix("simple:") {
                current.simple = sanitizeTakeaway(String(trimmed.dropFirst("simple:".count)))
            } else if lower.hasPrefix("diagram:") {
                let shapeRaw = String(trimmed.dropFirst("diagram:".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .uppercased()
                if shapeRaw.contains("RECT") {
                    current.diagramShape = .rectangle
                } else if shapeRaw.contains("CIRC") || shapeRaw.contains("OVAL") {
                    current.diagramShape = .circle
                } else if shapeRaw.contains("SQUAR") || shapeRaw.contains("BOX") {
                    current.diagramShape = .square
                } else {
                    current.diagramShape = nil
                }
            } else if lower.hasPrefix("diagram_label:") {
                current.diagramLabel = sanitizeTakeaway(String(trimmed.dropFirst("diagram_label:".count)))
            } else if lower.hasPrefix("message:") {
                message = sanitizeTakeaway(String(trimmed.dropFirst("message:".count)))
            }
        }
        flushCurrent()

        let actions: [VoiceEditAction] = drafts.map { draft in
            let diagram: DiagramPlaceholder?
            if let shape = draft.diagramShape, !draft.diagramLabel.isEmpty {
                diagram = DiagramPlaceholder(shape: shape, label: draft.diagramLabel)
            } else {
                diagram = nil
            }
            let diffOriginal = diagram?.label ?? draft.pointText
            let diff = contextualDifferentiated(
                simple: draft.simple,
                original: diffOriginal,
                isDiagram: diagram != nil
            )
            return VoiceEditAction(
                operation: draft.op,
                sectionIndex: draft.sectionIndex,
                pointIndex: draft.pointIndex,
                targetSectionIndex: draft.targetSectionIndex,
                heading: draft.heading,
                pointText: draft.pointText,
                differentiatedText: diff,
                diagram: diagram,
                isVocabulary: draft.op == .addVocab
            )
        }

        let fallbackMsg: String = {
            if !message.isEmpty { return message }
            if actions.count > 1 { return "Applied \(actions.count) changes" }
            guard let first = actions.first else { return "No change made" }
            switch first.operation {
            case .updateHeading: return "Updated heading"
            case .updatePoint: return "Updated point"
            case .updateSection: return "Updated section"
            case .addPoint: return "Added point"
            case .addHeading: return "Added heading"
            case .addVocab: return "Added vocab word"
            case .addDiagram: return "Added drawing space"
            case .deletePoint: return "Removed point"
            case .deleteHeading: return "Removed heading"
            case .movePoint: return "Moved point"
            case .mergeSections: return "Combined headings"
            case .noChange: return "No change made"
            }
        }()

        return VoiceEditResult(
            actions: actions,
            summaryMessage: fallbackMsg,
            engineUsed: engineUsed,
            telemetry: telemetry
        )
    }

    private static func mapEditOperationAlias(_ token: String) -> VoiceEditOperation {
        if let exact = VoiceEditOperation(rawValue: token) {
            return exact
        }
        switch token {
        case "COMBINE_SECTIONS", "COMBINE", "MERGE", "MERGE_HEADINGS", "COMBINE_HEADINGS":
            return .mergeSections
        case "RENAME_HEADING", "EDIT_HEADING", "CHANGE_HEADING":
            return .updateHeading
        case "EDIT_POINT", "CHANGE_POINT", "UPDATE_NOTE":
            return .updatePoint
        case "REMOVE_POINT", "DELETE_NOTE", "REMOVE_NOTE":
            return .deletePoint
        case "REMOVE_HEADING", "REMOVE_SECTION", "DELETE_SECTION":
            return .deleteHeading
        case "MOVE_NOTE", "MOVE":
            return .movePoint
        case "ADD_VOCAB", "ADD_VOCABULARY", "VOCAB":
            return .addVocab
        case "ADD_SECTION", "NEW_HEADING":
            return .addHeading
        case "ADD_NOTE":
            return .addPoint
        default:
            return .noChange
        }
    }

    public static func parseStructuredLines(_ raw: String) -> (heading: String, takeaway: String) {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { !$0.hasPrefix("<") || !$0.hasSuffix(">") }
            .filter { $0.uppercased() != "END" }

        var heading = ""
        var takeaway = ""

        for line in lines {
            let cleaned = line.replacingOccurrences(of: "**", with: "")
            let lower = cleaned.lowercased()
            if lower.hasPrefix("heading:") {
                let candidate = String(cleaned.dropFirst("heading:".count))
                heading = isNoneToken(candidate) ? "" : sanitizeHeading(candidate)
            } else if lower.hasPrefix("takeaway:") {
                takeaway = sanitizeTakeaway(String(cleaned.dropFirst("takeaway:".count)))
            } else if lower.hasPrefix("point:") {
                takeaway = sanitizeTakeaway(String(cleaned.dropFirst("point:".count)))
            }
        }

        if heading.isEmpty, let first = lines.first {
            heading = sanitizeHeading(first.replacingOccurrences(of: "**", with: ""))
        }
        if takeaway.isEmpty, lines.count >= 2 {
            takeaway = sanitizeTakeaway(lines[1].replacingOccurrences(of: "**", with: ""))
        }

        return (heading, takeaway)
    }

    public static func sanitizeHeading(_ raw: String) -> String {
        var cleaned = raw
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'#*•-:."))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        cleaned = cleaned.replacingOccurrences(
            of: #"^(heading|section|title)\s*:\s*"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func sanitizeTakeaway(_ raw: String) -> String {
        var cleaned = raw
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        cleaned = cleaned.replacingOccurrences(
            of: #"^(takeaway|summary|detail|point|simple|message)\s*:\s*"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if isNoneToken(cleaned) {
            return ""
        }
        return cleaned
    }

    private static func isNoneToken(_ raw: String) -> Bool {
        let normalized = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return normalized.isEmpty || normalized == "none" || normalized == "n/a" || normalized == "na"
    }

    private static func parseOptionalIndex(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if trimmed == "LAST" || trimmed == "LATEST" || trimmed == "-1" {
            return -1
        }
        let digits = trimmed.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        if let val = Int(digits), val >= 1 {
            return val
        }
        return nil
    }

    public static func compactDifferentiated(from text: String) -> String {
        let cleaned = text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:"))
        guard !cleaned.isEmpty else { return "" }
        let words = cleaned.split(separator: " ").map(String.init)
        if words.count <= 12 {
            return ""
        }
        return words.prefix(11).joined(separator: " ") + "…"
    }

    private static func fallbackHeadingFrom(text: String) -> String {
        let words = text.split(separator: " ").prefix(5).map(String.init)
        guard !words.isEmpty else { return "Classroom Point" }
        return words.map { w -> String in
            guard let f = w.first else { return w }
            return f.uppercased() + w.dropFirst()
        }.joined(separator: " ")
    }

    public static func detectDiagramHint(in text: String) -> DiagramPlaceholder? {
        let lower = text.lowercased()
        let drawingCue = lower.contains("draw") || lower.contains("sketch") || lower.contains("leave space")
            || lower.contains("blank ") || lower.contains("box ") || lower.contains("space for")
            || lower.contains("diagram") || lower.contains("chart") || lower.contains("graph")
            || lower.contains("square") || lower.contains("rectangle") || lower.contains("rectangular")
            || lower.contains("circle")
        guard drawingCue else { return nil }

        let shape: DiagramShape
        if lower.contains("rectangle") || lower.contains("rectangular") || lower.contains("rect ") || lower.contains("chart") || lower.contains("graph") || lower.contains("timeline") || lower.contains("profile") {
            shape = .rectangle
        } else if lower.contains("circle") || lower.contains("venn") || lower.contains("cycle") {
            shape = .circle
        } else if lower.contains("square") || lower.contains("box") {
            shape = .square
        } else {
            return nil
        }

        let cleanedLabel = text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return DiagramPlaceholder(shape: shape, label: cleanedLabel.isEmpty ? "Student drawing" : cleanedLabel)
    }

    public static func heuristicFallback(
        recentTranscript: String,
        highlightedAfterPhrase: String
    ) -> DistilledNoteResult {
        let source = !highlightedAfterPhrase.isEmpty ? highlightedAfterPhrase : recentTranscript
        if let diagram = detectDiagramHint(in: source) {
            return DistilledNoteResult(
                action: .newSection,
                heading: "Drawing Activity",
                takeaway: "",
                differentiatedText: "",
                diagram: diagram,
                engineUsed: "Fallback"
            )
        }

        let sentences = source
            .components(separatedBy: CharacterSet(charactersIn: ".!?"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.split(separator: " ").count >= 2 }

        let latestSentence = sentences.last ?? source.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = latestSentence.split(separator: " ").map(String.init)
        let headingWords = Array(words.prefix(6))
        let heading = headingWords
            .map { word -> String in
                guard let first = word.first else { return word }
                return first.uppercased() + word.dropFirst()
            }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:"))

        let takeaway = words.count > 6 ? latestSentence + (latestSentence.hasSuffix(".") ? "" : ".") : ""
        let simple = takeaway.isEmpty ? "" : contextualDifferentiated(
            simple: compactDifferentiated(from: takeaway),
            original: takeaway,
            isDiagram: false
        )

        return DistilledNoteResult(
            action: .newSection,
            heading: heading.isEmpty ? "Classroom Point" : heading,
            takeaway: takeaway,
            differentiatedText: simple,
            diagram: nil,
            engineUsed: "Fallback"
        )
    }

    public static func heuristicVocabFallback(source: String) -> DistilledNoteResult {
        var cleaned = source
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip common leading vocab trigger phrases if still present.
        cleaned = cleaned.replacingOccurrences(
            of: #"^(?:vocab(?:[,\.\-\s]+word)?|vocabulary[,\.\-\s]+word)\s*[:\-—,]?\s*"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )

        let separators = [" means ", " is defined as ", " refers to ", " is ", ": ", " — ", " - "]
        var rawWord = ""
        var rawDef = ""

        for sep in separators {
            if let range = cleaned.range(of: sep, options: .caseInsensitive) {
                rawWord = String(cleaned[..<range.lowerBound])
                rawDef = String(cleaned[range.upperBound...])
                break
            }
        }

        if rawWord.isEmpty {
            let words = cleaned.split(separator: " ").map(String.init)
            if words.count <= 2 {
                rawWord = cleaned
                rawDef = ""
            } else {
                rawWord = words.prefix(1).joined(separator: " ")
                rawDef = words.dropFirst().joined(separator: " ")
            }
        }

        let termWords = sanitizeHeading(rawWord).split(separator: " ").map { w -> String in
            guard let f = w.first else { return String(w) }
            return f.uppercased() + w.dropFirst()
        }
        let word = termWords.isEmpty ? "Vocabulary Word" : termWords.joined(separator: " ")
        var definition = sanitizeTakeaway(rawDef)
        if !definition.isEmpty {
            if let first = definition.first {
                definition = first.uppercased() + definition.dropFirst()
            }
            if !definition.hasSuffix(".") && !definition.hasSuffix("!") && !definition.hasSuffix("?") {
                definition += "."
            }
        }

        let simple = definition.isEmpty ? "" : contextualDifferentiated(
            simple: compactDifferentiated(from: definition),
            original: definition,
            isDiagram: false
        )
        return DistilledNoteResult(
            action: .newSection,
            heading: word,
            takeaway: definition,
            differentiatedText: simple,
            diagram: nil,
            isVocabulary: true,
            engineUsed: "Fallback"
        )
    }

    public static func heuristicEditFallback(
        instruction: String,
        currentSections: [ClassroomNote]
    ) -> VoiceEditResult {
        let lower = instruction.lowercased()
        if lower.contains("never mind") || lower.contains("nevermind") || lower.contains("cancel") {
            return VoiceEditResult(actions: [], summaryMessage: "Edit cancelled", engineUsed: "Fallback")
        }

        // Check for compound multi-action commands ("move ... and remove ...", "delete ... and rename ...").
        let rawClauses = instruction
            .replacingOccurrences(of: #",\s*then\s+"#, with: " ||| ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s*;\s*"#, with: " ||| ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #",\s*and\s+"#, with: " ||| ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+and\s+(?=(?:move|remove|delete|scrub|rename|change|update|combine|merge|draw|add)\b)"#, with: " ||| ", options: [.regularExpression, .caseInsensitive])
            .components(separatedBy: " ||| ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if rawClauses.count >= 2 {
            var collected: [VoiceEditAction] = []
            for clause in rawClauses {
                if let action = heuristicSingleEditAction(clause: clause, currentSections: currentSections) {
                    collected.append(action)
                }
            }
            if collected.count >= 2 {
                return VoiceEditResult(
                    actions: collected,
                    summaryMessage: "Applied \(collected.count) changes",
                    engineUsed: "Fallback"
                )
            }
        }

        if let single = heuristicSingleEditAction(clause: instruction, currentSections: currentSections) {
            return VoiceEditResult(
                actions: [single],
                summaryMessage: defaultSummaryMessage(for: single.operation),
                engineUsed: "Fallback"
            )
        }

        return VoiceEditResult(
            actions: [],
            summaryMessage: "Could not apply edit",
            engineUsed: "Fallback"
        )
    }

    private static func defaultSummaryMessage(for operation: VoiceEditOperation) -> String {
        switch operation {
        case .updateHeading: return "Updated heading"
        case .updatePoint: return "Updated point"
        case .updateSection: return "Updated section"
        case .addPoint: return "Added point"
        case .addHeading: return "Added heading"
        case .addVocab: return "Added vocab word"
        case .addDiagram: return "Added drawing space"
        case .deletePoint: return "Removed point"
        case .deleteHeading: return "Removed heading"
        case .movePoint: return "Moved point"
        case .mergeSections: return "Combined headings"
        case .noChange: return "No change made"
        }
    }

    private static func heuristicSingleEditAction(
        clause: String,
        currentSections: [ClassroomNote]
    ) -> VoiceEditAction? {
        let lower = clause.lowercased()

        if (lower.contains("combine") || lower.contains("merge") || lower.contains("same heading") || lower.contains("put them together"))
            && currentSections.count >= 2 {
            return VoiceEditAction(
                operation: .mergeSections,
                sectionIndex: currentSections.count,
                targetSectionIndex: currentSections.count - 1
            )
        }

        if lower.range(of: #"\bmove\b"#, options: .regularExpression) != nil && currentSections.count >= 2 {
            var targetIdx: Int?
            for (idx, sec) in currentSections.enumerated() {
                if !sec.heading.isEmpty && lower.contains(sec.heading.lowercased()) {
                    targetIdx = idx + 1
                    break
                }
            }
            if targetIdx == nil {
                targetIdx = extractExplicitHeadingNumber(in: lower, maxSection: currentSections.count)
            }
            if let dst = targetIdx {
                // Find a source section that differs from destination and has points.
                let src = currentSections.enumerated().first(where: { ($0.offset + 1) != dst && !$0.element.points.isEmpty })?.offset
                if let srcOffset = src {
                    return VoiceEditAction(
                        operation: .movePoint,
                        sectionIndex: srcOffset + 1,
                        pointIndex: -1,
                        targetSectionIndex: dst
                    )
                }
            }
        }

        if lower.contains("remove heading") || lower.contains("delete heading") || lower.contains("delete the heading") {
            let sectionIdx = findMentionedSectionIndex(in: lower, sections: currentSections) ?? -1
            return VoiceEditAction(operation: .deleteHeading, sectionIndex: sectionIdx)
        }

        if lower.contains("remove") || lower.contains("delete") || lower.contains("scrub") {
            let sectionIdx = findMentionedSectionIndex(in: lower, sections: currentSections) ?? -1
            return VoiceEditAction(operation: .deletePoint, sectionIndex: sectionIdx, pointIndex: -1)
        }

        if let diagram = detectDiagramHint(in: clause) {
            let explicit = extractExplicitHeadingNumber(in: clause, maxSection: currentSections.count)
            return VoiceEditAction(
                operation: .addDiagram,
                sectionIndex: explicit ?? (currentSections.isEmpty ? nil : -1),
                diagram: diagram
            )
        }

        // Handle "add under heading 1 that ..." / "put under number two ..."
        if lower.contains("add ") || lower.contains("put ") {
            if let sectionIdx = extractExplicitHeadingNumber(in: clause, maxSection: currentSections.count),
               let thatRange = clause.range(of: " that ", options: .caseInsensitive) ?? clause.range(of: ": ") {
                let ptText = sanitizeTakeaway(String(clause[thatRange.upperBound...]))
                if !ptText.isEmpty {
                    var formatted = ptText
                    if let f = formatted.first { formatted = f.uppercased() + formatted.dropFirst() }
                    if !formatted.hasSuffix(".") && !formatted.hasSuffix("!") && !formatted.hasSuffix("?") {
                        formatted += "."
                    }
                    return VoiceEditAction(
                        operation: .addPoint,
                        sectionIndex: sectionIdx,
                        pointText: formatted
                    )
                }
            }
        }

        if let range = clause.range(of: "change the heading to ", options: .caseInsensitive)
            ?? clause.range(of: "rename heading to ", options: .caseInsensitive)
            ?? clause.range(of: "rename the heading to ", options: .caseInsensitive)
            ?? clause.range(of: "heading to say ", options: .caseInsensitive)
            ?? clause.range(of: "heading to ", options: .caseInsensitive) {
            let newHeading = sanitizeHeading(String(clause[range.upperBound...]))
            if !newHeading.isEmpty {
                let prefix = String(clause[..<range.lowerBound]).lowercased()
                let sectionIdx = findMentionedSectionIndex(in: prefix, sections: currentSections) ?? -1
                return VoiceEditAction(
                    operation: .updateHeading,
                    sectionIndex: sectionIdx,
                    heading: newHeading
                )
            }
        }

        if (lower.contains("heading") || lower.contains("section")),
           let explicitIdx = extractExplicitHeadingNumber(in: clause, maxSection: currentSections.count),
           let toRange = clause.range(of: " to say ", options: .caseInsensitive) ?? clause.range(of: " to ", options: .caseInsensitive) {
            let newHeading = sanitizeHeading(String(clause[toRange.upperBound...]))
            if !newHeading.isEmpty {
                return VoiceEditAction(
                    operation: .updateHeading,
                    sectionIndex: explicitIdx,
                    heading: newHeading
                )
            }
        }

        return nil
    }

    /// Extracts an explicit 1-based heading number (digits, spoken cardinals, or ordinals) from spoken text,
    /// avoiding false positives like "the number one reason".
    public static func extractExplicitHeadingNumber(in text: String, maxSection: Int) -> Int? {
        guard maxSection >= 1 else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let cardinalTok = #"#?(\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty)"#
        let ordinalTok = #"(first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth)"#
        let patterns = [
            #"(?:under|to|in|for|into|back\s+to)\s+(?:the\s+)?(?:heading|section|number)\s+"# + cardinalTok + #"\b"#,
            #"\b(?:heading|section)\s+"# + cardinalTok + #"\b"#,
            #"(?:under|to|in|for|into|back\s+to)\s+(?:the\s+)?#(\d{1,2})\b"#,
            #"(?:under|to|in|for|into|back\s+to)\s+(?:the\s+)?"# + ordinalTok + #"\s+(?:heading|section)\b"#,
            #"\b(?:the\s+)?"# + ordinalTok + #"\s+(?:heading|section)\b"#
        ]
        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: trimmed, options: [], range: nsRange),
                  match.numberOfRanges >= 2,
                  let tokenRange = Range(match.range(at: 1), in: trimmed) else {
                continue
            }
            if let num = parseHeadingNumberToken(String(trimmed[tokenRange])),
               (1...maxSection).contains(num) {
                return num
            }
        }
        return nil
    }

    private static func parseHeadingNumberToken(_ raw: String) -> Int? {
        let token = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let val = Int(token) {
            return val >= 1 ? val : nil
        }
        switch token {
        case "one", "first": return 1
        case "two", "second": return 2
        case "three", "third": return 3
        case "four", "fourth": return 4
        case "five", "fifth": return 5
        case "six", "sixth": return 6
        case "seven", "seventh": return 7
        case "eight", "eighth": return 8
        case "nine", "ninth": return 9
        case "ten", "tenth": return 10
        case "eleven": return 11
        case "twelve": return 12
        case "thirteen": return 13
        case "fourteen": return 14
        case "fifteen": return 15
        case "sixteen": return 16
        case "seventeen": return 17
        case "eighteen": return 18
        case "nineteen": return 19
        case "twenty": return 20
        default: return nil
        }
    }

    private static func findMentionedSectionIndex(in lowerText: String, sections: [ClassroomNote]) -> Int? {
        if let explicit = extractExplicitHeadingNumber(in: lowerText, maxSection: sections.count) {
            return explicit
        }
        for (idx, sec) in sections.enumerated() {
            if !sec.heading.isEmpty && lowerText.contains(sec.heading.lowercased()) {
                return idx + 1
            }
        }
        return nil
    }
}
