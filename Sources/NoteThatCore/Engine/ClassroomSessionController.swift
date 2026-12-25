import AppKit
import CoreAudio
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Shared @MainActor session controller driving both the Projector Board window and the Control Centre presenter deck.
@MainActor
@Observable
public final class ClassroomSessionController {
    private enum PrefKey {
        static let theme = "notethat.theme"
        static let boardFont = "notethat.boardFont"
        static let layoutStyle = "notethat.layoutStyle"
        static let headingGroupingMode = "notethat.headingGroupingMode"
        static let contextCapacityPreset = "notethat.contextCapacityPreset"
        static let showContextMeter = "notethat.showContextMeter"
        static let showTakeaways = "notethat.showTakeaways"
        static let showNumbers = "notethat.showNumbers"
        static let showDifferentiatedNote = "notethat.showDifferentiatedNote"
        static let textScale = "notethat.textScale"
        static let wakePhrase = "notethat.wakePhrase"
        static let scrubPhrase = "notethat.scrubPhrase"
        static let editPhrase = "notethat.editPhrase"
        static let drawPhrase = "notethat.drawPhrase"
        static let newTopicPhrase = "notethat.newTopicPhrase"
        static let vocabPhrase = "notethat.vocabPhrase"
        static let contextWindow = "notethat.contextWindow"
        static let qualityTier = "notethat.qualityTier"
        static let faithfulness = "notethat.faithfulness"
        static let playCaptureChime = "notethat.playCaptureChime"
        static let customModelPath = "notethat.customModelPath"
        static let autoSaveNotes = "notethat.autoSaveNotes"
        static let autoSaveFolderPath = "notethat.autoSaveFolderPath"
    }

    private struct LastAddedTarget: Sendable {
        let sectionID: UUID
        let pointID: UUID?
        let createdNewSection: Bool
    }

    private struct BoardSnapshot: Sendable {
        let notes: [ClassroomNote]
        let newestSectionID: UUID?
        let newestPointID: UUID?
        let lastAddedTarget: LastAddedTarget?
    }

    // MARK: - Board Content (projected to students)
    public var lessonTitle: String {
        didSet {
            scheduleContextHintsRefresh()
            scheduleAutoSaveNotes()
        }
    }
    public var notes: [ClassroomNote] = []
    public var newestSectionID: UUID?
    public var newestPointID: UUID?
    public var newestNoteID: UUID? {
        get { newestSectionID }
        set { newestSectionID = newValue }
    }
    public let sessionStartedAt = Date()

