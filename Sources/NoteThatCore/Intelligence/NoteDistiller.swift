import Foundation
import FoundationModels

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

    public init(
        action: DistilledAction = .newSection,
        heading: String,
        takeaway: String,
        differentiatedText: String = "",
        diagram: DiagramPlaceholder? = nil,
        engineUsed: String,
        fallbackReason: String? = nil
    ) {
        self.action = action
        self.heading = heading
        self.takeaway = takeaway
        self.differentiatedText = differentiatedText
        self.diagram = diagram
        self.engineUsed = engineUsed
        self.fallbackReason = fallbackReason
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
    case noChange = "NO_CHANGE"
}

public struct VoiceEditResult: Equatable, Sendable {
    public let operation: VoiceEditOperation
    /// 1-based index into `currentSections`; `nil` or `-1` means the last section.
    public let sectionIndex: Int?
    /// 1-based index into the target section's points; `nil` or `-1` means the last point.
    public let pointIndex: Int?
    /// Destination 1-based section index for `MOVE_POINT`.
    public let targetSectionIndex: Int?
    public let heading: String
    public let pointText: String
    public let differentiatedText: String
    public let diagram: DiagramPlaceholder?
    public let summaryMessage: String
    public let engineUsed: String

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
        engineUsed: String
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
    }
}

