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
    public let engineUsed: String
    public let fallbackReason: String?
    public let telemetry: TokenTelemetry?

    public init(
        action: DistilledAction = .newSection,
        heading: String,
        takeaway: String,
        differentiatedText: String = "",
        diagram: DiagramPlaceholder? = nil,
        engineUsed: String,
        fallbackReason: String? = nil,
        telemetry: TokenTelemetry? = nil
    ) {
        self.action = action
        self.heading = heading
        self.takeaway = takeaway
        self.differentiatedText = differentiatedText
        self.diagram = diagram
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
    case addDiagram = "ADD_DIAGRAM"
    case deletePoint = "DELETE_POINT"
    case deleteHeading = "DELETE_HEADING"
    case movePoint = "MOVE_POINT"
    case mergeSections = "MERGE_SECTIONS"
    case noChange = "NO_CHANGE"
}

public struct VoiceEditResult: Equatable, Sendable {
    public let operation: VoiceEditOperation
    /// 1-based index into `currentSections`; `nil` or `-1` means the last section.
    public let sectionIndex: Int?
    /// 1-based index into the target section's points; `nil` or `-1` means the last point.
    public let pointIndex: Int?
    /// Destination 1-based section index for `MOVE_POINT` or `MERGE_SECTIONS`.
    public let targetSectionIndex: Int?
    public let heading: String
    public let pointText: String
    public let differentiatedText: String
    public let diagram: DiagramPlaceholder?
    public let summaryMessage: String
    public let engineUsed: String
    public let telemetry: TokenTelemetry?

    public init(
        operation: VoiceEditOperation,
        sectionIndex: Int? = nil,
        pointIndex: Int? = nil,
        targetSectionIndex: Int? = nil,
        heading: String = "",
        pointText: String = "",
        differentiatedText: String = "",
        diagram: DiagramPlaceholder? = nil,
        summaryMessage: String = "",
        engineUsed: String,
        telemetry: TokenTelemetry? = nil
    ) {
        self.operation = operation
        self.sectionIndex = sectionIndex
        self.pointIndex = pointIndex
        self.targetSectionIndex = targetSectionIndex
        self.heading = heading
        self.pointText = pointText
        self.differentiatedText = differentiatedText
        self.diagram = diagram
        self.summaryMessage = summaryMessage
        self.engineUsed = engineUsed
        self.telemetry = telemetry
    }
}