    // MARK: - Display & Grouping Preferences (persisted in UserDefaults)
    public var theme: BoardTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: PrefKey.theme) }
    }
    public var boardFont: BoardFontStyle {
        didSet {
            UserDefaults.standard.set(boardFont.rawValue, forKey: PrefKey.boardFont)
            scheduleAutoSaveNotes()
        }
    }
    public var layoutStyle: NoteLayoutStyle {
        didSet {
            UserDefaults.standard.set(layoutStyle.rawValue, forKey: PrefKey.layoutStyle)
            scheduleAutoSaveNotes()
        }
    }
    public var headingGroupingMode: HeadingGroupingMode {
        didSet { UserDefaults.standard.set(headingGroupingMode.rawValue, forKey: PrefKey.headingGroupingMode) }
    }
    public var contextCapacityPreset: ContextCapacityPreset {
        didSet { UserDefaults.standard.set(contextCapacityPreset.rawValue, forKey: PrefKey.contextCapacityPreset) }
    }
    public var showContextMeter: Bool {
        didSet { UserDefaults.standard.set(showContextMeter, forKey: PrefKey.showContextMeter) }
    }
    public var showTakeaways: Bool {
        didSet {
            UserDefaults.standard.set(showTakeaways, forKey: PrefKey.showTakeaways)
            scheduleAutoSaveNotes()
        }
    }
    public var showNumbers: Bool {
        didSet {
            UserDefaults.standard.set(showNumbers, forKey: PrefKey.showNumbers)
            scheduleAutoSaveNotes()
        }
    }
    public var showDifferentiatedNote: Bool {
        didSet {
            UserDefaults.standard.set(showDifferentiatedNote, forKey: PrefKey.showDifferentiatedNote)
        }
    }
    public var textScale: CGFloat {
        didSet { UserDefaults.standard.set(Double(textScale), forKey: PrefKey.textScale) }
    }
    public var playCaptureChime: Bool {
        didSet { UserDefaults.standard.set(playCaptureChime, forKey: PrefKey.playCaptureChime) }
    }

    // MARK: - Listening, Transcript, Context Metrics & Updater State
    public var listeningState: ListeningState = .loadingEngine
    public var isProcessingNote: Bool = false
    public var isProcessingEdit: Bool = false
    public var audioLevel: Float = 0
    public var voiceMode: VoiceInteractionMode = .normal
    public var liveEditInstructionDraft: String = ""
    public var livePendingCommandDraft: String = ""
    public var pendingForceNewHeading: Bool = false
    public var pendingVocabCapture: Bool = false
    /// Full session transcript retained in RAM until the user clears it or quits.
    public var liveTranscriptEntries: [LiveTranscriptEntry] = []
    public var liveInProgressText: String = ""
    public var intelligenceStatus: IntelligenceEngineStatus = .fallbackOnly("Preparing…")
    public var contextMetrics: ContextUsageMetrics = ContextUsageMetrics()
    public var statusNotice: String?
    public var lastAutoSavedNotesURL: URL?
    public let updater = AppUpdater()
    public let modelManager = LocalModelManager()

    // MARK: - Review Mode & Presenter UI Coordination
    public var isReviewMode: Bool = false
    public var reviewIndex: Int = 0
    public var isReviewAnswerRevealed: Bool = false
    public var isPointerInBoardPreview: Bool = false
    public var showControlsOverview: Bool = false
    public var showDiagramSheet: Bool = false
    public var showVocabSheet: Bool = false

    // MARK: - Classroom Settings (persisted)
    public var wakePhrase: String {
        didSet {
            UserDefaults.standard.set(wakePhrase, forKey: PrefKey.wakePhrase)
            syncCommandDetector()
        }
    }
    public var scrubPhrase: String {
        didSet {
            UserDefaults.standard.set(scrubPhrase, forKey: PrefKey.scrubPhrase)
            syncCommandDetector()
        }
    }
    public var editPhrase: String {
        didSet {
            UserDefaults.standard.set(editPhrase, forKey: PrefKey.editPhrase)
            syncCommandDetector()
        }
    }
    public var drawPhrase: String {
        didSet {
            UserDefaults.standard.set(drawPhrase, forKey: PrefKey.drawPhrase)
            syncCommandDetector()
        }
    }
    public var newTopicPhrase: String {
        didSet {
            UserDefaults.standard.set(newTopicPhrase, forKey: PrefKey.newTopicPhrase)
            syncCommandDetector()
        }
    }
    public var vocabPhrase: String {
        didSet {
            UserDefaults.standard.set(vocabPhrase, forKey: PrefKey.vocabPhrase)
            syncCommandDetector()
        }
    }
    public var contextWindowSeconds: Double {
        didSet {
            UserDefaults.standard.set(contextWindowSeconds, forKey: PrefKey.contextWindow)
            transcriptBuffer.retentionSeconds = max(120, contextWindowSeconds + 60)
            refreshEstimatedContextMetrics()
        }
    }
    public var qualityTier: LLMQualityTier {
        didSet { UserDefaults.standard.set(qualityTier.rawValue, forKey: PrefKey.qualityTier) }
    }
    public var faithfulness: NoteFaithfulness {
        didSet { UserDefaults.standard.set(faithfulness.rawValue, forKey: PrefKey.faithfulness) }
    }
    public var customModelURL: URL? {
        didSet { UserDefaults.standard.set(customModelURL?.path, forKey: PrefKey.customModelPath) }
    }
    public var autoSaveNotes: Bool {
        didSet {
            UserDefaults.standard.set(autoSaveNotes, forKey: PrefKey.autoSaveNotes)
            if autoSaveNotes && !notes.isEmpty {
                scheduleAutoSaveNotes()
            }
        }
    }
    public var autoSaveFolderURL: URL {
        didSet { UserDefaults.standard.set(autoSaveFolderURL.path, forKey: PrefKey.autoSaveFolderPath) }
    }

    public var availableMicrophones: [AudioInputDevice] = []
    public var selectedMicrophoneID: AudioDeviceID?

    // MARK: - Undo & Session State
    private struct PendingVoiceCommand: Sendable {
        let command: VoiceCommandType
        let earlierContext: String
        let pastSinceLastCapture: String
        var beforeTextInTriggerUtterance: String
        var futureFinalizedUtterances: [String]
        var futureLiveText: String
        var isSameUtterance: Bool
        let triggerTimestamp: Date
        let fullTriggerUtterance: String

        var combinedPastText: String {
            let pastBuf = pastSinceLastCapture.trimmingCharacters(in: .whitespacesAndNewlines)
            let before = beforeTextInTriggerUtterance.trimmingCharacters(in: .whitespacesAndNewlines)
            if before.isEmpty { return pastBuf }
            if pastBuf.isEmpty { return before }
            if pastBuf.localizedCaseInsensitiveContains(before) { return pastBuf }
            return "\(pastBuf) \(before)"
        }

        var combinedFutureText: String {
            (futureFinalizedUtterances + [futureLiveText])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }

        var hasPastContext: Bool {
            let minLen: Int = (command == .newTopic) ? 12 : 4
            return combinedPastText.count >= minLen
        }
    }

    private var undoStack: [BoardSnapshot] = []
    private let maxUndoDepth = 30
    private var lastAddedTarget: LastAddedTarget?
    private var hasUnsavedNotesChanges = false
    private var hasUnsavedTranscriptChanges = false

    // MARK: - Private Pipeline Components
    private let speechEngine = LiveSpeechEngine()
    private let transcriptBuffer = RollingTranscriptBuffer(retentionSeconds: 600)
    private let commandDetector = VoiceCommandDetector()
    private let noteDistiller = NoteDistiller()

    private var currentUtteranceConsumedOccurrence: Int = 0
    private var editBufferUtterances: [String] = []
    private var pendingTrailingEditCandidate: String = ""
    private var currentEditIsSameUtterance: Bool = false
    private var pendingCommand: PendingVoiceCommand?
    private var lastExactSystemTokens: Int = 420
    private var lastMaxContextTokens: Int = 8192

    private var levelPollingTask: Task<Void, Never>?
    private var volatileTriggerTask: Task<Void, Never>?
    private var editCommitTask: Task<Void, Never>?
    private var commandCommitTask: Task<Void, Never>?
    private var contextRefreshTask: Task<Void, Never>?
    private var autoSaveTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var didBootstrap = false

    public init() {
        BundledFontRegistry.registerAll()

        let ud = UserDefaults.standard
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        self.lessonTitle = "\(formatter.string(from: Date())) - Lesson Notes"

        self.theme = BoardTheme(rawValue: ud.string(forKey: PrefKey.theme) ?? "") ?? .whiteboard
        self.boardFont = BoardFontStyle(rawValue: ud.string(forKey: PrefKey.boardFont) ?? "") ?? .serif
        self.layoutStyle = NoteLayoutStyle(rawValue: ud.string(forKey: PrefKey.layoutStyle) ?? "") ?? .cornell
        self.headingGroupingMode = HeadingGroupingMode(rawValue: ud.string(forKey: PrefKey.headingGroupingMode) ?? "") ?? .auto
        self.contextCapacityPreset = ContextCapacityPreset(rawValue: ud.string(forKey: PrefKey.contextCapacityPreset) ?? "") ?? .auto
        self.showContextMeter = ud.object(forKey: PrefKey.showContextMeter) as? Bool ?? false
        self.showTakeaways = ud.object(forKey: PrefKey.showTakeaways) as? Bool ?? true
        self.showNumbers = ud.object(forKey: PrefKey.showNumbers) as? Bool ?? true
        self.showDifferentiatedNote = ud.object(forKey: PrefKey.showDifferentiatedNote) as? Bool ?? true
        let savedScale = ud.double(forKey: PrefKey.textScale)
        self.textScale = savedScale > 0 ? CGFloat(min(1.6, max(0.75, savedScale))) : 1.0
        self.playCaptureChime = ud.object(forKey: PrefKey.playCaptureChime) as? Bool ?? false

        let savedWake = ud.string(forKey: PrefKey.wakePhrase) ?? "note that"
        let savedScrub = ud.string(forKey: PrefKey.scrubPhrase) ?? "scrub that"
        let savedEdit = ud.string(forKey: PrefKey.editPhrase) ?? "let's change that"
        let savedDraw = ud.string(forKey: PrefKey.drawPhrase) ?? "draw that"
        let savedTopic = ud.string(forKey: PrefKey.newTopicPhrase) ?? "new topic"
        let savedVocab = ud.string(forKey: PrefKey.vocabPhrase) ?? "vocab"
        self.wakePhrase = savedWake
        self.scrubPhrase = savedScrub
        self.editPhrase = savedEdit
        self.drawPhrase = savedDraw
        self.newTopicPhrase = savedTopic
        self.vocabPhrase = savedVocab

        let savedWindow = ud.double(forKey: PrefKey.contextWindow)
        self.contextWindowSeconds = savedWindow > 0 ? min(1800, max(30, savedWindow)) : 300
        self.faithfulness = NoteFaithfulness(rawValue: ud.string(forKey: PrefKey.faithfulness) ?? "")
            ?? .conciseSummary

        let resolvedCustomURL: URL?
        if let savedCustomPath = ud.string(forKey: PrefKey.customModelPath),
           FileManager.default.fileExists(atPath: savedCustomPath) {
            resolvedCustomURL = URL(fileURLWithPath: savedCustomPath)
        } else {
            resolvedCustomURL = nil
        }
        self.customModelURL = resolvedCustomURL

        let hasLocalModel = (resolvedCustomURL != nil) || (LocalLLMWorker.locateInstalledModelURL() != nil)
        self.qualityTier = LLMQualityTier.fromStoredValue(ud.string(forKey: PrefKey.qualityTier))
            ?? LLMQualityTier.recommendedForCurrentMac(hasLocalModel: hasLocalModel)

        self.autoSaveNotes = ud.object(forKey: PrefKey.autoSaveNotes) as? Bool ?? true
        if let savedFolder = ud.string(forKey: PrefKey.autoSaveFolderPath), !savedFolder.isEmpty {
            self.autoSaveFolderURL = URL(fileURLWithPath: savedFolder, isDirectory: true)
        } else {
            self.autoSaveFolderURL = NoteExporter.defaultSaveFolderURL()
        }

        commandDetector.updatePhrases(
            note: savedWake,
            scrub: savedScrub,
            edit: savedEdit,
            draw: savedDraw,
            newTopic: savedTopic,
            vocab: savedVocab
        )
        transcriptBuffer.retentionSeconds = max(120, self.contextWindowSeconds + 60)
        self.lastMaxContextTokens = self.contextCapacityPreset.resolvedTokens(for: self.effectiveLLMTier)
        self.contextMetrics = ContextUsageMetrics(
            systemTokens: self.lastExactSystemTokens,
            maxContextTokens: self.lastMaxContextTokens,
            isExactFromModel: false
        )
        modelManager.onModelAvailabilityChanged = { [weak self] installed in
            guard let self else { return }
            if installed {
                if self.qualityTier == .light {
                    self.qualityTier = .standard
                }
                self.reloadLLMConfiguration()
                self.showNotice("Qwen 3 4B ready")
            } else {
                if self.qualityTier != .light && self.customModelURL == nil {
                    self.qualityTier = .light
                }
                self.reloadLLMConfiguration()
            }
        }
        refreshMicrophones()
    }

    public var canUndo: Bool {
        !undoStack.isEmpty
    }

    public var isListeningForEdit: Bool {
        if case .listeningForEdit = voiceMode { return true }
        return false
    }

    public var isCollectingVoiceCommand: Bool {
        if case .collectingCommand = voiceMode { return true }
        return false
    }

    public var activeCollectingCommand: VoiceCommandType? {
        if case .collectingCommand(let command, _, _) = voiceMode { return command }
        return nil
    }

    public var isAnyProcessingActive: Bool {
        isProcessingNote || isProcessingEdit
    }

    public var hasAnyLocalGGUFModel: Bool {
        if let customModelURL, FileManager.default.fileExists(atPath: customModelURL.path) {
            return true
        }
        return modelManager.isInstalled
    }

    public var effectiveLLMTier: LLMQualityTier {
        if qualityTier == .light || !hasAnyLocalGGUFModel {
            return .light
        }
        return qualityTier
    }

    public var resolvedContextCapacityTokens: Int {
        if effectiveLLMTier == .light || intelligenceStatus == .appleFoundationModelsReady {
            return 4096
        }
        return contextCapacityPreset.resolvedTokens(for: effectiveLLMTier)
    }

    public var customModelDisplayName: String? {
        customModelURL?.lastPathComponent
    }

    public var autoSaveFolderDisplayName: String {
        let home = NSHomeDirectory()
        if autoSaveFolderURL.path.hasPrefix(home) {
            return "~" + autoSaveFolderURL.path.dropFirst(home.count)
        }
        return autoSaveFolderURL.path
    }

    public var currentReviewSection: ClassroomNote? {
        guard !notes.isEmpty else { return nil }
        let safeIdx = min(max(0, reviewIndex), notes.count - 1)
        return notes[safeIdx]
    }

    // MARK: - Lifecycle

    public func bootstrapIfNeeded() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        await bootstrap()
    }

    public func bootstrap() async {
        listeningState = .loadingEngine
        refreshMicrophones()
        modelManager.refreshInstalledStatus()

        let resolvedCtx = contextCapacityPreset.resolvedTokens(for: effectiveLLMTier)
        async let speechLocale = LiveSpeechEngine.ensureLocaleReady()
        async let llmStatus = noteDistiller.configure(
            tier: qualityTier,
            faithfulness: faithfulness,
            contextTokens: resolvedCtx,
            customModelURL: customModelURL
        )

        let resolvedLocale = await speechLocale
        intelligenceStatus = await llmStatus
        let snap = await noteDistiller.currentContextMetricsSnapshot()
        lastExactSystemTokens = snap.systemTokens
        lastMaxContextTokens = snap.maxContextTokens
        refreshEstimatedContextMetrics()

        if resolvedLocale == nil {
            listeningState = .error("On-device English speech recognition is not available on this Mac.")
        } else {
            listeningState = .ready
        }

        // Silent non-blocking update check on startup
        if updater.autoCheckForUpdates {
            Task { [weak self] in
                guard let self else { return }
                await self.updater.checkForUpdates(silent: true)
            }
        }
    }

    public func handleApplicationShouldTerminate() -> NSApplication.TerminateReply {
        autoSaveTask?.cancel()
        if autoSaveNotes && !notes.isEmpty {
            autoSaveCurrentNotesNow()
        }

        let pendingLive = liveInProgressText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pendingLive.isEmpty {
            appendLiveTranscriptEntry(pendingLive, at: Date(), triggeredNote: false, commandKind: nil)
            liveInProgressText = ""
        }

        let needsNotesPrompt = !autoSaveNotes && hasUnsavedNotesChanges && !notes.isEmpty
        let needsTranscriptPrompt = hasUnsavedTranscriptChanges && !liveTranscriptEntries.isEmpty

        if needsNotesPrompt && needsTranscriptPrompt {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "Save notes and transcript before quitting?"
            alert.informativeText = "Auto-save is off. Save to \(autoSaveFolderDisplayName) before quitting?"
            alert.addButton(withTitle: "Save Notes & Quit")
            alert.addButton(withTitle: "Save Both & Quit")
            alert.addButton(withTitle: "Discard & Quit")
            alert.addButton(withTitle: "Cancel")

            switch alert.runModal() {
            case .alertFirstButtonReturn:
                autoSaveCurrentNotesNow()
                clearLiveTranscript()
                shutdown()
                return .terminateNow
            case .alertSecondButtonReturn:
                autoSaveCurrentNotesNow()
                _ = NoteExporter.saveTranscriptFile(
                    to: autoSaveFolderURL,
                    lessonTitle: lessonTitle,
                    sessionDate: sessionStartedAt,
                    entries: liveTranscriptEntries
                )
                hasUnsavedTranscriptChanges = false
                shutdown()
                return .terminateNow
            case .alertThirdButtonReturn:
                clearLiveTranscript()
                shutdown()
                return .terminateNow
            default:
                return .terminateCancel
            }
        }

        if needsNotesPrompt {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "Save notes before quitting?"
            let formatLabel = layoutStyle == .cornell ? "Cornell notes" : "notes"
            alert.informativeText = "Auto-save is off. Save your \(formatLabel) to \(autoSaveFolderDisplayName)?"
            alert.addButton(withTitle: "Save Notes & Quit")
            alert.addButton(withTitle: "Discard & Quit")
            alert.addButton(withTitle: "Cancel")

            switch alert.runModal() {
            case .alertFirstButtonReturn:
                autoSaveCurrentNotesNow()
                shutdown()
                return .terminateNow
            case .alertSecondButtonReturn:
                shutdown()
                return .terminateNow
            default:
                return .terminateCancel
            }
        }

        if needsTranscriptPrompt {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "Save session transcript before quitting?"
            if autoSaveNotes && !notes.isEmpty {
                let formatLabel = layoutStyle == .cornell ? "Cornell notes" : "notes"
                alert.informativeText = "Your \(formatLabel) have been saved to \(autoSaveFolderDisplayName). Would you also like to save this session's transcript?"
            } else {
                alert.informativeText = "Would you like to save this session's transcript to \(autoSaveFolderDisplayName), or discard it?"
            }
            alert.addButton(withTitle: "Discard & Quit")
            alert.addButton(withTitle: "Save Transcript & Quit")
            alert.addButton(withTitle: "Cancel")

            switch alert.runModal() {
            case .alertFirstButtonReturn:
                clearLiveTranscript()
                shutdown()
                return .terminateNow
            case .alertSecondButtonReturn:
                _ = NoteExporter.saveTranscriptFile(
                    to: autoSaveFolderURL,
                    lessonTitle: lessonTitle,
                    sessionDate: sessionStartedAt,
                    entries: liveTranscriptEntries
                )
                hasUnsavedTranscriptChanges = false
                shutdown()
                return .terminateNow
            default:
                return .terminateCancel
            }
        }

        shutdown()
        return .terminateNow
    }

    public func shutdown() {
        volatileTriggerTask?.cancel()
        editCommitTask?.cancel()
        commandCommitTask?.cancel()
        levelPollingTask?.cancel()
        contextRefreshTask?.cancel()
        autoSaveTask?.cancel()
        modelManager.cancelDownload()
        let speech = speechEngine
        let distiller = noteDistiller
        Task.detached {
            await speech.stop()
            await distiller.shutdown()
        }
    }

    // MARK: - Native Full Screen Helpers

    public func toggleControlCentreFullScreen() {
        toggleWindowFullScreen(titleContains: "Control Centre")
    }

    public func toggleProjectorBoardFullScreen() {
        toggleWindowFullScreen(titleContains: "— Board")
    }

    private func toggleWindowFullScreen(titleContains fragment: String) {
        if let window = NSApp.windows.first(where: { $0.title.contains(fragment) }) {
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.collectionBehavior.remove(.fullScreenAuxiliary)
            window.collectionBehavior.remove(.fullScreenNone)
            window.toggleFullScreen(nil)
        }
    }

    // MARK: - Settings & Context Capacity Actions

    public func setQualityTier(_ newTier: LLMQualityTier) {
        guard newTier != qualityTier else { return }
        qualityTier = newTier
        reloadLLMConfiguration()
    }

    public func setContextCapacityPreset(_ preset: ContextCapacityPreset) {
        guard preset != contextCapacityPreset else { return }
        contextCapacityPreset = preset
        lastMaxContextTokens = preset.resolvedTokens(for: effectiveLLMTier)
        refreshEstimatedContextMetrics()
        reloadLLMConfiguration()
    }

    public func setFaithfulness(_ newFaithfulness: NoteFaithfulness) {
        guard newFaithfulness != faithfulness else { return }
        faithfulness = newFaithfulness
        reloadLLMConfiguration()
    }

    public func chooseCustomModelPanel() {
        let panel = NSOpenPanel()
        panel.title = "Choose Local GGUF Language Model"
        panel.allowedContentTypes = [UTType(filenameExtension: "gguf") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        customModelURL = url
        qualityTier = .highQuality
        reloadLLMConfiguration()
    }

    public func clearCustomModel() {
        customModelURL = nil
        reloadLLMConfiguration()
    }

    public func deleteDownloadedLocalModel() async {
        await noteDistiller.shutdown()
        modelManager.deleteDownloadedModel()
        showNotice("Removed local Qwen 3 4B model")
    }

    public func chooseAutoSaveFolderPanel() {
        let panel = NSOpenPanel()
        panel.title = "Choose Folder for Saved Notes"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = autoSaveFolderURL

        guard panel.runModal() == .OK, let url = panel.url else { return }
        autoSaveFolderURL = url
        if !notes.isEmpty {
            autoSaveCurrentNotesNow()
        }
        showNotice("Save folder updated")
    }

    public func revealSavedNotesFolder() {
        try? FileManager.default.createDirectory(at: autoSaveFolderURL, withIntermediateDirectories: true)
        if let lastURL = lastAutoSavedNotesURL, FileManager.default.fileExists(atPath: lastURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([lastURL])
        } else {
            NSWorkspace.shared.open(autoSaveFolderURL)
        }
    }

    private func reloadLLMConfiguration() {
        let targetCtx = contextCapacityPreset.resolvedTokens(for: effectiveLLMTier)
        showNotice("Updating model (\(targetCtx / 1024)K ctx)…")
        Task {
            let status = await noteDistiller.configure(
                tier: qualityTier,
                faithfulness: faithfulness,
                contextTokens: targetCtx,
                customModelURL: customModelURL
            )
            intelligenceStatus = status
            let snap = await noteDistiller.currentContextMetricsSnapshot()
            lastExactSystemTokens = snap.systemTokens
            lastMaxContextTokens = snap.maxContextTokens
            refreshEstimatedContextMetrics()
            showNotice("\(status.shortLabel) · \(snap.maxContextTokens / 1024)K")
        }
    }

    private func estimateBoardTokens() -> Int {
        let chars = notes.reduce(0) { total, sec in
            let pts = sec.points.reduce(0) { $0 + $1.text.count + ($1.diagram?.label.count ?? 0) + 12 }
            return total + sec.heading.count + pts + 16
        }
        return Int(Double(chars) / 3.6)
    }

    private func refreshEstimatedContextMetrics() {
        let boardTok = estimateBoardTokens()
        let bufferedChars = transcriptBuffer.totalBufferedCharacterCount
        let maxTranscriptChars = contextCapacityPreset.recommendedTranscriptChars(for: effectiveLLMTier)
        let activeChars = min(bufferedChars, maxTranscriptChars)
        let transcriptTok = Int(Double(activeChars) / 3.6)
        contextMetrics = ContextUsageMetrics(
            systemTokens: lastExactSystemTokens,
            boardTokens: boardTok,
            transcriptTokens: transcriptTok,
            generatedTokens: contextMetrics.generatedTokens,
            maxContextTokens: max(512, lastMaxContextTokens),
            isExactFromModel: false
        )
    }

    private func applyTelemetry(_ telemetry: TokenTelemetry?) {
        guard let telemetry else {
            refreshEstimatedContextMetrics()
            return
        }
        lastExactSystemTokens = telemetry.systemTokens
        lastMaxContextTokens = telemetry.maxContextTokens
        let estBoard = min(telemetry.userTokens, estimateBoardTokens())
        let transcriptTok = max(0, telemetry.userTokens - estBoard)
        contextMetrics = ContextUsageMetrics(
            systemTokens: telemetry.systemTokens,
            boardTokens: estBoard,
            transcriptTokens: transcriptTok,
            generatedTokens: telemetry.generatedTokens,
            maxContextTokens: telemetry.maxContextTokens,
            isExactFromModel: telemetry.isExact
        )
    }

    public func refreshMicrophones() {
        availableMicrophones = AudioDeviceManager.availableInputDevices()
        if let current = selectedMicrophoneID,
           availableMicrophones.contains(where: { $0.id == current }) {
            return
        }
        selectedMicrophoneID = AudioDeviceManager.defaultInputDeviceID() ?? availableMicrophones.first?.id
    }

    public func selectMicrophone(_ deviceID: AudioDeviceID?) {
        selectedMicrophoneID = deviceID
        if listeningState.isActivelyListening {
            Task {
                await stopListeningAsync(clearRollingBuffer: false, targetState: .paused)
                await startSession()
            }
        }
    }

    private func syncCommandDetector() {
        commandDetector.updatePhrases(
            note: wakePhrase,
            scrub: scrubPhrase,
            edit: editPhrase,
            draw: drawPhrase,
            newTopic: newTopicPhrase,
            vocab: vocabPhrase
        )
        scheduleContextHintsRefresh()
    }

    // MARK: - Separate Session & Mic Controls

    public func toggleSession() {
        if listeningState.isSessionActive {
            stopSession()
        } else {
            Task { await startSession() }
        }
    }

    public func startSession() async {
        guard listeningState != .loadingEngine else { return }

        let granted = await LiveSpeechEngine.requestMicrophonePermission()
        guard granted else {
            listeningState = .permissionDenied
            return
        }

        do {
            try await speechEngine.start(
                deviceID: selectedMicrophoneID,
                contextualStrings: currentContextualHints(),
                onUpdate: { [weak self] update in
                    Task { @MainActor [weak self] in
                        self?.handleSpeechUpdate(update)
                    }
                },
                onError: { [weak self] message in
                    Task { @MainActor [weak self] in
                        guard let self, self.listeningState.isActivelyListening else { return }
                        await self.stopListeningAsync(clearRollingBuffer: false, targetState: .error(message))
                    }
                }
            )
            currentUtteranceConsumedOccurrence = 0
            listeningState = .listening
            startLevelPolling()
            showNotice("Session live")
        } catch {
            listeningState = .error(error.localizedDescription)
        }
    }

    public func stopSession() {
        Task {
            await stopListeningAsync(clearRollingBuffer: true, targetState: .ready)
            showNotice("Session stopped")
        }
    }

    public func pauseMic() {
        guard listeningState == .listening else { return }
        Task {
            await stopListeningAsync(clearRollingBuffer: false, targetState: .paused)
            showNotice("Mic paused")
        }
    }

    public func resumeMic() async {
        guard listeningState == .paused else {
            if !listeningState.isSessionActive {
                await startSession()
            }
            return
        }
        await startSession()
    }

    public func toggleMicPause() {
        switch listeningState {
        case .listening:
            pauseMic()
        case .paused:
            Task { await resumeMic() }
        case .ready, .permissionDenied, .error:
            Task { await startSession() }
        case .loadingEngine:
            break
        }
    }

    public func toggleListening() { toggleMicPause() }
    public func startListening() async { await startSession() }
    public func stopListening() { stopSession() }

    private func stopListeningAsync(clearRollingBuffer: Bool, targetState: ListeningState) async {
        volatileTriggerTask?.cancel()
        volatileTriggerTask = nil
        editCommitTask?.cancel()
        editCommitTask = nil
        commandCommitTask?.cancel()
        commandCommitTask = nil
        levelPollingTask?.cancel()
        levelPollingTask = nil
        audioLevel = 0
        currentUtteranceConsumedOccurrence = 0

        if isListeningForEdit || isCollectingVoiceCommand {
            voiceMode = .normal
            liveEditInstructionDraft = ""
            livePendingCommandDraft = ""
            editBufferUtterances.removeAll()
            pendingTrailingEditCandidate = ""
            currentEditIsSameUtterance = false
            pendingCommand = nil
        }

        let trailing = liveInProgressText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trailing.isEmpty {
            if !clearRollingBuffer {
                transcriptBuffer.append(trailing, at: Date())
            }
            appendLiveTranscriptEntry(trailing, at: Date(), triggeredNote: false, commandKind: nil)
            liveInProgressText = ""
        }

        await speechEngine.stop()
        if clearRollingBuffer {
            transcriptBuffer.clear()
            pendingForceNewHeading = false
            pendingVocabCapture = false
        }
        refreshEstimatedContextMetrics()

        if case .error = listeningState, case .ready = targetState {
            return
        }
        if listeningState != .loadingEngine {
            listeningState = targetState
        }
    }

    private func startLevelPolling() {
        levelPollingTask?.cancel()
        levelPollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                guard let self, !Task.isCancelled, self.listeningState.isActivelyListening else { break }
                self.audioLevel = self.speechEngine.currentAudioLevel
            }
        }
    }

    public func clearLiveTranscript() {
        transcriptBuffer.clear()
        liveTranscriptEntries.removeAll()
        liveInProgressText = ""
        hasUnsavedTranscriptChanges = false
        refreshEstimatedContextMetrics()
    }

    // MARK: - Display Cycling & Direct Actions

    public func cycleTheme() {
        let all = BoardTheme.allCases
        guard let idx = all.firstIndex(of: theme) else { return }
        theme = all[(idx + 1) % all.count]
        showNotice("Theme: \(theme.rawValue)")
    }

    public func cycleFont() {
        let all = BoardFontStyle.allCases
        guard let idx = all.firstIndex(of: boardFont) else { return }
        boardFont = all[(idx + 1) % all.count]
        showNotice("Font: \(boardFont.rawValue)")
    }

    public func toggleShowTakeaways() {
        withAnimation(.easeInOut(duration: 0.16)) {
            showTakeaways.toggle()
        }
        showNotice(showTakeaways ? "Showing notes" : "Headings only")
    }

    // MARK: - Manual Capture, New Topic, Scrub & Voice Edit

    public func triggerManualCapture() {
        Task {
            if isListeningForEdit {
                await commitVoiceEditInstruction()
                return
            }
            if isCollectingVoiceCommand {
                await commitPendingCommand()
                return
            }

            let liveTail = liveInProgressText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !liveTail.isEmpty {
                transcriptBuffer.append(liveTail, at: Date())
                appendLiveTranscriptEntry(liveTail, at: Date(), triggeredNote: true, commandKind: .note)
                liveInProgressText = ""
            }

            let split = transcriptBuffer.splitContext(windowSeconds: contextWindowSeconds)
            if split.sinceLastCapture.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && split.earlierContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                addManualBlankNote()
                return
            }

            await captureAndDistill(
                earlierContext: split.earlierContext,
                recentTranscript: split.sinceLastCapture,
                highlightedAfterPhrase: "",
                forceNewHeading: pendingForceNewHeading
            )
        }
    }

    public func startNewTopicManual() {
        Task {
            let liveTail = liveInProgressText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !liveTail.isEmpty {
                transcriptBuffer.append(liveTail, at: Date())
                liveInProgressText = ""
            }

            let split = transcriptBuffer.splitContext(windowSeconds: contextWindowSeconds)
            let fresh = split.sinceLastCapture.trimmingCharacters(in: .whitespacesAndNewlines)
            if fresh.count >= 12 {
                appendLiveTranscriptEntry(fresh, at: Date(), triggeredNote: true, commandKind: .newTopic)
                await captureAndDistill(
                    earlierContext: split.earlierContext,
                    recentTranscript: fresh,
                    highlightedAfterPhrase: "",
                    forceNewHeading: true
                )
            } else if pendingForceNewHeading {
                pendingForceNewHeading = false
                addManualBlankNote()
            } else {
                pendingForceNewHeading = true
                showNotice("Next note starts a new heading")
            }
        }
    }

    /// Removes the last added bullet point (or its heading if that capture created a new heading).
    public func scrubLastCapture() {
        guard !notes.isEmpty else {
            showNotice("Nothing to scrub")
            return
        }

        pushUndoSnapshot()
        var scrubbedLabel = "Scrubbed last point"

        if let target = lastAddedTarget,
           let sIdx = notes.firstIndex(where: { $0.id == target.sectionID }) {
            if target.createdNewSection && notes[sIdx].points.count <= 1 {
                withAnimation(.easeInOut(duration: 0.2)) {
                    notes.remove(at: sIdx)
                }
                scrubbedLabel = "Scrubbed heading"
            } else if let pID = target.pointID,
                      let pIdx = notes[sIdx].points.firstIndex(where: { $0.id == pID }) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    notes[sIdx].points.remove(at: pIdx)
                    if notes[sIdx].points.isEmpty && target.createdNewSection {
                        notes.remove(at: sIdx)
                        scrubbedLabel = "Scrubbed heading"
                    }
                }
            } else if !notes[sIdx].points.isEmpty {
                withAnimation(.easeInOut(duration: 0.2)) {
                    notes[sIdx].points.removeLast()
                }
            } else {
                withAnimation(.easeInOut(duration: 0.2)) {
                    notes.remove(at: sIdx)
                }
                scrubbedLabel = "Scrubbed heading"
            }
        } else {
            let lastIdx = notes.count - 1
            if !notes[lastIdx].points.isEmpty {
                withAnimation(.easeInOut(duration: 0.2)) {
                    notes[lastIdx].points.removeLast()
                }
            } else {
                withAnimation(.easeInOut(duration: 0.2)) {
                    notes.removeLast()
                }
                scrubbedLabel = "Scrubbed heading"
            }
        }

        lastAddedTarget = nil
        syncNewestPointersAfterMutation()
        clampReviewIndex()
        refreshEstimatedContextMetrics()
        scheduleAutoSaveNotes()
        showNotice(scrubbedLabel)
    }

    public func toggleVoiceEditListening() {
        if isListeningForEdit {
            if liveEditInstructionDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if !pendingTrailingEditCandidate.isEmpty {
                    Task { await commitVoiceEditInstruction(overrideInstruction: pendingTrailingEditCandidate) }
                } else {
                    cancelVoiceEditMode()
                }
            } else {
                Task { await commitVoiceEditInstruction() }
            }
            return
        }

        Task {
            if !listeningState.isActivelyListening {
                await startSession()
            }
            guard listeningState.isActivelyListening else { return }
            currentEditIsSameUtterance = false
            enterVoiceEditMode(initialText: "", trailingCandidate: "")
        }
    }

    public func enterVoiceEditMode(initialText: String, trailingCandidate: String = "") {
        volatileTriggerTask?.cancel()
        volatileTriggerTask = nil
        editCommitTask?.cancel()
        editCommitTask = nil
        commandCommitTask?.cancel()
        commandCommitTask = nil
        pendingCommand = nil
        livePendingCommandDraft = ""

        let cleanedInitial = initialText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedTrailing = trailingCandidate.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingTrailingEditCandidate = cleanedTrailing

        voiceMode = .listeningForEdit(startedAt: Date(), hasTrailingCandidate: !cleanedTrailing.isEmpty)
        editBufferUtterances = []
        liveEditInstructionDraft = cleanedInitial

        if !cleanedInitial.isEmpty {
            // Leading edit: wait patiently (2.4s after last word) before applying.
            showNotice("Listening for edit…")
            scheduleEditTimer(delayMs: 2400, action: .commitDraftOrCancel)
        } else if !cleanedTrailing.isEmpty {
            // Could be trailing edit OR teacher paused before giving leading instructions:
            // wait 1.8s — if they keep speaking it switches to leading edit; if silent, apply trailing!
            showNotice("Wait to speak more, or applying last remark…")
            scheduleEditTimer(delayMs: 1800, action: .commitTrailingIfStillEmpty)
        } else {
            showNotice("Listening for edit…")
            scheduleEditTimer(delayMs: 6000, action: .commitDraftOrCancel)
        }
    }

    public func cancelVoiceEditMode() {
        editCommitTask?.cancel()
        editCommitTask = nil
        voiceMode = .normal
        editBufferUtterances.removeAll()
        pendingTrailingEditCandidate = ""
        currentEditIsSameUtterance = false
        liveEditInstructionDraft = ""
        showNotice("Edit cancelled")
    }

    public func commitVoiceEditInstruction(overrideInstruction: String? = nil) async {
        editCommitTask?.cancel()
        editCommitTask = nil

        let trailingContext = pendingTrailingEditCandidate.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = (overrideInstruction ?? liveEditInstructionDraft)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        voiceMode = .normal
        editBufferUtterances.removeAll()
        pendingTrailingEditCandidate = ""
        currentEditIsSameUtterance = false
        liveEditInstructionDraft = ""

        guard !chosen.isEmpty else {
            showNotice("Edit cancelled")
            return
        }

        let lower = chosen.lowercased()
        if lower == "never mind" || lower == "nevermind" || lower == "cancel" {
            showNotice("Edit cancelled")
            return
        }

        guard !isProcessingEdit else { return }
        withAnimation(.easeOut(duration: 0.14)) {
            isProcessingEdit = true
        }
        defer {
            withAnimation(.easeOut(duration: 0.2)) {
                isProcessingEdit = false
            }
        }

        // Single clean [EDIT] entry in the transcript log
        appendLiveTranscriptEntry(chosen, at: Date(), triggeredNote: true, commandKind: .edit)

        let recentBuf = transcriptBuffer.fullRecentContext(windowSeconds: min(contextWindowSeconds, 120))
        let combinedEditContext: String
        if !trailingContext.isEmpty && !chosen.isEmpty && trailingContext != chosen {
            if recentBuf.localizedCaseInsensitiveContains(trailingContext) {
                combinedEditContext = "Context right before edit cue:\n\(trailingContext)\n\nRecent speech:\n\(recentBuf)"
            } else {
                combinedEditContext = [recentBuf, "Context right before edit cue: \(trailingContext)"]
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n\n")
            }
        } else {
            combinedEditContext = recentBuf
        }

        let edit = await noteDistiller.editBoard(
            instruction: chosen,
            recentTranscript: combinedEditContext,
            currentSections: notes,
            lessonTitle: lessonTitle
        )
        applyTelemetry(edit.telemetry)
        applyVoiceEdit(edit)
    }

    public func applyVoiceEdit(_ edit: VoiceEditResult) {
        guard !edit.actions.isEmpty else {
            showNotice(edit.summaryMessage)
            return
        }

        // Snapshot original 1-based section and point indices to stable UUIDs so earlier
        // deletes/moves/merges in a multi-action batch never shift later references.
        var sectionIDByNumber: [Int: UUID] = [:]
        var pointIDBySectionAndNumber: [UUID: [Int: UUID]] = [:]
        for (sIdx, section) in notes.enumerated() {
            sectionIDByNumber[sIdx + 1] = section.id
            var ptMap: [Int: UUID] = [:]
            for (pIdx, pt) in section.points.enumerated() {
                ptMap[pIdx + 1] = pt.id
            }
            pointIDBySectionAndNumber[section.id] = ptMap
        }
        var nextSyntheticSectionNumber = notes.count + 1

        func resolveSectionIndex(_ raw: Int?) -> Int? {
            guard !notes.isEmpty else { return nil }
            guard let raw, raw >= 0 else { return notes.count - 1 }
            if let uuid = sectionIDByNumber[raw] {
                return notes.firstIndex(where: { $0.id == uuid })
            }
            let zeroBased = raw - 1
            return (0..<notes.count).contains(zeroBased) ? zeroBased : nil
        }

        func resolvePointIndex(_ raw: Int?, in sectionIdx: Int) -> Int? {
            guard (0..<notes.count).contains(sectionIdx) else { return nil }
            let pts = notes[sectionIdx].points
            guard !pts.isEmpty else { return nil }
            guard let raw, raw >= 0 else { return pts.count - 1 }
            let secID = notes[sectionIdx].id
            if let map = pointIDBySectionAndNumber[secID] {
                if let ptUUID = map[raw] {
                    return pts.firstIndex(where: { $0.id == ptUUID })
                }
                if raw > map.count {
                    let zeroBased = raw - 1
                    return (0..<pts.count).contains(zeroBased) ? zeroBased : nil
                }
                return nil
            }
            let zeroBased = raw - 1
            return (0..<pts.count).contains(zeroBased) ? zeroBased : nil
        }

        pushUndoSnapshot()
        var appliedCount = 0

        withAnimation(.easeInOut(duration: 0.22)) {
            for action in edit.actions {
                switch action.operation {
                case .updateHeading:
                    guard let sIdx = resolveSectionIndex(action.sectionIndex), !action.heading.isEmpty else {
                        continue
                    }
                    notes[sIdx].heading = action.heading
                    newestSectionID = notes[sIdx].id
                    appliedCount += 1

                case .updatePoint:
                    guard let sIdx = resolveSectionIndex(action.sectionIndex),
                          let pIdx = resolvePointIndex(action.pointIndex, in: sIdx),
                          (!action.pointText.isEmpty || action.diagram != nil) else {
                        continue
                    }
                    if let diagram = action.diagram {
                        notes[sIdx].points[pIdx].diagram = diagram
                        notes[sIdx].points[pIdx].text = ""
                    } else {
                        notes[sIdx].points[pIdx].diagram = nil
                        notes[sIdx].points[pIdx].text = action.pointText
                    }
                    notes[sIdx].points[pIdx].differentiatedText = action.differentiatedText
                    newestSectionID = notes[sIdx].id
                    newestPointID = notes[sIdx].points[pIdx].id
                    appliedCount += 1

                case .updateSection:
                    guard let sIdx = resolveSectionIndex(action.sectionIndex) else {
                        continue
                    }
                    var mutated = false
                    if !action.heading.isEmpty {
                        notes[sIdx].heading = action.heading
                        mutated = true
                    }
                    if !action.pointText.isEmpty {
                        if let pIdx = resolvePointIndex(action.pointIndex, in: sIdx) {
                            notes[sIdx].points[pIdx].text = action.pointText
                            notes[sIdx].points[pIdx].differentiatedText = action.differentiatedText
                            newestPointID = notes[sIdx].points[pIdx].id
                        } else {
                            let newPt = NotePoint(text: action.pointText, differentiatedText: action.differentiatedText)
                            notes[sIdx].points.append(newPt)
                            newestPointID = newPt.id
                        }
                        mutated = true
                    }
                    if mutated {
                        newestSectionID = notes[sIdx].id
                        appliedCount += 1
                    }

                case .addPoint:
                    guard !action.pointText.isEmpty else { continue }
                    let newPt = NotePoint(text: action.pointText, differentiatedText: action.differentiatedText)
                    if let sIdx = resolveSectionIndex(action.sectionIndex) {
                        notes[sIdx].points.append(newPt)
                        newestSectionID = notes[sIdx].id
                        newestPointID = newPt.id
                        lastAddedTarget = LastAddedTarget(sectionID: notes[sIdx].id, pointID: newPt.id, createdNewSection: false)
                    } else {
                        let heading = action.heading.isEmpty ? "New Heading" : action.heading
                        let section = ClassroomNote(heading: heading, points: [newPt], isVocabulary: action.isVocabulary)
                        notes.append(section)
                        sectionIDByNumber[nextSyntheticSectionNumber] = section.id
                        nextSyntheticSectionNumber += 1
                        newestSectionID = section.id
                        newestPointID = newPt.id
                        lastAddedTarget = LastAddedTarget(sectionID: section.id, pointID: newPt.id, createdNewSection: true)
                    }
                    appliedCount += 1

                case .addHeading:
                    let heading = action.heading.isEmpty ? "New Heading" : action.heading
                    let pts: [NotePoint] = action.pointText.isEmpty
                        ? []
                        : [NotePoint(text: action.pointText, differentiatedText: action.differentiatedText)]
                    let section = ClassroomNote(
                        heading: heading,
                        points: pts,
                        differentiatedHeading: pts.isEmpty ? action.differentiatedText : "",
                        isVocabulary: action.isVocabulary
                    )
                    notes.append(section)
                    sectionIDByNumber[nextSyntheticSectionNumber] = section.id
                    nextSyntheticSectionNumber += 1
                    newestSectionID = section.id
                    newestPointID = pts.last?.id
                    lastAddedTarget = LastAddedTarget(sectionID: section.id, pointID: pts.last?.id, createdNewSection: true)
                    appliedCount += 1

                case .addVocab:
                    let word = action.heading.isEmpty ? "New Term" : action.heading
                    let pts: [NotePoint] = action.pointText.isEmpty
                        ? []
                        : [NotePoint(text: action.pointText, differentiatedText: action.differentiatedText)]
                    let section = ClassroomNote(
                        heading: word,
                        points: pts,
                        differentiatedHeading: pts.isEmpty ? action.differentiatedText : "",
                        isVocabulary: true
                    )
                    notes.append(section)
                    sectionIDByNumber[nextSyntheticSectionNumber] = section.id
                    nextSyntheticSectionNumber += 1
                    newestSectionID = section.id
                    newestPointID = pts.last?.id
                    lastAddedTarget = LastAddedTarget(sectionID: section.id, pointID: pts.last?.id, createdNewSection: true)
                    appliedCount += 1

                case .addDiagram:
                    let placeholder = action.diagram ?? DiagramPlaceholder(shape: .rectangle, label: action.pointText.isEmpty ? "Student drawing" : action.pointText)
                    let newPt = NotePoint(text: "", differentiatedText: action.differentiatedText, diagram: placeholder)
                    if let sIdx = resolveSectionIndex(action.sectionIndex) {
                        notes[sIdx].points.append(newPt)
                        newestSectionID = notes[sIdx].id
                        newestPointID = newPt.id
                        lastAddedTarget = LastAddedTarget(sectionID: notes[sIdx].id, pointID: newPt.id, createdNewSection: false)
                    } else {
                        let heading = action.heading.isEmpty ? "Drawing Activity" : action.heading
                        let section = ClassroomNote(heading: heading, points: [newPt])
                        notes.append(section)
                        sectionIDByNumber[nextSyntheticSectionNumber] = section.id
                        nextSyntheticSectionNumber += 1
                        newestSectionID = section.id
                        newestPointID = newPt.id
                        lastAddedTarget = LastAddedTarget(sectionID: section.id, pointID: newPt.id, createdNewSection: true)
                    }
                    appliedCount += 1

                case .deletePoint:
                    guard let sIdx = resolveSectionIndex(action.sectionIndex),
                          let pIdx = resolvePointIndex(action.pointIndex, in: sIdx) else {
                        continue
                    }
                    notes[sIdx].points.remove(at: pIdx)
                    appliedCount += 1

                case .deleteHeading:
                    guard let sIdx = resolveSectionIndex(action.sectionIndex) else {
                        continue
                    }
                    notes.remove(at: sIdx)
                    appliedCount += 1

                case .movePoint:
                    guard let srcIdx = resolveSectionIndex(action.sectionIndex),
                          let pIdx = resolvePointIndex(action.pointIndex, in: srcIdx),
                          let dstIdx = resolveSectionIndex(action.targetSectionIndex),
                          srcIdx != dstIdx else {
                        continue
                    }
                    let pt = notes[srcIdx].points.remove(at: pIdx)
                    notes[dstIdx].points.append(pt)
                    newestSectionID = notes[dstIdx].id
                    newestPointID = pt.id
                    appliedCount += 1

                case .mergeSections:
                    guard notes.count >= 2,
                          let srcIdx = resolveSectionIndex(action.sectionIndex) else {
                        continue
                    }
                    let dstIdx: Int = {
                        if let raw = action.targetSectionIndex, let resolved = resolveSectionIndex(raw), resolved != srcIdx {
                            return resolved
                        }
                        return srcIdx == 0 ? 1 : (srcIdx - 1)
                    }()
                    let movedPoints = notes[srcIdx].points
                    notes[dstIdx].points.append(contentsOf: movedPoints)
                    if !action.heading.isEmpty {
                        notes[dstIdx].heading = action.heading
                    }
                    let dstID = notes[dstIdx].id
                    notes.remove(at: srcIdx)
                    newestSectionID = dstID
                    newestPointID = movedPoints.last?.id ?? notes.first(where: { $0.id == dstID })?.points.last?.id
                    lastAddedTarget = nil
                    appliedCount += 1

                case .noChange:
                    break
                }
            }
        }

        if appliedCount == 0 {
            _ = undoStack.popLast()
            showNotice("Could not apply edit")
            return
        }

        syncNewestPointersAfterMutation()
        clampReviewIndex()
        refreshEstimatedContextMetrics()
        scheduleContextHintsRefresh()
        scheduleAutoSaveNotes()
        let fallbackNotice = appliedCount > 1 ? "Applied \(appliedCount) changes" : edit.summaryMessage
        showNotice(edit.summaryMessage.isEmpty ? fallbackNotice : edit.summaryMessage)
    }

    // MARK: - Board Mutations (Manual & Hover-to-Edit)

    public func addManualBlankNote() {
        let note = ClassroomNote(heading: "New Heading", points: [])
        addNote(note)
        showNotice("Added heading")
    }

    public func triggerManualVocabCapture() {
        let liveTail = liveInProgressText.trimmingCharacters(in: .whitespacesAndNewlines)
        let split = transcriptBuffer.splitContext(windowSeconds: contextWindowSeconds)
        let hasSpeech = !liveTail.isEmpty || split.sinceLastCapture.trimmingCharacters(in: .whitespacesAndNewlines).count >= 4
        guard hasSpeech else {
            showVocabSheet = true
            return
        }
        Task {
            if !liveTail.isEmpty {
                transcriptBuffer.append(liveTail, at: Date())
                appendLiveTranscriptEntry(liveTail, at: Date(), triggeredNote: true, commandKind: .vocab)
                liveInProgressText = ""
            }
            let freshSplit = transcriptBuffer.splitContext(windowSeconds: contextWindowSeconds)
            await captureAndDistillVocab(
                earlierContext: freshSplit.earlierContext,
                recentTranscript: freshSplit.sinceLastCapture,
                highlightedAfterPhrase: ""
            )
        }
    }

    public func addManualVocabulary(word: String, definition: String) {
        let cleanWord = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDef = definition.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalWord = cleanWord.isEmpty ? "Vocabulary Word" : cleanWord
        let pts: [NotePoint] = cleanDef.isEmpty ? [] : [NotePoint(text: cleanDef)]
        let note = ClassroomNote(heading: finalWord, points: pts, isVocabulary: true)
        addNote(note)
        let logText = cleanDef.isEmpty ? finalWord : "\(finalWord): \(cleanDef)"
        appendLiveTranscriptEntry(logText, at: Date(), triggeredNote: true, commandKind: .vocab)
        showNotice("Added vocab: \(finalWord)")
    }

    public func toggleVocabularyStyle(sectionID: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == sectionID }) else { return }
        pushUndoSnapshot()
        withAnimation(.easeInOut(duration: 0.16)) {
            notes[idx].isVocabulary.toggle()
        }
        scheduleContextHintsRefresh()
        scheduleAutoSaveNotes()
        showNotice(notes[idx].isVocabulary ? "Marked as vocabulary" : "Marked as heading")
    }

    public func addManualPoint(toSection sectionID: UUID, text: String = "New note point") {
        guard let idx = notes.firstIndex(where: { $0.id == sectionID }) else { return }
        pushUndoSnapshot()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pt = NotePoint(text: cleaned.isEmpty ? "New note point" : cleaned)
        withAnimation(.easeOut(duration: 0.22)) {
            notes[idx].points.append(pt)
            newestSectionID = sectionID
            newestPointID = pt.id
            lastAddedTarget = LastAddedTarget(sectionID: sectionID, pointID: pt.id, createdNewSection: false)
        }
        refreshEstimatedContextMetrics()
        scheduleAutoSaveNotes()
    }

    public func addDiagramPlaceholder(
        shape: DiagramShape,
        label: String,
        targetSectionID: UUID?,
        newHeadingIfNeeded: String = "Drawing Activity"
    ) {
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let placeholder = DiagramPlaceholder(
            shape: shape,
            label: cleanLabel.isEmpty ? "Draw your diagram here" : cleanLabel
        )
        let pt = NotePoint(text: "", differentiatedText: "", diagram: placeholder)

        pushUndoSnapshot()
        withAnimation(.easeOut(duration: 0.25)) {
            if let targetSectionID, let sIdx = notes.firstIndex(where: { $0.id == targetSectionID }) {
                notes[sIdx].points.append(pt)
                newestSectionID = notes[sIdx].id
                newestPointID = pt.id
                lastAddedTarget = LastAddedTarget(sectionID: notes[sIdx].id, pointID: pt.id, createdNewSection: false)
            } else {
                let heading = newHeadingIfNeeded.trimmingCharacters(in: .whitespacesAndNewlines)
                let section = ClassroomNote(
                    heading: heading.isEmpty ? "Drawing Activity" : heading,
                    points: [pt]
                )
                notes.append(section)
                newestSectionID = section.id
                newestPointID = pt.id
                lastAddedTarget = LastAddedTarget(sectionID: section.id, pointID: pt.id, createdNewSection: true)
            }
        }
        appendLiveTranscriptEntry(
            "[\(shape.rawValue)] \(placeholder.label)",
            at: Date(),
            triggeredNote: true,
            commandKind: .diagram
        )
        refreshEstimatedContextMetrics()
        scheduleAutoSaveNotes()
        showNotice("Added \(shape.rawValue.lowercased()) drawing space")
    }

    public func addNote(_ note: ClassroomNote) {
        pushUndoSnapshot()
        withAnimation(.easeOut(duration: 0.28)) {
            notes.append(note)
            newestSectionID = note.id
            newestPointID = note.points.last?.id
            lastAddedTarget = LastAddedTarget(sectionID: note.id, pointID: note.points.last?.id, createdNewSection: true)
        }
        refreshEstimatedContextMetrics()
        scheduleContextHintsRefresh()
        scheduleAutoSaveNotes()
    }

    public func updateHeading(id: UUID, heading: String) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        let clean = heading.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = clean.isEmpty ? "Untitled" : clean
        guard notes[idx].heading != effective else { return }
        pushUndoSnapshot()
        notes[idx].heading = effective
        refreshEstimatedContextMetrics()
        scheduleContextHintsRefresh()
        scheduleAutoSaveNotes()
    }

    public func updatePoint(sectionID: UUID, pointID: UUID, text: String) {
        guard let sIdx = notes.firstIndex(where: { $0.id == sectionID }),
              let pIdx = notes[sIdx].points.firstIndex(where: { $0.id == pointID }) else { return }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard notes[sIdx].points[pIdx].text != clean else { return }
        pushUndoSnapshot()
        notes[sIdx].points[pIdx].text = clean
        refreshEstimatedContextMetrics()
        scheduleAutoSaveNotes()
    }

    public func updateDiagramLabel(sectionID: UUID, pointID: UUID, shape: DiagramShape? = nil, label: String) {
        guard let sIdx = notes.firstIndex(where: { $0.id == sectionID }),
              let pIdx = notes[sIdx].points.firstIndex(where: { $0.id == pointID }),
              var diagram = notes[sIdx].points[pIdx].diagram else { return }
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextShape = shape ?? diagram.shape
        guard diagram.label != clean || diagram.shape != nextShape else { return }
        pushUndoSnapshot()
        diagram.label = clean.isEmpty ? "Student drawing" : clean
        diagram.shape = nextShape
        notes[sIdx].points[pIdx].diagram = diagram
        refreshEstimatedContextMetrics()
        scheduleAutoSaveNotes()
    }

    public func updateNote(id: UUID, heading: String, takeaway: String) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        let cleanHeading = heading.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTakeaway = takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
        pushUndoSnapshot()
        notes[idx].heading = cleanHeading.isEmpty ? "Untitled" : cleanHeading
        if cleanTakeaway.isEmpty {
            notes[idx].points.removeAll()
        } else {
            let lines = cleanTakeaway
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            notes[idx].points = lines.map { NotePoint(text: $0) }
        }
        syncNewestPointersAfterMutation()
        refreshEstimatedContextMetrics()
        scheduleAutoSaveNotes()
    }

    public func deletePoint(sectionID: UUID, pointID: UUID) {
        guard let sIdx = notes.firstIndex(where: { $0.id == sectionID }),
              let pIdx = notes[sIdx].points.firstIndex(where: { $0.id == pointID }) else { return }
        pushUndoSnapshot()
        withAnimation(.easeInOut(duration: 0.18)) {
            notes[sIdx].points.remove(at: pIdx)
        }
        syncNewestPointersAfterMutation()
        refreshEstimatedContextMetrics()
        scheduleAutoSaveNotes()
        showNotice("Removed point")
    }

    public func deleteNote(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        withAnimation(.easeInOut(duration: 0.2)) {
            notes.remove(at: idx)
        }
        syncNewestPointersAfterMutation()
        clampReviewIndex()
        refreshEstimatedContextMetrics()
        scheduleContextHintsRefresh()
        scheduleAutoSaveNotes()
        showNotice("Removed heading")
    }

    public func moveNote(id: UUID, direction: Int) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        let target = idx + direction
        guard target >= 0 && target < notes.count else { return }
        pushUndoSnapshot()
        withAnimation(.easeInOut(duration: 0.2)) {
            notes.swapAt(idx, target)
        }
        scheduleAutoSaveNotes()
    }

    public func movePoint(sectionID: UUID, pointID: UUID, direction: Int) {
        guard let sIdx = notes.firstIndex(where: { $0.id == sectionID }),
              let pIdx = notes[sIdx].points.firstIndex(where: { $0.id == pointID }) else { return }
        let target = pIdx + direction
        guard target >= 0 && target < notes[sIdx].points.count else { return }
        pushUndoSnapshot()
        withAnimation(.easeInOut(duration: 0.18)) {
            notes[sIdx].points.swapAt(pIdx, target)
        }
        scheduleAutoSaveNotes()
    }

    public func undo() {
        guard let snapshot = undoStack.popLast() else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            notes = snapshot.notes
            newestSectionID = snapshot.newestSectionID
            newestPointID = snapshot.newestPointID
            lastAddedTarget = snapshot.lastAddedTarget
        }
        clampReviewIndex()
        refreshEstimatedContextMetrics()
        scheduleAutoSaveNotes()
        showNotice("Undone")
    }

    public func clearBoard() {
        guard !notes.isEmpty else { return }
        commandCommitTask?.cancel()
        commandCommitTask = nil
        pendingCommand = nil
        livePendingCommandDraft = ""
        if isCollectingVoiceCommand {
            voiceMode = .normal
        }
        pushUndoSnapshot()
        withAnimation(.easeInOut(duration: 0.2)) {
            notes.removeAll()
            newestSectionID = nil
            newestPointID = nil
            lastAddedTarget = nil
            pendingForceNewHeading = false
            pendingVocabCapture = false
            isReviewMode = false
            reviewIndex = 0
            isReviewAnswerRevealed = false
        }
        refreshEstimatedContextMetrics()
        showNotice("Board cleared")
    }

    public func increaseTextScale() { textScale = min(1.6, textScale + 0.1) }
    public func decreaseTextScale() { textScale = max(0.75, textScale - 0.1) }
    public func resetTextScale() { textScale = 1.0 }

    // MARK: - Lesson Review Presentation Mode

    public func toggleReviewMode() {
        if isReviewMode {
            exitReviewMode()
        } else {
            guard !notes.isEmpty else {
                showNotice("Capture a heading first to review")
                return
            }
            if listeningState == .listening {
                pauseMic()
            }
            reviewIndex = 0
            isReviewAnswerRevealed = false
            withAnimation(.easeInOut(duration: 0.22)) {
                isReviewMode = true
            }
            showNotice("Review mode")
        }
    }

    public func exitReviewMode() {
        guard isReviewMode else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            isReviewMode = false
            isReviewAnswerRevealed = false
        }
        showNotice("Back to live board")
    }

    public func toggleReviewReveal() {
        guard isReviewMode else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            isReviewAnswerRevealed.toggle()
        }
    }

    public func revealOrAdvanceReview() {
        guard isReviewMode, !notes.isEmpty else { return }
        if !isReviewAnswerRevealed {
            withAnimation(.easeOut(duration: 0.25)) {
                isReviewAnswerRevealed = true
            }
        } else if reviewIndex < notes.count - 1 {
            withAnimation(.easeInOut(duration: 0.22)) {
                reviewIndex += 1
                isReviewAnswerRevealed = false
            }
        } else {
            exitReviewMode()
        }
    }

    public func nextReviewTopic() {
        guard isReviewMode, !notes.isEmpty, reviewIndex < notes.count - 1 else { return }
        withAnimation(.easeInOut(duration: 0.22)) {
            reviewIndex += 1
            isReviewAnswerRevealed = false
        }
    }

    public func previousReviewTopic() {
        guard isReviewMode, !notes.isEmpty, reviewIndex > 0 else { return }
        withAnimation(.easeInOut(duration: 0.22)) {
            reviewIndex -= 1
            isReviewAnswerRevealed = false
        }
    }

    public func jumpToReviewTopic(_ index: Int) {
        guard !notes.isEmpty, (0..<notes.count).contains(index) else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            reviewIndex = index
            isReviewAnswerRevealed = false
        }
    }

    private func clampReviewIndex() {
        if notes.isEmpty {
            reviewIndex = 0
            isReviewMode = false
            isReviewAnswerRevealed = false
        } else if reviewIndex >= notes.count {
            reviewIndex = notes.count - 1
        }
    }

    // MARK: - Streamlined Direct Single-Key Shortcuts (Active Classroom Controls Only)

    public func handleDirectKeyDown(_ event: NSEvent, onOpenBoardWindow: () -> Void) -> Bool {
        let blockedMods: NSEvent.ModifierFlags = [.command, .control, .option]
        if !event.modifierFlags.intersection(blockedMods).isEmpty {
            return false
        }

        let keyCode = event.keyCode
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let charsRaw = event.characters ?? ""
        let keyWindow = NSApp.keyWindow

        if let title = keyWindow?.title, title.localizedCaseInsensitiveContains("settings") {
            return false
        }
        if showDiagramSheet || showVocabSheet {
            return false
        }
        if showControlsOverview {
            if keyCode == 53 || charsRaw == "?" || chars == "/" {
                showControlsOverview = false
                return true
            }
            return false
        }

        if keyWindow?.firstResponder is NSText {
            if keyCode == 53 {
                keyWindow?.makeFirstResponder(nil)
                return true
            }
            return false
        }

        if keyCode == 53 {
            if isListeningForEdit {
                cancelVoiceEditMode()
                return true
            }
            if isCollectingVoiceCommand {
                cancelPendingCommand()
                return true
            }
            if pendingVocabCapture {
                pendingVocabCapture = false
                showNotice("Cancelled vocab mode")
                return true
            }
            if isReviewMode {
                exitReviewMode()
                return true
            }
            return false
        }

        if isPointerInBoardPreview, let title = keyWindow?.title, title.contains("Control Centre") {
            return false
        }

        if isReviewMode {
            switch keyCode {
            case 36, 76: revealOrAdvanceReview(); return true
            case 49: toggleReviewReveal(); return true
            case 124: nextReviewTopic(); return true
            case 123: previousReviewTopic(); return true
            default: break
            }
            if chars == "v" { exitReviewMode(); return true }
            if charsRaw == "?" || chars == "/" { showControlsOverview.toggle(); return true }
            return false
        }

        switch keyCode {
        case 36, 76: // Return / Enter -> Note That (or apply edit)
            triggerManualCapture()
            return true
        case 48: // Tab -> Scrub That
            scrubLastCapture()
            return true
        case 49: // Space -> Pause / Resume Mic
            toggleMicPause()
            return true
        default:
            break
        }

        if charsRaw == "?" || (chars == "/" && !event.modifierFlags.contains(.shift)) {
            showControlsOverview.toggle()
            return true
        }

        switch chars {
        case "r": toggleSession(); return true
        case "c": toggleVoiceEditListening(); return true
        case "d": showDiagramSheet = true; return true
        case "w": triggerManualVocabCapture(); return true
        case "n": startNewTopicManual(); return true
        case "v": toggleReviewMode(); return true
        case "z": undo(); return true
        case "b": onOpenBoardWindow(); return true
        default: return false
        }
    }

    // MARK: - Export & Auto-Save Helpers

    public func copyMarkdown() {
        NoteExporter.copyMarkdownToClipboard(
            lessonTitle: lessonTitle,
            notes: notes,
            includeTakeaways: showTakeaways
        )
        showNotice("Copied Markdown")
    }

    public func exportMarkdown() {
        if let url = NoteExporter.saveMarkdownPanel(
            lessonTitle: lessonTitle,
            notes: notes,
            includeTakeaways: showTakeaways
        ) {
            hasUnsavedNotesChanges = false
            showNotice("Saved \(url.lastPathComponent)")
        }
    }

    public func exportPDF() {
        if let url = NoteExporter.savePDFPanel(
            lessonTitle: lessonTitle,
            notes: notes,
            includeTakeaways: showTakeaways,
            fontStyle: boardFont,
            showNumbers: showNumbers,
            layoutStyle: layoutStyle,
            theme: theme
        ) {
            hasUnsavedNotesChanges = false
            showNotice("Saved \(url.lastPathComponent)")
        }
    }

    public func exportTranscript() {
        if let url = NoteExporter.saveTranscriptPanel(
            lessonTitle: lessonTitle,
            entries: liveTranscriptEntries
        ) {
            hasUnsavedTranscriptChanges = false
            showNotice("Saved \(url.lastPathComponent)")
        }
    }

    private func scheduleAutoSaveNotes() {
        guard !notes.isEmpty else { return }
        hasUnsavedNotesChanges = true
        guard autoSaveNotes else { return }
        autoSaveTask?.cancel()
        autoSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, !Task.isCancelled else { return }
            self.autoSaveCurrentNotesNow()
        }
    }

    private func autoSaveCurrentNotesNow() {
        guard !notes.isEmpty else { return }
        if let savedURL = NoteExporter.autoSaveNotes(
            to: autoSaveFolderURL,
            lessonTitle: lessonTitle,
            sessionDate: sessionStartedAt,
            notes: notes,
            includeTakeaways: showTakeaways,
            fontStyle: boardFont,
            showNumbers: showNumbers,
            layoutStyle: layoutStyle,
            theme: theme
        ) {
            lastAutoSavedNotesURL = savedURL
            hasUnsavedNotesChanges = false
        }
    }

    public func showNotice(_ message: String) {
        noticeTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) {
            statusNotice = message
        }
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.18)) {
                self?.statusNotice = nil
            }
        }
    }

    // MARK: - Real-Time Speech -> Multi-Command Pipeline

    private func handleSpeechUpdate(_ update: SpeechUpdate) {
        guard listeningState.isActivelyListening else { return }

        // 1. Route speech cleanly into the active edit draft, stripping any repeated trigger phrase.
        if isListeningForEdit {
            let cleanPiece = currentEditIsSameUtterance
                ? commandDetector.stripLeadingCommandPhrase(from: update.text, command: .edit)
                : update.text.trimmingCharacters(in: .whitespacesAndNewlines)

            let combined = (editBufferUtterances + [cleanPiece])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")

            let lower = combined.lowercased()
            if lower.contains("never mind") || lower.contains("nevermind") || lower.contains("cancel edit") {
                cancelVoiceEditMode()
                return
            }

            if !combined.isEmpty {
                liveEditInstructionDraft = combined
                scheduleEditTimer(delayMs: 2400, action: .commitDraftOrCancel)
            }

            if update.isFinal {
                if !cleanPiece.isEmpty {
                    editBufferUtterances.append(cleanPiece)
                }
                liveInProgressText = ""
                currentEditIsSameUtterance = false
                currentUtteranceConsumedOccurrence = 0
            } else {
                liveInProgressText = cleanPiece
            }
            return
        }

        // 2. Unified past + silence-gated future collection for note / draw / vocab / newTopic.
        if case .collectingCommand(let activeCmd, _, _) = voiceMode {
            guard var pending = pendingCommand else {
                voiceMode = .normal
                livePendingCommandDraft = ""
                return
            }

            var futurePiece = ""
            if pending.isSameUtterance {
                if let latest = commandDetector.scanLatest(in: update.text) {
                    if latest.command == activeCmd {
                        pending.beforeTextInTriggerUtterance = latest.textBeforePhrase
                        futurePiece = latest.textAfterPhrase
                    } else if latest.command == .edit {
                        let trailing = [pending.combinedPastText, latest.textBeforePhrase]
                            .filter { !$0.isEmpty }
                            .joined(separator: " ")
                        commandCommitTask?.cancel()
                        commandCommitTask = nil
                        pendingCommand = nil
                        livePendingCommandDraft = ""
                        liveInProgressText = ""
                        currentEditIsSameUtterance = true
                        enterVoiceEditMode(initialText: latest.textAfterPhrase, trailingCandidate: trailing)
                        return
                    } else {
                        futurePiece = commandDetector.stripLeadingCommandPhrase(from: update.text, command: activeCmd)
                    }
                } else {
                    futurePiece = commandDetector.stripLeadingCommandPhrase(from: update.text, command: activeCmd)
                }
            } else {
                futurePiece = update.text.trimmingCharacters(in: .whitespacesAndNewlines)

                let lowerFuture = futurePiece.lowercased()
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".!?, "))
                if lowerFuture == "never mind" || lowerFuture == "nevermind" || lowerFuture == "cancel" || lowerFuture == "cancel that" {
                    cancelPendingCommand()
                    return
                }

                // Detect a follow-up voice command spoken before the silence timer expired.
                if let subMatch = commandDetector.scanLatest(in: futurePiece) {
                    if subMatch.command == .note && subMatch.textAfterPhrase.isEmpty && activeCmd != .note {
                        if !subMatch.textBeforePhrase.isEmpty {
                            pending.futureFinalizedUtterances.append(subMatch.textBeforePhrase)
                        }
                        pending.futureLiveText = ""
                        pendingCommand = pending
                        livePendingCommandDraft = pending.combinedFutureText
                        let popped = popPendingCommand()
                        Task { [weak self] in
                            guard let self, let popped else { return }
                            await self.executePendingCommand(popped)
                        }
                        return
                    } else if subMatch.command == .scrub && subMatch.textAfterPhrase.isEmpty {
                        cancelPendingCommand()
                        return
                    } else if subMatch.command != activeCmd {
                        if !subMatch.textBeforePhrase.isEmpty {
                            pending.futureFinalizedUtterances.append(subMatch.textBeforePhrase)
                        }
                        pending.futureLiveText = ""
                        pendingCommand = pending
                        let nestedRaw = futurePiece
                        let nestedAt = update.timestamp
                        let nestedFinal = update.isFinal
                        let popped = popPendingCommand()
                        Task { [weak self] in
                            guard let self else { return }
                            if let popped {
                                await self.executePendingCommand(popped)
                            }
                            self.currentUtteranceConsumedOccurrence = 0
                            await self.processCommandIfNew(
                                text: nestedRaw,
                                at: nestedAt,
                                isFinal: nestedFinal,
                                commitEntry: true
                            )
                        }
                        return
                    }
                }
            }

            if update.isFinal {
                if !futurePiece.isEmpty {
                    pending.futureFinalizedUtterances.append(futurePiece)
                }
                pending.futureLiveText = ""
                pending.isSameUtterance = false
                currentUtteranceConsumedOccurrence = 0
                liveInProgressText = ""
            } else {
                pending.futureLiveText = futurePiece
                liveInProgressText = update.text
            }

            pendingCommand = pending
            livePendingCommandDraft = pending.combinedFutureText

            let delayMs: Int
            if !pending.combinedFutureText.isEmpty {
                delayMs = update.isFinal ? 1350 : 1700
            } else if pending.hasPastContext {
                delayMs = update.isFinal ? 950 : 1300
            } else {
                delayMs = 4500
            }
            scheduleCommandCommitTimer(delayMs: delayMs)
            return
        }

        // 3. Normal listening: watch for any trigger command.
        if !update.isFinal {
            liveInProgressText = update.text

            if let match = commandDetector.scanLatest(in: update.text),
               match.occurrenceIndex > currentUtteranceConsumedOccurrence {
                volatileTriggerTask?.cancel()
                let capturedText = update.text
                let capturedAt = update.timestamp
                let settleMs: Int = match.command == .scrub ? 500 : 350
                volatileTriggerTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(settleMs))
                    guard let self, !Task.isCancelled else { return }
                    await self.processCommandIfNew(text: capturedText, at: capturedAt, isFinal: false, commitEntry: true)
                }
            }
            return
        }

        volatileTriggerTask?.cancel()
        volatileTriggerTask = nil
        liveInProgressText = ""

        Task { [weak self] in
            guard let self else { return }
            let hadNewCommand = await self.processCommandIfNew(
                text: update.text,
                at: update.timestamp,
                isFinal: true,
                commitEntry: true
            )
            if !hadNewCommand {
                let trimmedFinal = update.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if self.pendingVocabCapture && trimmedFinal.count >= 2 {
                    self.pendingVocabCapture = false
                    self.transcriptBuffer.append(update.text, at: update.timestamp)
                    let split = self.transcriptBuffer.splitContext(windowSeconds: self.contextWindowSeconds, now: update.timestamp)
                    self.transcriptBuffer.markNoteCaptured(at: update.timestamp)
                    self.appendLiveTranscriptEntry(update.text, at: update.timestamp, triggeredNote: true, commandKind: .vocab)
                    await self.captureAndDistillVocab(
                        earlierContext: split.earlierContext,
                        recentTranscript: update.text,
                        highlightedAfterPhrase: update.text
                    )
                    self.refreshEstimatedContextMetrics()
                } else if self.currentUtteranceConsumedOccurrence == 0 {
                    self.transcriptBuffer.append(update.text, at: update.timestamp)
                    self.appendLiveTranscriptEntry(update.text, at: update.timestamp, triggeredNote: false, commandKind: nil)
                    self.refreshEstimatedContextMetrics()
                } else if let match = self.commandDetector.scanLatest(in: update.text),
                          !match.textAfterPhrase.isEmpty {
                    self.transcriptBuffer.append(match.textAfterPhrase, at: update.timestamp)
                    self.refreshEstimatedContextMetrics()
                }
            }
            if !self.isCollectingVoiceCommand {
                self.currentUtteranceConsumedOccurrence = 0
            }
        }
    }

    @discardableResult
    private func processCommandIfNew(
        text: String,
        at timestamp: Date,
        isFinal: Bool,
        commitEntry: Bool
    ) async -> Bool {
        guard let match = commandDetector.scanLatest(in: text),
              match.occurrenceIndex > currentUtteranceConsumedOccurrence else {
            return false
        }
        currentUtteranceConsumedOccurrence = match.occurrenceIndex

        switch match.command {
        case .scrub:
            if commitEntry {
                appendLiveTranscriptEntry(text, at: timestamp, triggeredNote: true, commandKind: .scrub)
                liveInProgressText = ""
            }
            scrubLastCapture()
            return true

        case .edit:
            // Combine recent trailing speech right before the edit phrase for trailing edits!
            let fromBuffer = transcriptBuffer.recentTrailingSpeech(seconds: 20, now: timestamp)
            let before = match.textBeforePhrase
            let trailingCandidate: String
            if before.isEmpty {
                trailingCandidate = fromBuffer
            } else if fromBuffer.localizedCaseInsensitiveContains(before) {
                trailingCandidate = fromBuffer
            } else {
                trailingCandidate = [fromBuffer, before]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
            }
            liveInProgressText = ""
            currentEditIsSameUtterance = !isFinal
            enterVoiceEditMode(initialText: match.textAfterPhrase, trailingCandidate: trailingCandidate)
            return true

        case .note, .draw, .vocab, .newTopic:
            beginPendingCommand(match: match, fullText: text, isFinal: isFinal, timestamp: timestamp)
            return true
        }
    }

    private func beginPendingCommand(
        match: VoiceCommandMatch,
        fullText: String,
        isFinal: Bool,
        timestamp: Date
    ) {
        volatileTriggerTask?.cancel()
        volatileTriggerTask = nil
        commandCommitTask?.cancel()
        commandCommitTask = nil

        if match.command == .vocab {
            pendingForceNewHeading = false
        }
        pendingVocabCapture = false

        let split = transcriptBuffer.splitContext(windowSeconds: contextWindowSeconds, now: timestamp)
        let pending = PendingVoiceCommand(
            command: match.command,
            earlierContext: split.earlierContext,
            pastSinceLastCapture: split.sinceLastCapture,
            beforeTextInTriggerUtterance: match.textBeforePhrase,
            futureFinalizedUtterances: isFinal && !match.textAfterPhrase.isEmpty ? [match.textAfterPhrase] : [],
            futureLiveText: isFinal ? "" : match.textAfterPhrase,
            isSameUtterance: !isFinal,
            triggerTimestamp: timestamp,
            fullTriggerUtterance: fullText
        )
        pendingCommand = pending
        livePendingCommandDraft = pending.combinedFutureText
        voiceMode = .collectingCommand(
            command: match.command,
            startedAt: timestamp,
            hasPastContext: pending.hasPastContext
        )

        if isFinal {
            currentUtteranceConsumedOccurrence = 0
            liveInProgressText = ""
        }

        let delayMs: Int
        if !pending.combinedFutureText.isEmpty {
            delayMs = isFinal ? 1350 : 1700
        } else if pending.hasPastContext {
            delayMs = isFinal ? 950 : 1300
        } else {
            delayMs = 4500
        }
        scheduleCommandCommitTimer(delayMs: delayMs)
    }

    public func cancelPendingCommand() {
        commandCommitTask?.cancel()
        commandCommitTask = nil
        pendingCommand = nil
        livePendingCommandDraft = ""
        liveInProgressText = ""
        currentUtteranceConsumedOccurrence = 0
        if isCollectingVoiceCommand {
            voiceMode = .normal
        }
        showNotice("Command cancelled")
    }

    private func popPendingCommand() -> PendingVoiceCommand? {
        commandCommitTask?.cancel()
        commandCommitTask = nil

        guard let pending = pendingCommand else { return nil }
        pendingCommand = nil
        livePendingCommandDraft = ""
        liveInProgressText = ""
        currentUtteranceConsumedOccurrence = 0
        voiceMode = .normal
        return pending
    }

    public func commitPendingCommand() async {
        guard let pending = popPendingCommand() else { return }
        await executePendingCommand(pending)
    }

    private func executePendingCommand(_ pending: PendingVoiceCommand) async {
        let pastText = pending.combinedPastText
        let futureText = pending.combinedFutureText
        let hasPast = pending.hasPastContext
        let hasFuture = !futureText.isEmpty

        if pending.command == .newTopic && !hasPast && !hasFuture {
            pendingForceNewHeading = true
            showNotice("Next note starts a new heading")
            return
        }
        if pending.command == .vocab && !hasPast && !hasFuture {
            pendingVocabCapture = true
            showNotice("Speak the vocabulary word & definition…")
            return
        }
        if !hasPast && !hasFuture && pending.earlierContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            showNotice("Nothing to capture")
            return
        }

        let now = Date()
        if !pending.beforeTextInTriggerUtterance.isEmpty {
            transcriptBuffer.append(pending.beforeTextInTriggerUtterance, at: pending.triggerTimestamp)
        }
        if !futureText.isEmpty {
            transcriptBuffer.append(futureText, at: now)
        }

        let logParts = [pastText, futureText].filter { !$0.isEmpty }
        let logText = logParts.isEmpty ? pending.fullTriggerUtterance : logParts.joined(separator: " — ")
        let kind: TranscriptCommandKind = {
            switch pending.command {
            case .note: return .note
            case .draw: return .diagram
            case .vocab: return .vocab
            case .newTopic: return .newTopic
            case .scrub: return .scrub
            case .edit: return .edit
            }
        }()
        appendLiveTranscriptEntry(logText, at: now, triggeredNote: true, commandKind: kind)

        switch pending.command {
        case .note:
            await captureAndDistill(
                earlierContext: pending.earlierContext,
                recentTranscript: pastText,
                highlightedAfterPhrase: futureText,
                forceNewHeading: pendingForceNewHeading
            )
        case .newTopic:
            await captureAndDistill(
                earlierContext: pending.earlierContext,
                recentTranscript: pastText,
                highlightedAfterPhrase: futureText,
                forceNewHeading: true
            )
        case .draw:
            await captureAndDistillDraw(
                earlierContext: pending.earlierContext,
                recentTranscript: pastText,
                highlightedAfterPhrase: futureText
            )
        case .vocab:
            await captureAndDistillVocab(
                earlierContext: pending.earlierContext,
                recentTranscript: pastText,
                highlightedAfterPhrase: futureText
            )
        case .scrub, .edit:
            break
        }
    }

    private func scheduleCommandCommitTimer(delayMs: Int) {
        commandCommitTask?.cancel()
        commandCommitTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard let self, !Task.isCancelled, self.isCollectingVoiceCommand else { return }
            await self.commitPendingCommand()
        }
    }

    private enum EditTimerAction {
        case commitTrailingIfStillEmpty
        case commitDraftOrCancel
    }

    private func scheduleEditTimer(delayMs: Int, action: EditTimerAction) {
        editCommitTask?.cancel()
        editCommitTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard let self, !Task.isCancelled, self.isListeningForEdit else { return }
            switch action {
            case .commitTrailingIfStillEmpty:
                if self.liveEditInstructionDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !self.pendingTrailingEditCandidate.isEmpty {
                    await self.commitVoiceEditInstruction(overrideInstruction: self.pendingTrailingEditCandidate)
                } else {
                    await self.commitVoiceEditInstruction()
                }
            case .commitDraftOrCancel:
                if self.liveEditInstructionDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.cancelVoiceEditMode()
                } else {
                    await self.commitVoiceEditInstruction()
                }
            }
        }
    }

    private func appendLiveTranscriptEntry(
        _ text: String,
        at timestamp: Date,
        triggeredNote: Bool,
        commandKind: TranscriptCommandKind?
    ) {
        if let last = liveTranscriptEntries.last,
           last.text == text,
           abs(timestamp.timeIntervalSince(last.timestamp)) < 3.0 {
            return
        }
        liveTranscriptEntries.append(
            LiveTranscriptEntry(
                text: text,
                timestamp: timestamp,
                triggeredNote: triggeredNote,
                commandKind: commandKind
            )
        )
        hasUnsavedTranscriptChanges = true
    }

    private func captureAndDistill(
        earlierContext: String,
        recentTranscript: String,
        highlightedAfterPhrase: String,
        forceNewHeading: Bool
    ) async {
        guard !isProcessingNote else { return }
        withAnimation(.easeOut(duration: 0.14)) {
            isProcessingNote = true
        }
        defer {
            withAnimation(.easeOut(duration: 0.2)) {
                isProcessingNote = false
            }
        }

        let shouldForceNew = forceNewHeading || pendingForceNewHeading
        pendingForceNewHeading = false
        pendingVocabCapture = false

        let hasTopical = notes.contains(where: { !$0.isVocabulary })
        let forceAppend = !shouldForceNew && headingGroupingMode == .stayUntilNewTopic && hasTopical
        let snapshotSections = notes
        let currentTitle = lessonTitle
        let maxChars = contextCapacityPreset.recommendedTranscriptChars(for: effectiveLLMTier)

        let distilled = await noteDistiller.distill(
            earlierContext: earlierContext,
            recentTranscript: recentTranscript,
            highlightedAfterPhrase: highlightedAfterPhrase,
            existingSections: snapshotSections,
            lessonTitle: currentTitle,
            forceAppendToLastSection: forceAppend,
            forceNewHeading: shouldForceNew,
            maxTranscriptChars: maxChars
        )

        transcriptBuffer.markNoteCaptured(at: Date())
        applyTelemetry(distilled.telemetry)
        applyDistilledResult(distilled)
    }

    private func captureAndDistillDraw(
        earlierContext: String,
        recentTranscript: String,
        highlightedAfterPhrase: String
    ) async {
        guard !isProcessingNote else { return }
        withAnimation(.easeOut(duration: 0.14)) {
            isProcessingNote = true
        }
        defer {
            withAnimation(.easeOut(duration: 0.2)) {
                isProcessingNote = false
            }
        }

        let hasTopical = notes.contains(where: { !$0.isVocabulary })
        let forceAppend = headingGroupingMode == .stayUntilNewTopic && hasTopical && !pendingForceNewHeading
        let maxChars = contextCapacityPreset.recommendedTranscriptChars(for: effectiveLLMTier)
        let distilled = await noteDistiller.distillDrawSpace(
            earlierContext: earlierContext,
            recentTranscript: recentTranscript,
            highlightedAfterPhrase: highlightedAfterPhrase,
            existingSections: notes,
            lessonTitle: lessonTitle,
            forceAppendToLastSection: forceAppend,
            maxTranscriptChars: maxChars
        )

        pendingForceNewHeading = false
        pendingVocabCapture = false
        transcriptBuffer.markNoteCaptured(at: Date())
        applyTelemetry(distilled.telemetry)
        applyDistilledResult(distilled)
    }

    private func captureAndDistillVocab(
        earlierContext: String,
        recentTranscript: String,
        highlightedAfterPhrase: String
    ) async {
        guard !isProcessingNote else { return }
        withAnimation(.easeOut(duration: 0.14)) {
            isProcessingNote = true
        }
        defer {
            withAnimation(.easeOut(duration: 0.2)) {
                isProcessingNote = false
            }
        }

        let maxChars = contextCapacityPreset.recommendedTranscriptChars(for: effectiveLLMTier)
        let distilled = await noteDistiller.distillVocabulary(
            earlierContext: earlierContext,
            recentTranscript: recentTranscript,
            highlightedAfterPhrase: highlightedAfterPhrase,
            existingSections: notes,
            lessonTitle: lessonTitle,
            maxTranscriptChars: maxChars
        )

        pendingForceNewHeading = false
        pendingVocabCapture = false
        transcriptBuffer.markNoteCaptured(at: Date())
        applyTelemetry(distilled.telemetry)
        applyDistilledResult(distilled)
    }

    private func applyDistilledResult(_ distilled: DistilledNoteResult) {
        switch distilled.action {
        case .noChange:
            showNotice("Already on board")
            return

        case .appendToSection(let oneBasedIndex):
            let zeroBased = oneBasedIndex - 1
            if (0..<notes.count).contains(zeroBased) {
                let targetSectionID = notes[zeroBased].id
                let newPoint = buildPoint(from: distilled)
                pushUndoSnapshot()
                withAnimation(.easeOut(duration: 0.25)) {
                    if let pt = newPoint {
                        notes[zeroBased].points.append(pt)
                        newestSectionID = targetSectionID
                        newestPointID = pt.id
                        lastAddedTarget = LastAddedTarget(
                            sectionID: targetSectionID,
                            pointID: pt.id,
                            createdNewSection: false
                        )
                    } else {
                        newestSectionID = targetSectionID
                    }
                }
                scheduleAutoSaveNotes()
                showNotice(distilled.diagram != nil ? "Added drawing under #\(oneBasedIndex)" : "Added under #\(oneBasedIndex)")
                playChimeIfEnabled()
                return
            }
            fallthrough

        case .newSection:
            let newPoint = buildPoint(from: distilled)
            let heading = distilled.heading.isEmpty ? (distilled.isVocabulary ? "New Term" : "Classroom Point") : distilled.heading
            let section = ClassroomNote(
                heading: heading,
                points: newPoint.map { [$0] } ?? [],
                differentiatedHeading: newPoint == nil ? distilled.differentiatedText : "",
                isVocabulary: distilled.isVocabulary
            )
            addNote(section)
            if distilled.isVocabulary {
                showNotice("Added vocab: \(heading)")
            }
            playChimeIfEnabled()
        }
    }

    private func buildPoint(from result: DistilledNoteResult) -> NotePoint? {
        if let diagram = result.diagram {
            return NotePoint(
                text: "",
                differentiatedText: result.differentiatedText,
                diagram: diagram
            )
        }
        let clean = result.takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        return NotePoint(
            text: clean,
            differentiatedText: result.differentiatedText,
            diagram: nil
        )
    }

    private func playChimeIfEnabled() {
        if playCaptureChime, let sound = NSSound(named: NSSound.Name("Tink")) {
            sound.volume = 0.35
            sound.play()
        }
    }

    private func syncNewestPointersAfterMutation() {
        if let currentID = newestSectionID, let sec = notes.first(where: { $0.id == currentID }) {
            if let pID = newestPointID, !sec.points.contains(where: { $0.id == pID }) {
                newestPointID = sec.points.last?.id
            }
        } else {
            newestSectionID = notes.last?.id
            newestPointID = notes.last?.points.last?.id
        }
    }

    private func currentContextualHints() -> [String] {
        var hints = commandDetector.allContextualHints()
        let topicWords = lessonTitle
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 4 }
        hints.append(contentsOf: topicWords.prefix(12))
        for sec in notes.suffix(8) {
            let words = sec.heading
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 4 }
            hints.append(contentsOf: words.prefix(4))
        }
        return hints
    }

    private func scheduleContextHintsRefresh() {
        guard listeningState.isActivelyListening else { return }
        contextRefreshTask?.cancel()
        let hints = currentContextualHints()
        contextRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            await self.speechEngine.updateContextualStrings(hints)
        }
    }

    private func pushUndoSnapshot() {
        undoStack.append(
            BoardSnapshot(
                notes: notes,
                newestSectionID: newestSectionID,
                newestPointID: newestPointID,
                lastAddedTarget: lastAddedTarget
            )
        )
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst(undoStack.count - maxUndoDepth)
        }
    }
}