/// Multi-tier offline classroom note distiller & voice-edit planner:
/// - `standard` (8 GB+ Macs): Embedded Qwen 3 4B Instruct (KV-cached Metal worker, ~0.8s/note)
/// - `highQuality` (16 GB+ Macs): Expanded context + custom local GGUF support
/// - `light` (Minimal RAM): macOS on-device Apple Foundation Models (0 MB extra app RAM)
public actor NoteDistiller {
    public static func systemPrompt(for faithfulness: NoteFaithfulness) -> String {
        switch faithfulness {
        case .closeToMyWords:
            return """
            You are a classroom Cornell-notes board scribe. Turn the single most recent point a teacher or student just made into clean structured fields.

            Stay close to the speaker's own words and phrasing. Remove filler words ("um", "like", "okay class"), student names, side banter, and "note that".

            If the point belongs under an existing board heading listed under "Current board sections", use ACTION: APPEND <number>.
            Only use ACTION: NEW when the point starts a new topic/question/heading not yet on the board.
            If this exact point is already captured on the board with no new information, reply ACTION: NONE.

            If the teacher asks students to leave blank space to draw, sketch, or create a chart/diagram/graph/picture themselves, set DIAGRAM to SQUARE, RECTANGLE, or CIRCLE and put what they should draw in DIAGRAM_LABEL.

            Always write a SIMPLE line: a very short, plain 4 to 10 word version of the point so slower writers or learners with developing English can copy the core idea quickly.

            Reply with ONLY these plain lines ending with END:
            ACTION: APPEND <section_number> | NEW | NONE
            HEADING: <Title Case heading if NEW, else NONE>
            POINT: <clean note point using the speaker's words, or NONE>
            SIMPLE: <short 4 to 10 word version of the point, or NONE>
            DIAGRAM: <SQUARE | RECTANGLE | CIRCLE | NONE>
            DIAGRAM_LABEL: <what students should draw, or NONE>
            END

            Examples:
            Board: [1] English Crown Began in 1066 — William the Conqueror conquered England.
            Speech: "Okay let's put a vocab word on the board. A conqueror is a person who takes control of land by force."
            ACTION: NEW
            HEADING: Vocabulary
            POINT: Conqueror: a person who takes control of land by force.
            SIMPLE: Conqueror = takes land by force.
            DIAGRAM: NONE
            DIAGRAM_LABEL: NONE
            END

            Board: [1] English Crown Began in 1066 — William the Conqueror conquered England. [2] Vocabulary — Conqueror: a person who takes control of land by force.
            Speech: "Another vocab word—a monarch is a king or queen who rules a kingdom."
            ACTION: APPEND 2
            HEADING: NONE
            POINT: Monarch: a king or queen who rules a kingdom.
            SIMPLE: Monarch = king or queen ruler.
            DIAGRAM: NONE
            DIAGRAM_LABEL: NONE
            END

            Board: [1] Monetary Policy — Higher interest rates slow down borrowing.
            Speech: "Leave a rectangle box here to draw a chart of inflation over time."
            ACTION: APPEND 1
            HEADING: NONE
            POINT: NONE
            SIMPLE: Draw inflation chart in box.
            DIAGRAM: RECTANGLE
            DIAGRAM_LABEL: Chart of inflation over time
            END

            Board: [1] English Crown Began in 1066 — William the Conqueror conquered England.
            Speech: "Again, William the Conqueror conquered England in 1066."
            ACTION: NONE
            HEADING: NONE
            POINT: NONE
            SIMPLE: NONE
            DIAGRAM: NONE
            DIAGRAM_LABEL: NONE
            END
            """

        case .conciseSummary:
            return """
            You are a classroom Cornell-notes board scribe. Distill ONLY the single most recent substantive point into structured plain lines.

            Group under an existing board section using ACTION: APPEND <number> when it clearly fits; use ACTION: NEW for a new topic/question; use ACTION: NONE if the point is already on the board with no new detail.
            If the teacher asks students to leave blank space to draw/sketch a chart, graph, or picture, set DIAGRAM to SQUARE, RECTANGLE, or CIRCLE and put the instruction in DIAGRAM_LABEL.
            Always include SIMPLE: an ultra-concise 4 to 10 word version for slower writers.

            Reply with ONLY these plain lines ending with END:
            ACTION: APPEND <section_number> | NEW | NONE
            HEADING: <3 to 7 word Title Case heading if NEW, else NONE>
            POINT: <one crisp accurate sentence, or NONE>
            SIMPLE: <4 to 10 word simplified core idea, or NONE>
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
            Clean up the newest classroom point for Cornell notes. Stay close to the speaker's own words and remove filler/banter/"note that".
            Reply with ONLY these lines ending with END:
            ACTION: APPEND <number> | NEW | NONE
            HEADING: Title Case heading if NEW, else NONE
            POINT: clean note point in speaker's words, or NONE
            SIMPLE: short 4 to 10 word version for slower writers, or NONE
            DIAGRAM: SQUARE | RECTANGLE | CIRCLE | NONE
            DIAGRAM_LABEL: drawing prompt, or NONE
            END
            """
        case .conciseSummary:
            return """
            Distill the newest classroom point for Cornell notes concisely. Group under an existing section if appropriate, or return NONE if already captured.
            Reply with ONLY these lines ending with END:
            ACTION: APPEND <number> | NEW | NONE
            HEADING: 3 to 7 word Title Case heading if NEW, else NONE
            POINT: concise accurate sentence, or NONE
            SIMPLE: short 4 to 10 word version for slower writers, or NONE
            DIAGRAM: SQUARE | RECTANGLE | CIRCLE | NONE
            DIAGRAM_LABEL: drawing prompt, or NONE
            END
            """
        }
    }

    public static func editSystemPrompt() -> String {
        """
        You apply a teacher's spoken edit instruction ("let's change that") to a live classroom Cornell-notes board.
        Read the numbered board sections and points ([1], [1.1], [1.2], [2], ...), then output the single best edit command.

        Valid OP values:
        - UPDATE_HEADING (change a section heading)
        - UPDATE_POINT (rewrite a specific bullet point)
        - UPDATE_SECTION (change both heading and a point)
        - ADD_POINT (add a manual point under an existing section)
        - ADD_HEADING (add a new heading and optional point)
        - ADD_DIAGRAM (add a drawing space placeholder: SQUARE, RECTANGLE, or CIRCLE)
        - DELETE_POINT (remove one bullet point)
        - DELETE_HEADING (remove an entire section)
        - MOVE_POINT (move a point to TARGET_SECTION)
        - NO_CHANGE (if the instruction is unclear or cancelled)

        Use LAST when referring to the most recent section or point.
        Reply with ONLY these plain lines ending with END:
        OP: <valid OP>
        SECTION: <number | LAST | NONE>
        POINT_INDEX: <number | LAST | NONE>
        TARGET_SECTION: <number | NONE>
        HEADING: <new heading text | NONE>
        POINT: <new point text | NONE>
        SIMPLE: <short 4 to 10 word version | NONE>
        DIAGRAM: <SQUARE | RECTANGLE | CIRCLE | NONE>
        DIAGRAM_LABEL: <drawing caption | NONE>
        MESSAGE: <short 2 to 5 word confirmation, e.g. Updated heading>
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
    private var customModelURL: URL?

    public init() {}

    public func configure(
        tier: LLMQualityTier,
        faithfulness: NoteFaithfulness = .closeToMyWords,
        customModelURL: URL?
    ) async -> IntelligenceEngineStatus {
        self.currentTier = tier
        self.currentFaithfulness = faithfulness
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
                        contextTokens: tier.contextTokens,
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

    public func shutdown() async {
        await worker.stop()
        prewarmedAppleSession = nil
    }

    /// Primary Cornell multi-point distillation call.
    public func distill(
        recentTranscript: String,
        highlightedAfterPhrase: String = "",
        existingSections: [ClassroomNote] = [],
        lessonTitle: String = ""
    ) async -> DistilledNoteResult {
        let cleanedTranscript = recentTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedHighlight = highlightedAfterPhrase.trimmingCharacters(in: .whitespacesAndNewlines)

        let combinedSource = [cleanedTranscript, cleanedHighlight]
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard !combinedSource.isEmpty else {
            return DistilledNoteResult(
                action: .newSection,
                heading: "New Heading",
                takeaway: "",
                engineUsed: "Empty"
            )
        }

        let userPrompt = buildUserPrompt(
            recentTranscript: cleanedTranscript,
            highlightedAfterPhrase: cleanedHighlight,
            existingSections: existingSections,
            lessonTitle: lessonTitle,
            maxChars: currentTier.recommendedTranscriptChars
        )

        if currentTier != .light,
           let modelURL = effectiveGGUFModelURL(tier: currentTier, customURL: customModelURL) {
            do {
                if !(await worker.isRunning) {
                    try await worker.start(
                        modelURL: modelURL,
                        contextTokens: currentTier.contextTokens,
                        systemPrompt: Self.systemPrompt(for: currentFaithfulness)
                    )
                }
                let raw = try await worker.distill(userPrompt: userPrompt)
                let parsed = Self.parseStructuredCapture(raw)
                let name = await worker.loadedModelDisplayName ?? "Local LLM"
                if parsed.action == .noChange {
                    return DistilledNoteResult(
                        action: .noChange,
                        heading: "",
                        takeaway: "",
                        engineUsed: name
                    )
                }
                if !parsed.heading.isEmpty || !parsed.point.isEmpty || parsed.diagram != nil {
                    let safeAction = Self.validateAction(parsed.action, sectionCount: existingSections.count)
                    let diff = parsed.differentiated.isEmpty
                        ? Self.compactDifferentiated(from: parsed.diagram?.label ?? (parsed.point.isEmpty ? parsed.heading : parsed.point))
                        : parsed.differentiated
                    return DistilledNoteResult(
                        action: safeAction,
                        heading: parsed.heading.isEmpty && safeAction == .newSection ? "Classroom Point" : parsed.heading,
                        takeaway: parsed.point,
                        differentiatedText: diff,
                        diagram: parsed.diagram,
                        engineUsed: name
                    )
                }
            } catch {
                if let appleResult = await distillWithAppleFoundationModels(
                    userPrompt: userPrompt,
                    sectionCount: existingSections.count
                ) {
                    return appleResult
                }
                let fb = Self.heuristicFallback(
                    recentTranscript: cleanedTranscript,
                    highlightedAfterPhrase: cleanedHighlight
                )
                return DistilledNoteResult(
                    action: fb.action,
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
            sectionCount: existingSections.count
        ) {
            return appleResult
        }

        return Self.heuristicFallback(
            recentTranscript: cleanedTranscript,
            highlightedAfterPhrase: cleanedHighlight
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
            recentTranscript: recentTranscript,
            highlightedAfterPhrase: highlightedAfterPhrase,
            existingSections: sections,
            lessonTitle: lessonTitle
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
                        contextTokens: currentTier.contextTokens,
                        systemPrompt: Self.systemPrompt(for: currentFaithfulness)
                    )
                }
                let raw = try await worker.runCustom(
                    systemPrompt: Self.editSystemPrompt(),
                    userPrompt: userPrompt
                )
                let name = await worker.loadedModelDisplayName ?? "Local LLM"
                let parsed = Self.parseEditResponse(raw, engineUsed: name)
                if parsed.operation != .noChange || !raw.isEmpty {
                    return parsed
                }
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
        sectionCount: Int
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
        if parsed.action == .noChange {
            return DistilledNoteResult(
                action: .noChange,
                heading: "",
                takeaway: "",
                engineUsed: "Apple Foundation Models"
            )
        }
        guard !parsed.heading.isEmpty || !parsed.point.isEmpty || parsed.diagram != nil else { return nil }
        let safeAction = Self.validateAction(parsed.action, sectionCount: sectionCount)
        let diff = parsed.differentiated.isEmpty
            ? Self.compactDifferentiated(from: parsed.diagram?.label ?? (parsed.point.isEmpty ? parsed.heading : parsed.point))
            : parsed.differentiated
        return DistilledNoteResult(
            action: safeAction,
            heading: parsed.heading.isEmpty && safeAction == .newSection ? "Classroom Point" : parsed.heading,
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
            maximumResponseTokens: 180
        )
        guard let response = try? await session.respond(to: userPrompt, options: options) else {
            return nil
        }
        return Self.parseEditResponse(response.content, engineUsed: "Apple Foundation Models")
    }

    private func buildUserPrompt(
        recentTranscript: String,
        highlightedAfterPhrase: String,
        existingSections: [ClassroomNote],
        lessonTitle: String,
        maxChars: Int
    ) -> String {
        var parts: [String] = []
        let trimmedTitle = lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty && !trimmedTitle.hasPrefix("Lesson Notes") {
            parts.append("Lesson: \(trimmedTitle)")
        }

        if !existingSections.isEmpty {
            let formatted = existingSections.enumerated().suffix(12).map { index, section -> String in
                let pts = section.points.suffix(3).map { pt -> String in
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

        if !recentTranscript.isEmpty {
            let clipped = recentTranscript.count > maxChars
                ? String(recentTranscript.suffix(maxChars))
                : recentTranscript
            parts.append("Recent classroom speech:\n\"\(clipped)\"")
        }
        if !highlightedAfterPhrase.isEmpty {
            parts.append("Remark spoken right after \"note that\":\n\"\(highlightedAfterPhrase)\"")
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
            let clipped = String(recentTranscript.suffix(1200))
            parts.append("Recent speech context:\n\"\(clipped)\"")
        }
        parts.append("Teacher edit instruction:\n\"\(instruction)\"")
        return parts.joined(separator: "\n\n")
    }

    private static func validateAction(_ action: DistilledAction, sectionCount: Int) -> DistilledAction {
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

        // Legacy fallback when the model emits plain unlabelled lines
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

    public static func parseEditResponse(_ raw: String, engineUsed: String = "Local LLM") -> VoiceEditResult {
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
                op = VoiceEditOperation(rawValue: val) ?? .noChange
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
                } else if shapeRaw.contains("CIRC") {
                    diagramShape = .circle
                } else if shapeRaw.contains("SQUAR") {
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

        let diff = simple.isEmpty && !pointText.isEmpty ? compactDifferentiated(from: pointText) : simple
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
            engineUsed: engineUsed
        )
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
        if words.count <= 9 {
            return cleaned
        }
        return words.prefix(8).joined(separator: " ") + "…"
    }

    public static func detectDiagramHint(in text: String) -> DiagramPlaceholder? {
        let lower = text.lowercased()
        let drawingCue = lower.contains("draw") || lower.contains("sketch") || lower.contains("leave space")
            || lower.contains("blank ") || lower.contains("box ") || lower.contains("space for")
            || lower.contains("diagram") || lower.contains("chart") || lower.contains("graph")
        guard drawingCue else { return nil }

        let shape: DiagramShape
        if lower.contains("rectangle") || lower.contains("rect ") || lower.contains("chart") || lower.contains("graph") || lower.contains("timeline") {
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
                differentiatedText: compactDifferentiated(from: "Draw: \(diagram.label)"),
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
        let headingWords = Array(words.prefix(7))
        let heading = headingWords
            .map { word -> String in
                guard let first = word.first else { return word }
                return first.uppercased() + word.dropFirst()
            }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:"))

        let takeaway = words.count > 7 ? latestSentence + (latestSentence.hasSuffix(".") ? "" : ".") : ""
        let simple = compactDifferentiated(from: takeaway.isEmpty ? latestSentence : takeaway)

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
        if let range = lower.range(of: "change the heading to ") ?? lower.range(of: "rename heading to ") {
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