/// Multi-tier offline classroom note distiller, vocal drawing-space extractor, and voice-edit planner:
/// - `standard` / `highQuality`: Crash-isolated Metal Qwen 3 4B (or custom GGUF) worker up to 32K context
/// - `light`: macOS on-device Apple Foundation Models (0 MB extra app RAM)
public actor NoteDistiller {
    public static func systemPrompt(for faithfulness: NoteFaithfulness) -> String {
        switch faithfulness {
        case .closeToMyWords:
            return """
            You are a classroom Cornell-notes board scribe. Turn the speaker's explicit new point into clean structured fields.

            Critical rules:
            1. ALWAYS capture the explicit point in "Newest speech since last note" (or right after "note that"), EVEN IF it sounds off-topic, casual, humorous, surprising, or names a person. Never refuse or filter an explicit "note that" instruction, and NEVER re-capture an older sentence from "Earlier conversation background" instead of the new remark.
            2. Stay close to the speaker's own words. Remove only filler ("um", "like", "yeah"), banter, and the trigger phrase itself ("note that").
            3. Prefer keeping related points together! Always compare against "Recent active headings (prior two)" and the full board list. Use ACTION: APPEND <number> whenever the new point fits either recent heading or another listed heading. Only use ACTION: NEW when the topic clearly changes or the prompt says to start a new heading.
            4. If the prompt specifies "MANDATORY ACTION: APPEND <n>" or "MANDATORY ACTION: NEW", obey it strictly.
            5. Only write SIMPLE when the point is longer than about 7 words or uses complex phrasing and can be genuinely shortened for slower writers. If the point is already short and simple—or SIMPLE would repeat the same words—write SIMPLE: NONE.
            6. If the speaker asks students to leave blank space to draw, sketch, chart, or visualise something themselves, set DIAGRAM to SQUARE, RECTANGLE, or CIRCLE and put a concise instruction in DIAGRAM_LABEL.
            7. Only return ACTION: NONE if the newest speech contains literally zero new remark beyond repeating an already-written point word for word.

            Reply with ONLY these plain lines ending with END:
            ACTION: APPEND <section_number> | NEW | NONE
            HEADING: <Title Case heading if NEW, else NONE>
            POINT: <clean note point using the speaker's words, or NONE>
            SIMPLE: <genuinely shorter 4-8 word version if needed, else NONE>
            DIAGRAM: <SQUARE | RECTANGLE | CIRCLE | NONE>
            DIAGRAM_LABEL: <what students should draw, or NONE>
            END

            Examples:
            Board: [1] Solar System — Planets orbit the Sun due to gravity.
            Newest speech: "Mars is called the red planet because of iron oxide dust on its surface."
            ACTION: APPEND 1
            HEADING: NONE
            POINT: Mars is called the red planet because of iron oxide dust on its surface.
            SIMPLE: Mars is red from iron oxide dust.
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
            SIMPLE: Sunlight + water + CO2 make glucose.
            DIAGRAM: NONE
            DIAGRAM_LABEL: NONE
            END
            """

        case .conciseSummary:
            return """
            You are a classroom Cornell-notes board scribe. Distill the speaker's explicit new point into crisp structured plain lines.

            1. ALWAYS capture what is in "Newest speech since last note" (or after "note that"), even if casual, off-topic, humorous, or naming someone. Never re-capture an older point from background context instead.
            2. Prefer ACTION: APPEND <number> whenever the point connects to either of the prior two headings (or any listed heading). Use ACTION: NEW only when the topic genuinely shifts or the prompt forces NEW.
            3. Write SIMPLE: only when the point is longer than about 7 words and can be genuinely simplified for slower writers; otherwise SIMPLE: NONE.
            4. If the teacher asks students to leave blank space to draw/chart/sketch something, set DIAGRAM to SQUARE, RECTANGLE, or CIRCLE and put the instruction in DIAGRAM_LABEL.

            Reply with ONLY these plain lines ending with END:
            ACTION: APPEND <section_number> | NEW | NONE
            HEADING: <3 to 7 word Title Case heading if NEW, else NONE>
            POINT: <one crisp accurate sentence, or NONE>
            SIMPLE: <shorter 4-8 word version if needed, else NONE>
            DIAGRAM: <SQUARE | RECTANGLE | CIRCLE | NONE>
            DIAGRAM_LABEL: <what students should draw, or NONE>
            END
            """
        }
    }

    private static func appleInstructions(for faithfulness: NoteFaithfulness) -> String {
        switch faithfulness {
        case .closeToMyWords:
            return """
            Capture the speaker's explicit new point for Cornell notes in their own words. Never ignore an explicit "note that" even if casual or off-topic. Prefer ACTION: APPEND <number> to either recent heading rather than starting a new heading unnecessarily. Only write SIMPLE when genuinely shorter than POINT; otherwise SIMPLE: NONE.
            Reply with ONLY these lines ending with END:
            ACTION: APPEND <number> | NEW | NONE
            HEADING: Title Case heading if NEW, else NONE
            POINT: clean note point in speaker's words, or NONE
            SIMPLE: shorter 4-8 word version if needed, else NONE
            DIAGRAM: SQUARE | RECTANGLE | CIRCLE | NONE
            DIAGRAM_LABEL: drawing prompt, or NONE
            END
            """
        case .conciseSummary:
            return """
            Distill the speaker's explicit new point concisely for Cornell notes. Never ignore an explicit "note that". Prefer ACTION: APPEND <number> to either recent heading. Write SIMPLE only when genuinely shorter than POINT; otherwise SIMPLE: NONE.
            Reply with ONLY these lines ending with END:
            ACTION: APPEND <number> | NEW | NONE
            HEADING: 3 to 7 word Title Case heading if NEW, else NONE
            POINT: concise accurate sentence, or NONE
            SIMPLE: shorter 4-8 word version if needed, else NONE
            DIAGRAM: SQUARE | RECTANGLE | CIRCLE | NONE
            DIAGRAM_LABEL: drawing prompt, or NONE
            END
            """
        }
    }

    public static func drawSystemPrompt() -> String {
        """
        You create a blank drawing-space placeholder for a classroom Cornell-notes board so students draw the visual themselves.

        Pick the best shape from what the teacher described:
        - SQUARE (1:1 box: face, atom, cell, chart, icon, diagram)
        - RECTANGLE (wide box: timeline, side profile of a building, graph over time, landscape, process flow)
        - CIRCLE (cycle, Venn/pie chart, planet, globe, ring diagram)

        Keep DIAGRAM_LABEL concise, clear, and student-facing (e.g. "Side profile of a Gothic cathedral", "Chart of inflation over time").
        Write SIMPLE only if DIAGRAM_LABEL is long/detailed (more than ~7 words) and can be genuinely shortened for slower writers; otherwise write SIMPLE: NONE.
        Prefer ACTION: APPEND <number> to put the drawing space under an active heading unless it clearly starts a brand-new topic.

        Reply with ONLY these plain lines ending with END:
        ACTION: APPEND <section_number> | NEW
        HEADING: <Title Case heading if NEW, else NONE>
        DIAGRAM: <SQUARE | RECTANGLE | CIRCLE>
        DIAGRAM_LABEL: <concise instruction inside the shape>
        SIMPLE: <shorter summary ONLY if needed, else NONE>
        END
        """
    }

    public static func editSystemPrompt() -> String {
        """
        You apply a teacher's spoken edit instruction ("let's change that") to a live classroom Cornell-notes board.
        Read the numbered board sections and points ([1], [1.1], [1.2], [2], ...), then output the single best edit command.

        Valid OP values:
        - UPDATE_HEADING (rename a section heading)
        - UPDATE_POINT (rewrite a specific bullet point)
        - UPDATE_SECTION (change both a heading and a point)
        - ADD_POINT (add a manual point under an existing section)
        - ADD_HEADING (add a new heading and optional point)
        - ADD_DIAGRAM (add a drawing space placeholder: SQUARE, RECTANGLE, or CIRCLE)
        - DELETE_POINT (remove one bullet point)
        - DELETE_HEADING (remove an entire section)
        - MOVE_POINT (move a point from SECTION to TARGET_SECTION)
        - MERGE_SECTIONS (combine all points from SECTION into TARGET_SECTION and delete SECTION)
        - NO_CHANGE (only if cancelled or completely unclear)

        Use LAST when referring to the most recent section or point.
        Reply with ONLY these plain lines ending with END:
        OP: <valid OP>
        SECTION: <number | LAST | NONE>
        POINT_INDEX: <number | LAST | NONE>
        TARGET_SECTION: <number | NONE>
        HEADING: <new heading text | NONE>
        POINT: <new point text | NONE>
        SIMPLE: <shorter 4-8 word summary ONLY if needed, else NONE>
        DIAGRAM: <SQUARE | RECTANGLE | CIRCLE | NONE>
        DIAGRAM_LABEL: <drawing caption | NONE>
        MESSAGE: <short 2 to 5 word confirmation>
        END

        Examples:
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
        SIMPLE: Consumers eat plants or animals.
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Updated point
        END

        Board: [1] Ecosystems — [1.1] Plants make glucose. [1.2] Oops extra note.
        Instruction: "remove the last point"
        OP: DELETE_POINT
        SECTION: LAST
        POINT_INDEX: LAST
        TARGET_SECTION: NONE
        HEADING: NONE
        POINT: NONE
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Removed point
        END

        Board: [1] Ecosystems — [1.1] Plants make glucose.
        Instruction: "add a point that decomposers break down dead matter"
        OP: ADD_POINT
        SECTION: 1
        POINT_INDEX: NONE
        TARGET_SECTION: NONE
        HEADING: NONE
        POINT: Decomposers break down dead matter.
        SIMPLE: NONE
        DIAGRAM: NONE
        DIAGRAM_LABEL: NONE
        MESSAGE: Added point
        END
        """
    }

    private let worker = LocalLLMWorker()
    private let appleModel = SystemLanguageModel(
        useCase: .general,
        guardrails: .permissiveContentTransformations
    )
    private var prewarmedAppleSession: LanguageModelSession?

    private var currentTier: LLMQualityTier = LLMQualityTier.recommendedForCurrentMac()
    private var currentFaithfulness: NoteFaithfulness = .closeToMyWords
    private var currentContextTokens: Int = 8192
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
                    if appleModel.isAvailable {
                        prewarmAppleSession()
                        return .appleFoundationModelsReady
                    }
                    return .fallbackOnly(error.localizedDescription)
                }
            } else if appleModel.isAvailable {
                prewarmAppleSession()
                return .appleFoundationModelsReady
            } else {
                return .fallbackOnly("No offline model found.")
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
        let userPrompt = buildUserPrompt(
            earlierContext: cleanedEarlier,
            recentTranscript: cleanedRecent,
            highlightedAfterPhrase: cleanedHighlight,
            existingSections: existingSections,
            lessonTitle: lessonTitle,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: forceNewHeading,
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
                        sectionCount: existingSections.count,
                        forceAppendToLastSection: forceAppendToLastSection,
                        forceNewHeading: forceNewHeading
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
                    sectionCount: existingSections.count,
                    forceAppendToLastSection: forceAppendToLastSection,
                    forceNewHeading: forceNewHeading
                ) {
                    return appleResult
                }
                let fb = Self.heuristicFallback(
                    recentTranscript: !cleanedRecent.isEmpty ? cleanedRecent : cleanedEarlier,
                    highlightedAfterPhrase: cleanedHighlight
                )
                let safeAction = Self.applyActionConstraints(
                    fb.action,
                    sectionCount: existingSections.count,
                    forceAppendToLastSection: forceAppendToLastSection,
                    forceNewHeading: forceNewHeading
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
            sectionCount: existingSections.count,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: forceNewHeading
        ) {
            return appleResult
        }

        let fb = Self.heuristicFallback(
            recentTranscript: !cleanedRecent.isEmpty ? cleanedRecent : cleanedEarlier,
            highlightedAfterPhrase: cleanedHighlight
        )
        let safeAction = Self.applyActionConstraints(
            fb.action,
            sectionCount: existingSections.count,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: forceNewHeading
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

        let userPrompt = buildUserPrompt(
            earlierContext: earlierContext.trimmingCharacters(in: .whitespacesAndNewlines),
            recentTranscript: recentTranscript.trimmingCharacters(in: .whitespacesAndNewlines),
            highlightedAfterPhrase: highlightedAfterPhrase.trimmingCharacters(in: .whitespacesAndNewlines),
            existingSections: existingSections,
            lessonTitle: lessonTitle,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: false,
            maxChars: min(4000, maxTranscriptChars ?? currentTier.recommendedTranscriptChars)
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
                let safeAction = Self.applyActionConstraints(
                    parsed.action == .noChange ? (existingSections.isEmpty ? .newSection : .appendToSection(existingSections.count)) : parsed.action,
                    sectionCount: existingSections.count,
                    forceAppendToLastSection: forceAppendToLastSection,
                    forceNewHeading: false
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
                let safeAction = Self.applyActionConstraints(
                    parsed.action == .noChange ? (existingSections.isEmpty ? .newSection : .appendToSection(existingSections.count)) : parsed.action,
                    sectionCount: existingSections.count,
                    forceAppendToLastSection: forceAppendToLastSection,
                    forceNewHeading: false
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
        let action: DistilledAction = existingSections.isEmpty ? .newSection : .appendToSection(existingSections.count)
        return DistilledNoteResult(
            action: action,
            heading: "Drawing Activity",
            takeaway: "",
            differentiatedText: "",
            diagram: diagram,
            engineUsed: "Fallback"
        )
    }

    /// Plans a live voice-triggered board edit ("let's change that ...").
    public func editBoard(
        instruction: String,
        recentTranscript: String,
        currentSections: [ClassroomNote],
        lessonTitle: String = ""
    ) async -> VoiceEditResult {
        let cleanedInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedInstruction.isEmpty else {
            return VoiceEditResult(
                operation: .noChange,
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
                if parsed.operation != .noChange {
                    return parsed
                }
                // Try heuristic fallback if the model returned NO_CHANGE on a clear verbal command
                let fb = Self.heuristicEditFallback(instruction: cleanedInstruction, currentSections: currentSections)
                if fb.operation != .noChange {
                    return VoiceEditResult(
                        operation: fb.operation,
                        sectionIndex: fb.sectionIndex,
                        pointIndex: fb.pointIndex,
                        targetSectionIndex: fb.targetSectionIndex,
                        heading: fb.heading,
                        pointText: fb.pointText,
                        differentiatedText: fb.differentiatedText,
                        diagram: fb.diagram,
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
        return LocalLLMWorker.locateBundledModelURL()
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
        sectionCount: Int,
        forceAppendToLastSection: Bool,
        forceNewHeading: Bool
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
            sectionCount: sectionCount,
            forceAppendToLastSection: forceAppendToLastSection,
            forceNewHeading: forceNewHeading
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
            maximumResponseTokens: 200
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
        maxChars: Int
    ) -> String {
        var parts: [String] = []
        let trimmedTitle = lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty && !trimmedTitle.contains("Lesson Notes") {
            parts.append("Lesson: \(trimmedTitle)")
        }

        if !existingSections.isEmpty {
            // Explicitly highlight the prior two headings so the model reliably groups related points!
            let total = existingSections.count
            let recentIndices = max(0, total - 2)..<total
            let priorTwoSummary = recentIndices.map { i in
                "[\(i + 1)] \(existingSections[i].heading)"
            }.joined(separator: "  |  ")
            parts.append("Recent active headings (prior two): \(priorTwoSummary)")

            let formatted = existingSections.enumerated().map { index, section -> String in
                let pts = section.points.suffix(4).map { pt -> String in
                    if let d = pt.diagram {
                        return "[\(d.shape.rawValue) box: \(d.label)]"
                    }
                    return pt.text
                }.filter { !$0.isEmpty }
                if pts.isEmpty {
                    return "[\(index + 1)] \(section.heading)"
                }
                return "[\(index + 1)] \(section.heading) — \(pts.joined(separator: "; "))"
            }.joined(separator: "\n")
            parts.append("Current board sections:\n\(formatted)")
        } else {
            parts.append("Current board sections: (empty)")
        }

        if forceNewHeading {
            parts.append("MANDATORY ACTION: NEW (the teacher asked to start a new heading).")
        } else if forceAppendToLastSection && !existingSections.isEmpty {
            parts.append("MANDATORY ACTION: APPEND \(existingSections.count) (stay under current heading until teacher starts a new topic).")
        }

        if !earlierContext.isEmpty {
            let earlierBudget = max(400, Int(Double(maxChars) * 0.65))
            let clippedEarlier = earlierContext.count > earlierBudget
                ? String(earlierContext.suffix(earlierBudget))
                : earlierContext
            parts.append("Earlier conversation background (context ONLY — do NOT re-capture):\n\"\(clippedEarlier)\"")
        }

        if !recentTranscript.isEmpty {
            let clippedRecent = recentTranscript.count > maxChars
                ? String(recentTranscript.suffix(maxChars))
                : recentTranscript
            parts.append("Newest speech since last note (CAPTURE THIS explicit point):\n\"\(clippedRecent)\"")
        }

        if !highlightedAfterPhrase.isEmpty {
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
                var rows = ["[\(sIdx + 1)] \(section.heading)"]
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

    private static func applyActionConstraints(
        _ action: DistilledAction,
        sectionCount: Int,
        forceAppendToLastSection: Bool,
        forceNewHeading: Bool
    ) -> DistilledAction {
        if forceNewHeading {
            return .newSection
        }
        if forceAppendToLastSection && sectionCount > 0 {
            return .appendToSection(sectionCount)
        }
        switch action {
        case .appendToSection(let index):
            guard index >= 1, index <= sectionCount else { return .newSection }
            return .appendToSection(index)
        case .newSection:
            return .newSection
        case .noChange:
            return .noChange
        }
    }

    // MARK: - Contextual Differentiated Filter

    /// Suppresses redundant green-star differentiated notes when the original point/drawing instruction
    /// is already short or when `simple` essentially repeats the same wording.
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
        let shortThreshold = isDiagram ? 6 : 7

        // If original is already concise, only display a differentiated note if it is dramatically shorter.
        if origWords.count <= shortThreshold {
            guard simpWords.count >= 2, simpWords.count * 100 <= origWords.count * 65 else {
                return ""
            }
            return cleanSimple
        }

        if simpWords.count >= origWords.count {
            return ""
        }

        let charRatio = Double(normSimple.count) / Double(max(1, normOriginal.count))
        if charRatio >= 0.84 {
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

        var op: VoiceEditOperation = .noChange
        var sectionIndex: Int?
        var pointIndex: Int?
        var targetSectionIndex: Int?
        var heading = ""
        var pointText = ""
        var simple = ""
        var diagramShape: DiagramShape?
        var diagramLabel = ""
        var message = ""

        for line in lines {
            let cleaned = line.replacingOccurrences(of: "**", with: "")
            let lower = cleaned.lowercased()

            if lower.hasPrefix("op:") {
                let val = String(cleaned.dropFirst("op:".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .uppercased()
                    .replacingOccurrences(of: " ", with: "_")
                op = mapEditOperationAlias(val)
            } else if lower.hasPrefix("section:") {
                sectionIndex = parseOptionalIndex(String(cleaned.dropFirst("section:".count)))
            } else if lower.hasPrefix("point_index:") {
                pointIndex = parseOptionalIndex(String(cleaned.dropFirst("point_index:".count)))
            } else if lower.hasPrefix("target_section:") {
                targetSectionIndex = parseOptionalIndex(String(cleaned.dropFirst("target_section:".count)))
            } else if lower.hasPrefix("heading:") {
                let rawH = String(cleaned.dropFirst("heading:".count))
                heading = isNoneToken(rawH) ? "" : sanitizeHeading(rawH)
            } else if lower.hasPrefix("point:") {
                pointText = sanitizeTakeaway(String(cleaned.dropFirst("point:".count)))
            } else if lower.hasPrefix("simple:") {
                simple = sanitizeTakeaway(String(cleaned.dropFirst("simple:".count)))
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
            } else if lower.hasPrefix("diagram_label:") {
                diagramLabel = sanitizeTakeaway(String(cleaned.dropFirst("diagram_label:".count)))
            } else if lower.hasPrefix("message:") {
                message = sanitizeTakeaway(String(cleaned.dropFirst("message:".count)))
            }
        }

        let diagram: DiagramPlaceholder?
        if let shape = diagramShape, !diagramLabel.isEmpty {
            diagram = DiagramPlaceholder(shape: shape, label: diagramLabel)
        } else {
            diagram = nil
        }

        let diffOriginal = diagram?.label ?? pointText
        let diff = contextualDifferentiated(
            simple: simple,
            original: diffOriginal,
            isDiagram: diagram != nil
        )
        let fallbackMsg: String = {
            if !message.isEmpty { return message }
            switch op {
            case .updateHeading: return "Updated heading"
            case .updatePoint: return "Updated point"
            case .updateSection: return "Updated section"
            case .addPoint: return "Added point"
            case .addHeading: return "Added heading"
            case .addDiagram: return "Added drawing space"
            case .deletePoint: return "Removed point"
            case .deleteHeading: return "Removed heading"
            case .movePoint: return "Moved point"
            case .mergeSections: return "Combined headings"
            case .noChange: return "No change made"
            }
        }()

        return VoiceEditResult(
            operation: op,
            sectionIndex: sectionIndex,
            pointIndex: pointIndex,
            targetSectionIndex: targetSectionIndex,
            heading: heading,
            pointText: pointText,
            differentiatedText: diff,
            diagram: diagram,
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
        if words.count <= 8 {
            return ""
        }
        return words.prefix(7).joined(separator: " ") + "…"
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

    public static func heuristicEditFallback(
        instruction: String,
        currentSections: [ClassroomNote]
    ) -> VoiceEditResult {
        let lower = instruction.lowercased()
        if lower.contains("never mind") || lower.contains("nevermind") || lower.contains("cancel") {
            return VoiceEditResult(operation: .noChange, summaryMessage: "Edit cancelled", engineUsed: "Fallback")
        }
        if (lower.contains("combine") || lower.contains("merge") || lower.contains("same heading") || lower.contains("put them together"))
            && currentSections.count >= 2 {
            return VoiceEditResult(
                operation: .mergeSections,
                sectionIndex: currentSections.count,
                targetSectionIndex: currentSections.count - 1,
                summaryMessage: "Combined under heading #\(currentSections.count - 1)",
                engineUsed: "Fallback"
            )
        }
        if lower.contains("remove heading") || lower.contains("delete heading") || lower.contains("delete the heading") {
            return VoiceEditResult(
                operation: .deleteHeading,
                sectionIndex: -1,
                summaryMessage: "Removed last heading",
                engineUsed: "Fallback"
            )
        }
        if lower.contains("remove") || lower.contains("delete") || lower.contains("scrub") {
            return VoiceEditResult(
                operation: .deletePoint,
                sectionIndex: -1,
                pointIndex: -1,
                summaryMessage: "Removed last point",
                engineUsed: "Fallback"
            )
        }
        if let diagram = detectDiagramHint(in: instruction) {
            return VoiceEditResult(
                operation: .addDiagram,
                sectionIndex: currentSections.isEmpty ? nil : -1,
                diagram: diagram,
                summaryMessage: "Added drawing space",
                engineUsed: "Fallback"
            )
        }
        if let range = lower.range(of: "change the heading to ")
            ?? lower.range(of: "rename heading to ")
            ?? lower.range(of: "heading to say ")
            ?? lower.range(of: "heading to ") {
            let newHeading = sanitizeHeading(String(instruction[range.upperBound...]))
            if !newHeading.isEmpty {
                return VoiceEditResult(
                    operation: .updateHeading,
                    sectionIndex: -1,
                    heading: newHeading,
                    summaryMessage: "Updated heading",
                    engineUsed: "Fallback"
                )
            }
        }
        return VoiceEditResult(
            operation: .noChange,
            summaryMessage: "Could not apply edit",
            engineUsed: "Fallback"
        )
    }
}
