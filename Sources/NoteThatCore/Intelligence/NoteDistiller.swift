import Foundation
import FoundationModels

public struct DistilledNoteResult: Equatable, Sendable {
    public let heading: String
    public let takeaway: String
    public let engineUsed: String
    public let fallbackReason: String?

    public init(
        heading: String,
        takeaway: String,
        engineUsed: String,
        fallbackReason: String? = nil
    ) {
        self.heading = heading
        self.takeaway = takeaway
        self.engineUsed = engineUsed
        self.fallbackReason = fallbackReason
    }
}

/// Multi-tier offline classroom note distiller:
/// - `standard` (8 GB+ Macs): Embedded Qwen 3 4B Instruct (KV-cached Metal worker, ~0.8s, ~2.5 GB RAM)
/// - `highQuality` (16 GB+ Macs): Expanded context + custom local GGUF support (e.g. 7B/8B/12B models)
/// - `light` (Minimal RAM): macOS on-device Apple Foundation Models (0 MB extra app RAM)
public actor NoteDistiller {
    public static func systemPrompt(for faithfulness: NoteFaithfulness) -> String {
        switch faithfulness {
        case .closeToMyWords:
            return """
            You clean up the single most recent point a teacher or student just made so it can appear on the classroom board.

            Stay close to the speaker's own words and phrasing. Do NOT rewrite their point into formal textbook language or substitute fancy synonyms. Just remove filler words ("um", "like", "so basically", "okay guys"), student names, side banter, and "note that", and tidy their actual words into:

            HEADING: <a clean, simple point (4 to 10 words) using the speaker's own key words, in Title Case>
            TAKEAWAY: <one short sentence using the speaker's own words if they gave an extra detail, reason, or example—or NONE if the heading already says the whole point>

            Examples:
            Speech: "So um yeah if you double the radius of a circle, the area doesn't just double, it quadruples because you square the radius."
            HEADING: Doubling the Radius Quadruples the Area
            TAKEAWAY: The area doesn't just double—it quadruples because you square the radius.

            Speech: "Okay Maya great point—make sure you always check your units before plugging numbers into the formula."
            HEADING: Always Check Your Units Before Plugging In Numbers
            TAKEAWAY: NONE

            Speech: "Right, so when water freezes the hydrogen bonds spread out into a lattice, which is why ice floats."
            HEADING: Hydrogen Bonds Spread Out When Water Freezes
            TAKEAWAY: They form a lattice that takes up more space, which is why ice floats.

            Rules:
            - Reuse the speaker's own words, terms, and tone—clean up lightly rather than paraphrasing.
            - Focus ONLY on the single most recent point at the end of the excerpt (or after "note that").
            - Never split a single short sentence into a fragment across HEADING and TAKEAWAY; put the complete short point in HEADING and write TAKEAWAY: NONE.
            - Never add outside facts, textbook definitions, or explanations the speaker did not say.
            - Do not repeat headings already on the board unless a distinct new point was just made.
            - Reply with ONLY the two lines starting with HEADING: and TAKEAWAY: (write NONE for TAKEAWAY if not needed).
            """

        case .conciseSummary:
            return """
            You are a classroom board scribe. Distill ONLY the single most recent substantive point from the excerpt into two crisp lines:
            HEADING: <3 to 7 words in Title Case capturing the core idea>
            TAKEAWAY: <one concise, accurate sentence (10 to 20 words) capturing the key reason or example, or NONE if self-explanatory>

            Rules:
            - Focus strictly on the newest substantive point at the end of the excerpt (or after "note that").
            - Ignore filler words, student names, classroom banter, and "note that" itself.
            - Preserve cause, effect, and direction accurately. Never invent facts not in the excerpt.
            - Do not repeat headings already on the board unless a distinct new point was just made.
            - Reply with ONLY the two lines starting with HEADING: and TAKEAWAY: with no markdown or extra commentary.
            """
        }
    }

    private static func appleInstructions(for faithfulness: NoteFaithfulness) -> String {
        switch faithfulness {
        case .closeToMyWords:
            return """
            Clean up the single most recent point a teacher or student just made for a classroom board.
            Keep the speaker's own words and phrasing—do not rewrite into formal jargon or add outside facts.
            Just remove filler words, student names, banter, and "note that".
            Respond with exactly two plain lines:
            HEADING: a clean 4 to 10 word point using the speaker's own words (Title Case, no trailing period).
            TAKEAWAY: one brief follow-up sentence in the speaker's own words if there is an extra detail, or NONE if the heading already captures the full point.
            """
        case .conciseSummary:
            return """
            Distill ONLY the single most recent substantive point from a classroom discussion.
            Ignore filler words, student names, banter, and "note that". Preserve cause and effect accurately.
            Respond with exactly two plain lines:
            HEADING: a crisp 3 to 7 word Title Case heading with no trailing period.
            TAKEAWAY: one concise, accurate sentence explaining the idea, or NONE if self-explanatory.
            """
        }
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

    public func distill(
        recentTranscript: String,
        highlightedAfterPhrase: String = "",
        existingHeadings: [String] = [],
        lessonTitle: String = ""
    ) async -> DistilledNoteResult {
        let cleanedTranscript = recentTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedHighlight = highlightedAfterPhrase.trimmingCharacters(in: .whitespacesAndNewlines)

        let combinedSource = [cleanedTranscript, cleanedHighlight]
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard !combinedSource.isEmpty else {
            return DistilledNoteResult(
                heading: "New Heading",
                takeaway: "",
                engineUsed: "Empty"
            )
        }

        let userPrompt = buildUserPrompt(
            recentTranscript: cleanedTranscript,
            highlightedAfterPhrase: cleanedHighlight,
            existingHeadings: existingHeadings,
            lessonTitle: lessonTitle,
            maxChars: currentTier.recommendedTranscriptChars
        )

        // Primary path for Standard & High Quality: Crash-isolated Metal Qwen3-4B (or custom GGUF) worker
        if currentTier != .light {
            if let modelURL = effectiveGGUFModelURL(tier: currentTier, customURL: customModelURL) {
                do {
                    if !(await worker.isRunning) {
                        try await worker.start(
                            modelURL: modelURL,
                            contextTokens: currentTier.contextTokens,
                            systemPrompt: Self.systemPrompt(for: currentFaithfulness)
                        )
                    }
                    let raw = try await worker.distill(userPrompt: userPrompt)
                    let parsed = Self.parseStructuredLines(raw)
                    if !parsed.heading.isEmpty {
                        let name = await worker.loadedModelDisplayName ?? "Local LLM"
                        return DistilledNoteResult(
                            heading: parsed.heading,
                            takeaway: parsed.takeaway,
                            engineUsed: name
                        )
                    }
                } catch {
                    // Seamless fallback to Apple Foundation Models if worker failed
                    if let appleResult = await distillWithAppleFoundationModels(userPrompt: userPrompt) {
                        return appleResult
                    }
                    let fb = Self.heuristicFallback(
                        recentTranscript: cleanedTranscript,
                        highlightedAfterPhrase: cleanedHighlight
                    )
                    return DistilledNoteResult(
                        heading: fb.heading,
                        takeaway: fb.takeaway,
                        engineUsed: "Fallback",
                        fallbackReason: error.localizedDescription
                    )
                }
            }
        }

        // Light tier (or fallback): Apple Foundation Models (on-device, 0 MB extra RAM)
        if let appleResult = await distillWithAppleFoundationModels(userPrompt: userPrompt) {
            return appleResult
        }

        return Self.heuristicFallback(
            recentTranscript: cleanedTranscript,
            highlightedAfterPhrase: cleanedHighlight
        )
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

    private func distillWithAppleFoundationModels(userPrompt: String) async -> DistilledNoteResult? {
        guard appleModel.isAvailable else { return nil }
        let session = prewarmedAppleSession ?? LanguageModelSession(
            model: appleModel,
            instructions: Self.appleInstructions(for: currentFaithfulness)
        )
        prewarmedAppleSession = nil

        let options = GenerationOptions(
            temperature: 0.0,
            maximumResponseTokens: 85
        )
        let prompt = """
        \(userPrompt)

        Write two plain lines starting with HEADING: and TAKEAWAY:
        """
        defer {
            Task { [weak self] in
                await self?.prewarmAppleSession()
            }
        }

        guard let response = try? await session.respond(to: prompt, options: options) else {
            return nil
        }

        let parsed = Self.parseStructuredLines(response.content)
        guard !parsed.heading.isEmpty else { return nil }
        return DistilledNoteResult(
            heading: parsed.heading,
            takeaway: parsed.takeaway,
            engineUsed: "Apple Foundation Models"
        )
    }

    private func buildUserPrompt(
        recentTranscript: String,
        highlightedAfterPhrase: String,
        existingHeadings: [String],
        lessonTitle: String,
        maxChars: Int
    ) -> String {
        var parts: [String] = []
        let trimmedTitle = lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty && !trimmedTitle.hasPrefix("Lesson Notes") {
            parts.append("Lesson: \(trimmedTitle)")
        }
        if !existingHeadings.isEmpty {
            let recent = existingHeadings.suffix(6).joined(separator: "; ")
            parts.append("Already on board (do not repeat): \(recent)")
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

    public static func parseStructuredLines(_ raw: String) -> (heading: String, takeaway: String) {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { !$0.hasPrefix("<") || !$0.hasSuffix(">") }

        var heading = ""
        var takeaway = ""

        for line in lines {
            let cleaned = line.replacingOccurrences(of: "**", with: "")
            let lower = cleaned.lowercased()
            if lower.hasPrefix("heading:") {
                heading = sanitizeHeading(String(cleaned.dropFirst("heading:".count)))
            } else if lower.hasPrefix("takeaway:") {
                takeaway = sanitizeTakeaway(String(cleaned.dropFirst("takeaway:".count)))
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
            of: #"^(takeaway|summary|detail)\s*:\s*"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = cleaned.lowercased().trimmingCharacters(in: .punctuationCharacters)
        if normalized.isEmpty || normalized == "none" || normalized == "n/a" || normalized == "na" {
            return ""
        }
        return cleaned
    }

    public static func heuristicFallback(
        recentTranscript: String,
        highlightedAfterPhrase: String
    ) -> DistilledNoteResult {
        let source = !highlightedAfterPhrase.isEmpty ? highlightedAfterPhrase : recentTranscript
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

        return DistilledNoteResult(
            heading: heading.isEmpty ? "Classroom Point" : heading,
            takeaway: takeaway,
            engineUsed: "Fallback"
        )
    }
}
