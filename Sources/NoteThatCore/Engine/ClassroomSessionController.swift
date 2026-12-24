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
        static let showTakeaways = "notethat.showTakeaways"
        static let showNumbers = "notethat.showNumbers"
        static let showDifferentiatedNote = "notethat.showDifferentiatedNote"
        static let textScale = "notethat.textScale"
        static let wakePhrase = "notethat.wakePhrase"
        static let scrubPhrase = "notethat.scrubPhrase"
        static let editPhrase = "notethat.editPhrase"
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

    // MARK: - Display Preferences (persisted in UserDefaults)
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

    // MARK: - Listening, Full-Session Transcript & Processing Light State
    public var listeningState: ListeningState = .loadingEngine
    public var isProcessingNote: Bool = false
    public var isProcessingEdit: Bool = false
    public var audioLevel: Float = 0
    public var voiceMode: VoiceInteractionMode = .normal
    public var liveEditInstructionDraft: String = ""
    /// Full session transcript retained in RAM until the user clears it or quits (asked whether to save on quit).
    public var liveTranscriptEntries: [LiveTranscriptEntry] = []
    public var liveInProgressText: String = ""
    public var intelligenceStatus: IntelligenceEngineStatus = .fallbackOnly("Preparing…")
    public var statusNotice: String?
    public var lastAutoSavedNotesURL: URL?

    // MARK: - Review Mode & Presenter UI Coordination
    public var isReviewMode: Bool = false
    public var reviewIndex: Int = 0
    public var isReviewAnswerRevealed: Bool = false
    public var isPointerInBoardPreview: Bool = false
    public var showControlsOverview: Bool = false
    public var showDiagramSheet: Bool = false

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
    public var contextWindowSeconds: Double {
        didSet {
            UserDefaults.standard.set(contextWindowSeconds, forKey: PrefKey.contextWindow)
            transcriptBuffer.retentionSeconds = max(60, contextWindowSeconds + 30)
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
    private var undoStack: [BoardSnapshot] = []
    private let maxUndoDepth = 30
    private var lastAddedTarget: LastAddedTarget?
    private var hasUnsavedNotesChanges = false
    private var hasUnsavedTranscriptChanges = false

    // MARK: - Private Pipeline Components
    private let speechEngine = LiveSpeechEngine()
    private let transcriptBuffer = RollingTranscriptBuffer(retentionSeconds: 120)
    private let commandDetector = VoiceCommandDetector(
        notePhrase: "note that",
        scrubPhrase: "scrub that",
        editPhrase: "let's change that"
    )
    private let noteDistiller = NoteDistiller()

    private var currentUtteranceConsumedOccurrence: Int = 0
    private var editBufferUtterances: [String] = []
    private var levelPollingTask: Task<Void, Never>?
    private var volatileTriggerTask: Task<Void, Never>?
    private var editCommitTask: Task<Void, Never>?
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
        self.showTakeaways = ud.object(forKey: PrefKey.showTakeaways) as? Bool ?? true
        self.showNumbers = ud.object(forKey: PrefKey.showNumbers) as? Bool ?? true
        self.showDifferentiatedNote = ud.object(forKey: PrefKey.showDifferentiatedNote) as? Bool ?? true
        let savedScale = ud.double(forKey: PrefKey.textScale)
        self.textScale = savedScale > 0 ? CGFloat(min(1.6, max(0.75, savedScale))) : 1.0
        self.playCaptureChime = ud.object(forKey: PrefKey.playCaptureChime) as? Bool ?? false

        let savedWake = ud.string(forKey: PrefKey.wakePhrase) ?? "note that"
        let savedScrub = ud.string(forKey: PrefKey.scrubPhrase) ?? "scrub that"
        let savedEdit = ud.string(forKey: PrefKey.editPhrase) ?? "let's change that"
        self.wakePhrase = savedWake
        self.scrubPhrase = savedScrub
        self.editPhrase = savedEdit

        let savedWindow = ud.double(forKey: PrefKey.contextWindow)
        self.contextWindowSeconds = savedWindow > 0 ? min(180, max(30, savedWindow)) : 75
        self.qualityTier = LLMQualityTier(rawValue: ud.string(forKey: PrefKey.qualityTier) ?? "")
            ?? LLMQualityTier.recommendedForCurrentMac()
        self.faithfulness = NoteFaithfulness(rawValue: ud.string(forKey: PrefKey.faithfulness) ?? "")
            ?? .closeToMyWords

        if let savedCustomPath = ud.string(forKey: PrefKey.customModelPath),
           FileManager.default.fileExists(atPath: savedCustomPath) {
            self.customModelURL = URL(fileURLWithPath: savedCustomPath)
        } else {
            self.customModelURL = nil
        }

        self.autoSaveNotes = ud.object(forKey: PrefKey.autoSaveNotes) as? Bool ?? true
        if let savedFolder = ud.string(forKey: PrefKey.autoSaveFolderPath), !savedFolder.isEmpty {
            self.autoSaveFolderURL = URL(fileURLWithPath: savedFolder, isDirectory: true)
        } else {
            self.autoSaveFolderURL = NoteExporter.defaultSaveFolderURL()
        }

        commandDetector.updatePhrases(note: savedWake, scrub: savedScrub, edit: savedEdit)
        transcriptBuffer.retentionSeconds = max(60, self.contextWindowSeconds + 30)
        refreshMicrophones()
    }

    public var canUndo: Bool {
        !undoStack.isEmpty
    }

    public var isListeningForEdit: Bool {
        if case .listeningForEdit = voiceMode { return true }
        return false
    }

    public var isAnyProcessingActive: Bool {
        isProcessingNote || isProcessingEdit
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

        async let speechLocale = LiveSpeechEngine.ensureLocaleReady()
        async let llmStatus = noteDistiller.configure(
            tier: qualityTier,
            faithfulness: faithfulness,
            customModelURL: customModelURL
        )

        let resolvedLocale = await speechLocale
        intelligenceStatus = await llmStatus

        if resolvedLocale == nil {
            listeningState = .error("On-device English speech recognition is not available on this Mac.")
        } else {
            listeningState = .ready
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
        levelPollingTask?.cancel()
        contextRefreshTask?.cancel()
        autoSaveTask?.cancel()
        let speech = speechEngine
        let distiller = noteDistiller
        Task.detached {
            await speech.stop()
            await distiller.shutdown()
        }
    }

    // MARK: - Settings Actions

    public func setQualityTier(_ newTier: LLMQualityTier) {
        guard newTier != qualityTier else { return }
        qualityTier = newTier
        if newTier == .highQuality && contextWindowSeconds < 90 {
            contextWindowSeconds = 90
        }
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
        showNotice("Updating model…")
        Task {
            let status = await noteDistiller.configure(
                tier: qualityTier,
                faithfulness: faithfulness,
                customModelURL: customModelURL
            )
            intelligenceStatus = status
            showNotice(status.shortLabel)
        }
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
        commandDetector.updatePhrases(note: wakePhrase, scrub: scrubPhrase, edit: editPhrase)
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

    /// Backward-compatible aliases used by existing call sites.
    public func toggleListening() {
        toggleMicPause()
    }

    public func startListening() async {
        await startSession()
    }

    public func stopListening() {
        stopSession()
    }

    private func stopListeningAsync(clearRollingBuffer: Bool, targetState: ListeningState) async {
        volatileTriggerTask?.cancel()
        volatileTriggerTask = nil
        editCommitTask?.cancel()
        editCommitTask = nil
        levelPollingTask?.cancel()
        levelPollingTask = nil
        audioLevel = 0
        currentUtteranceConsumedOccurrence = 0

        if isListeningForEdit {
            voiceMode = .normal
            liveEditInstructionDraft = ""
            editBufferUtterances.removeAll()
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
        }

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

    // MARK: - Manual Capture, Scrub & Voice Edit

    public func triggerManualCapture() {
        Task {
            if isListeningForEdit {
                await commitVoiceEditInstruction()
                return
            }

            let liveTail = liveInProgressText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !liveTail.isEmpty {
                transcriptBuffer.append(liveTail, at: Date())
                appendLiveTranscriptEntry(liveTail, at: Date(), triggeredNote: true, commandKind: .note)
                liveInProgressText = ""
            }

            let recent = transcriptBuffer.recentContext(windowSeconds: contextWindowSeconds)
            if recent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                addManualBlankNote()
                return
            }

            await captureAndDistill(recentTranscript: recent, highlightedAfterPhrase: "")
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
            // Consecutive scrub fallback: peel off last point, or remove empty last heading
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
        scheduleAutoSaveNotes()
        showNotice(scrubbedLabel)
    }

    public func toggleVoiceEditListening() {
        if isListeningForEdit {
            if liveEditInstructionDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                cancelVoiceEditMode()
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
            enterVoiceEditMode(initialText: "")
        }
    }

    public func enterVoiceEditMode(initialText: String) {
        volatileTriggerTask?.cancel()
        volatileTriggerTask = nil
        editCommitTask?.cancel()
        editCommitTask = nil

        let cleaned = initialText.trimmingCharacters(in: .whitespacesAndNewlines)
        voiceMode = .listeningForEdit(startedAt: Date())
        editBufferUtterances = cleaned.isEmpty ? [] : [cleaned]
        liveEditInstructionDraft = cleaned
        showNotice("Listening for edit…")
        scheduleEditCommitOrTimeout(hasContent: !cleaned.isEmpty)
    }

    public func cancelVoiceEditMode() {
        editCommitTask?.cancel()
        editCommitTask = nil
        voiceMode = .normal
        editBufferUtterances.removeAll()
        liveEditInstructionDraft = ""
        showNotice("Edit cancelled")
    }

    public func commitVoiceEditInstruction() async {
        editCommitTask?.cancel()
        editCommitTask = nil

        let instruction = liveEditInstructionDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        voiceMode = .normal
        editBufferUtterances.removeAll()
        liveEditInstructionDraft = ""

        guard !instruction.isEmpty else {
            showNotice("Edit cancelled")
            return
        }

        let lower = instruction.lowercased()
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

        appendLiveTranscriptEntry(instruction, at: Date(), triggeredNote: true, commandKind: .edit)

        let edit = await noteDistiller.editBoard(
            instruction: instruction,
            recentTranscript: transcriptBuffer.fullRecentContext(windowSeconds: contextWindowSeconds),
            currentSections: notes,
            lessonTitle: lessonTitle
        )
        applyVoiceEdit(edit)
    }

    public func applyVoiceEdit(_ edit: VoiceEditResult) {
        if edit.operation == .noChange {
            showNotice(edit.summaryMessage)
            return
        }

        func resolveSectionIndex(_ raw: Int?) -> Int? {
            guard !notes.isEmpty else { return nil }
            guard let raw else { return notes.count - 1 }
            if raw < 0 { return notes.count - 1 }
            let zeroBased = raw - 1
            return (0..<notes.count).contains(zeroBased) ? zeroBased : notes.count - 1
        }

        func resolvePointIndex(_ raw: Int?, in sectionIdx: Int) -> Int? {
            let pts = notes[sectionIdx].points
            guard !pts.isEmpty else { return nil }
            guard let raw else { return pts.count - 1 }
            if raw < 0 { return pts.count - 1 }
            let zeroBased = raw - 1
            return (0..<pts.count).contains(zeroBased) ? zeroBased : pts.count - 1
        }

        pushUndoSnapshot()

        withAnimation(.easeInOut(duration: 0.22)) {
            switch edit.operation {
            case .updateHeading:
                guard let sIdx = resolveSectionIndex(edit.sectionIndex), !edit.heading.isEmpty else {
                    _ = undoStack.popLast()
                    showNotice("Could not update heading")
                    return
                }
                notes[sIdx].heading = edit.heading
                newestSectionID = notes[sIdx].id

            case .updatePoint:
                guard let sIdx = resolveSectionIndex(edit.sectionIndex),
                      let pIdx = resolvePointIndex(edit.pointIndex, in: sIdx),
                      (!edit.pointText.isEmpty || edit.diagram != nil) else {
                    _ = undoStack.popLast()
                    showNotice("Could not update point")
                    return
                }
                if let diagram = edit.diagram {
                    notes[sIdx].points[pIdx].diagram = diagram
                    notes[sIdx].points[pIdx].text = ""
                } else {
                    notes[sIdx].points[pIdx].diagram = nil
                    notes[sIdx].points[pIdx].text = edit.pointText
                }
                notes[sIdx].points[pIdx].differentiatedText = edit.differentiatedText
                newestSectionID = notes[sIdx].id
                newestPointID = notes[sIdx].points[pIdx].id

            case .updateSection:
                guard let sIdx = resolveSectionIndex(edit.sectionIndex) else {
                    _ = undoStack.popLast()
                    return
                }
                if !edit.heading.isEmpty {
                    notes[sIdx].heading = edit.heading
                }
                if !edit.pointText.isEmpty {
                    if let pIdx = resolvePointIndex(edit.pointIndex, in: sIdx) {
                        notes[sIdx].points[pIdx].text = edit.pointText
                        notes[sIdx].points[pIdx].differentiatedText = edit.differentiatedText
                        newestPointID = notes[sIdx].points[pIdx].id
                    } else {
                        let newPt = NotePoint(text: edit.pointText, differentiatedText: edit.differentiatedText)
                        notes[sIdx].points.append(newPt)
                        newestPointID = newPt.id
                    }
                }
                newestSectionID = notes[sIdx].id

            case .addPoint:
                guard !edit.pointText.isEmpty else {
                    _ = undoStack.popLast()
                    return
                }
                let newPt = NotePoint(text: edit.pointText, differentiatedText: edit.differentiatedText)
                if let sIdx = resolveSectionIndex(edit.sectionIndex) {
                    notes[sIdx].points.append(newPt)
                    newestSectionID = notes[sIdx].id
                    newestPointID = newPt.id
                    lastAddedTarget = LastAddedTarget(sectionID: notes[sIdx].id, pointID: newPt.id, createdNewSection: false)
                } else {
                    let heading = edit.heading.isEmpty ? "New Heading" : edit.heading
                    let section = ClassroomNote(heading: heading, points: [newPt])
                    notes.append(section)
                    newestSectionID = section.id
                    newestPointID = newPt.id
                    lastAddedTarget = LastAddedTarget(sectionID: section.id, pointID: newPt.id, createdNewSection: true)
                }

            case .addHeading:
                let heading = edit.heading.isEmpty ? "New Heading" : edit.heading
                let pts: [NotePoint] = edit.pointText.isEmpty
                    ? []
                    : [NotePoint(text: edit.pointText, differentiatedText: edit.differentiatedText)]
                let section = ClassroomNote(
                    heading: heading,
                    points: pts,
                    differentiatedHeading: pts.isEmpty ? edit.differentiatedText : ""
                )
                notes.append(section)
                newestSectionID = section.id
                newestPointID = pts.last?.id
                lastAddedTarget = LastAddedTarget(sectionID: section.id, pointID: pts.last?.id, createdNewSection: true)

            case .addDiagram:
                let placeholder = edit.diagram ?? DiagramPlaceholder(shape: .rectangle, label: edit.pointText.isEmpty ? "Student drawing" : edit.pointText)
                let newPt = NotePoint(text: "", differentiatedText: edit.differentiatedText, diagram: placeholder)
                if let sIdx = resolveSectionIndex(edit.sectionIndex) {
                    notes[sIdx].points.append(newPt)
                    newestSectionID = notes[sIdx].id
                    newestPointID = newPt.id
                    lastAddedTarget = LastAddedTarget(sectionID: notes[sIdx].id, pointID: newPt.id, createdNewSection: false)
                } else {
                    let heading = edit.heading.isEmpty ? "Drawing Activity" : edit.heading
                    let section = ClassroomNote(heading: heading, points: [newPt])
                    notes.append(section)
                    newestSectionID = section.id
                    newestPointID = newPt.id
                    lastAddedTarget = LastAddedTarget(sectionID: section.id, pointID: newPt.id, createdNewSection: true)
                }

            case .deletePoint:
                guard let sIdx = resolveSectionIndex(edit.sectionIndex),
                      let pIdx = resolvePointIndex(edit.pointIndex, in: sIdx) else {
                    _ = undoStack.popLast()
                    showNotice("No point to remove")
                    return
                }
                notes[sIdx].points.remove(at: pIdx)
                syncNewestPointersAfterMutation()

            case .deleteHeading:
                guard let sIdx = resolveSectionIndex(edit.sectionIndex) else {
                    _ = undoStack.popLast()
                    showNotice("No heading to remove")
                    return
                }
                notes.remove(at: sIdx)
                syncNewestPointersAfterMutation()

            case .movePoint:
                guard let srcIdx = resolveSectionIndex(edit.sectionIndex),
                      let pIdx = resolvePointIndex(edit.pointIndex, in: srcIdx),
                      let dstIdx = resolveSectionIndex(edit.targetSectionIndex),
                      srcIdx != dstIdx else {
                    _ = undoStack.popLast()
                    showNotice("Could not move point")
                    return
                }
                let pt = notes[srcIdx].points.remove(at: pIdx)
                notes[dstIdx].points.append(pt)
                newestSectionID = notes[dstIdx].id
                newestPointID = pt.id

            case .noChange:
                break
            }
        }

        clampReviewIndex()
        scheduleContextHintsRefresh()
        scheduleAutoSaveNotes()
        showNotice(edit.summaryMessage)
    }

    // MARK: - Board Mutations (Manual & Hover-to-Edit)

    public func addManualBlankNote() {
        let note = ClassroomNote(heading: "New Heading", points: [])
        addNote(note)
        showNotice("Added heading")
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
        let diff = NoteDistiller.compactDifferentiated(from: "Draw: \(placeholder.label)")
        let pt = NotePoint(text: "", differentiatedText: diff, diagram: placeholder)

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
        scheduleAutoSaveNotes()
        showNotice("Undone")
    }

    public func clearBoard() {
        guard !notes.isEmpty else { return }
        pushUndoSnapshot()
        withAnimation(.easeInOut(duration: 0.2)) {
            notes.removeAll()
            newestSectionID = nil
            newestPointID = nil
            lastAddedTarget = nil
            isReviewMode = false
            reviewIndex = 0
            isReviewAnswerRevealed = false
        }
        showNotice("Board cleared")
    }

    public func increaseTextScale() {
        textScale = min(1.6, textScale + 0.1)
    }

    public func decreaseTextScale() {
        textScale = max(0.75, textScale - 0.1)
    }

    public func resetTextScale() {
        textScale = 1.0
    }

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
        guard isReviewMode, !notes.isEmpty else { return }
        guard reviewIndex < notes.count - 1 else { return }
        withAnimation(.easeInOut(duration: 0.22)) {
            reviewIndex += 1
            isReviewAnswerRevealed = false
        }
    }

    public func previousReviewTopic() {
        guard isReviewMode, !notes.isEmpty else { return }
        guard reviewIndex > 0 else { return }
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

    // MARK: - Direct Single-Key Keyboard Shortcuts

    /// Handles modifierless presenter keys while protecting text editing, Settings, sheets, and Board Preview hover.
    /// Returns `true` when the event was consumed (suppressing default macOS beep/focus traversal).
    public func handleDirectKeyDown(_ event: NSEvent, onOpenBoardWindow: () -> Void) -> Bool {
        // Never intercept Command/Control/Option combos (menus, copy/paste, etc.)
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

        if showDiagramSheet {
            return false
        }

        if showControlsOverview {
            if keyCode == 53 || charsRaw == "?" || chars == "/" {
                showControlsOverview = false
                return true
            }
            return false
        }

        // If typing in an NSText / field editor, only intercept Esc to drop focus and re-arm direct keys.
        if keyWindow?.firstResponder is NSText {
            if keyCode == 53 {
                keyWindow?.makeFirstResponder(nil)
                return true
            }
            return false
        }

        // Esc always cancels edit mode or exits review mode even when hovering preview.
        if keyCode == 53 {
            if isListeningForEdit {
                cancelVoiceEditMode()
                return true
            }
            if isReviewMode {
                exitReviewMode()
                return true
            }
            return false
        }

        // When hovering over the Board Preview in Control Centre, leave keys free for manual mouse/text editing.
        if isPointerInBoardPreview, let title = keyWindow?.title, title.contains("Control Centre") {
            return false
        }

        // Review mode presentation navigation
        if isReviewMode {
            switch keyCode {
            case 36, 76: // Return / Enter
                revealOrAdvanceReview()
                return true
            case 49: // Space
                toggleReviewReveal()
                return true
            case 124: // Right arrow
                nextReviewTopic()
                return true
            case 123: // Left arrow
                previousReviewTopic()
                return true
            default:
                break
            }
            if chars == "v" {
                exitReviewMode()
                return true
            }
            if charsRaw == "?" || chars == "/" {
                showControlsOverview.toggle()
                return true
            }
            return false
        }

        // Normal Presenter View / Board View direct keys
        switch keyCode {
        case 36, 76: // Return / Enter -> Note That (or commit voice edit)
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
        if charsRaw == "+" || chars == "=" {
            increaseTextScale()
            return true
        }

        switch chars {
        case "r":
            toggleSession()
            return true
        case "c":
            toggleVoiceEditListening()
            return true
        case "d":
            showDiagramSheet = true
            return true
        case "v":
            toggleReviewMode()
            return true
        case "z":
            undo()
            return true
        case "h":
            toggleShowTakeaways()
            return true
        case "-":
            decreaseTextScale()
            return true
        case "0":
            resetTextScale()
            return true
        case "t":
            cycleTheme()
            return true
        case "f":
            cycleFont()
            return true
        case "b":
            onOpenBoardWindow()
            return true
        default:
            return false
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

    // MARK: - Real-Time Speech -> Multi-Command -> Distill / Scrub / Edit Pipeline

    private func handleSpeechUpdate(_ update: SpeechUpdate) {
        guard listeningState.isActivelyListening else { return }

        // If waiting for a "Let's Change That" spoken instruction, route all speech into the edit draft.
        if isListeningForEdit {
            let combined = (editBufferUtterances + [update.text])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")

            let lower = combined.lowercased()
            if lower.contains("never mind") || lower.contains("nevermind") || lower.contains("cancel edit") {
                cancelVoiceEditMode()
                return
            }

            liveEditInstructionDraft = combined
            if update.isFinal {
                editBufferUtterances.append(update.text)
                liveInProgressText = ""
            } else {
                liveInProgressText = update.text
            }
            scheduleEditCommitOrTimeout(hasContent: !combined.isEmpty)
            return
        }

        if !update.isFinal {
            liveInProgressText = update.text

            if let match = commandDetector.scanLatest(in: update.text),
               match.occurrenceIndex > currentUtteranceConsumedOccurrence {
                volatileTriggerTask?.cancel()
                let capturedText = update.text
                let capturedAt = update.timestamp
                let settleMs: Int = {
                    switch match.command {
                    case .note: return 1050
                    case .scrub: return 450
                    case .edit: return 350
                    }
                }()
                volatileTriggerTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(settleMs))
                    guard let self, !Task.isCancelled else { return }
                    await self.processCommandIfNew(text: capturedText, at: capturedAt, commitEntry: true)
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
                commitEntry: true
            )
            if !hadNewCommand {
                if self.currentUtteranceConsumedOccurrence == 0 {
                    self.transcriptBuffer.append(update.text, at: update.timestamp)
                    self.appendLiveTranscriptEntry(update.text, at: update.timestamp, triggeredNote: false, commandKind: nil)
                } else if let match = self.commandDetector.scanLatest(in: update.text),
                          !match.textAfterPhrase.isEmpty {
                    // Retain words spoken after an already-fired command without re-firing it.
                    self.transcriptBuffer.append(match.textAfterPhrase, at: update.timestamp)
                }
            }
            self.currentUtteranceConsumedOccurrence = 0
        }
    }

    @discardableResult
    private func processCommandIfNew(
        text: String,
        at timestamp: Date,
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
            if commitEntry {
                appendLiveTranscriptEntry(text, at: timestamp, triggeredNote: true, commandKind: .edit)
                liveInProgressText = ""
            }
            enterVoiceEditMode(initialText: match.textAfterPhrase)
            return true

        case .note:
            if !match.textBeforePhrase.isEmpty {
                transcriptBuffer.append(match.textBeforePhrase, at: timestamp)
            }
            let recentContext = transcriptBuffer.recentContext(
                windowSeconds: contextWindowSeconds,
                minimumChars: 28,
                now: timestamp
            )
            transcriptBuffer.markNoteCaptured(at: timestamp)

            if commitEntry {
                appendLiveTranscriptEntry(text, at: timestamp, triggeredNote: true, commandKind: .note)
                liveInProgressText = ""
            }

            await captureAndDistill(
                recentTranscript: recentContext,
                highlightedAfterPhrase: match.textAfterPhrase
            )
            return true
        }
    }

    private func scheduleEditCommitOrTimeout(hasContent: Bool) {
        editCommitTask?.cancel()
        editCommitTask = Task { [weak self] in
            if hasContent {
                try? await Task.sleep(for: .milliseconds(1600))
                guard let self, !Task.isCancelled, self.isListeningForEdit else { return }
                await self.commitVoiceEditInstruction()
            } else {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled, self.isListeningForEdit else { return }
                self.cancelVoiceEditMode()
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

        let snapshotSections = notes
        let currentTitle = lessonTitle

        let distilled = await noteDistiller.distill(
            recentTranscript: recentTranscript,
            highlightedAfterPhrase: highlightedAfterPhrase,
            existingSections: snapshotSections,
            lessonTitle: currentTitle
        )

        transcriptBuffer.markNoteCaptured(at: Date())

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
                showNotice("Added under #\(oneBasedIndex)")
                playChimeIfEnabled()
                return
            }
            // Fall through to creating a new section if index no longer matches
            fallthrough

        case .newSection:
            let newPoint = buildPoint(from: distilled)
            let heading = distilled.heading.isEmpty ? "Classroom Point" : distilled.heading
            let section = ClassroomNote(
                heading: heading,
                points: newPoint.map { [$0] } ?? [],
                differentiatedHeading: newPoint == nil ? distilled.differentiatedText : ""
            )
            addNote(section)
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
