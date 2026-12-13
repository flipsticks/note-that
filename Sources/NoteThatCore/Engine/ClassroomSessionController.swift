import AppKit
import CoreAudio
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Shared @MainActor session controller driving both the Projector Board window and the Control Centre window.
@MainActor
@Observable
public final class ClassroomSessionController {
    private enum PrefKey {
        static let theme = "notethat.theme"
        static let boardFont = "notethat.boardFont"
        static let layoutStyle = "notethat.layoutStyle"
        static let showTakeaways = "notethat.showTakeaways"
        static let showNumbers = "notethat.showNumbers"
        static let textScale = "notethat.textScale"
        static let wakePhrase = "notethat.wakePhrase"
        static let contextWindow = "notethat.contextWindow"
        static let qualityTier = "notethat.qualityTier"
        static let faithfulness = "notethat.faithfulness"
        static let playCaptureChime = "notethat.playCaptureChime"
        static let customModelPath = "notethat.customModelPath"
        static let autoSaveNotes = "notethat.autoSaveNotes"
        static let autoSaveFolderPath = "notethat.autoSaveFolderPath"
    }

    // MARK: - Board Content (projected to students)
    public var lessonTitle: String {
        didSet {
            scheduleContextHintsRefresh()
            scheduleAutoSaveNotes()
        }
    }
    public var notes: [ClassroomNote] = []
    public var newestNoteID: UUID?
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
    public var textScale: CGFloat {
        didSet { UserDefaults.standard.set(Double(textScale), forKey: PrefKey.textScale) }
    }
    public var playCaptureChime: Bool {
        didSet { UserDefaults.standard.set(playCaptureChime, forKey: PrefKey.playCaptureChime) }
    }

    // MARK: - Listening, Full-Session Transcript & Processing Light State
    public var listeningState: ListeningState = .loadingEngine
    public var isProcessingNote: Bool = false
    public var audioLevel: Float = 0
    /// Full session transcript retained in RAM until the user clears it or quits (asked whether to save on quit).
    public var liveTranscriptEntries: [LiveTranscriptEntry] = []
    public var liveInProgressText: String = ""
    public var intelligenceStatus: IntelligenceEngineStatus = .fallbackOnly("Preparing…")
    public var statusNotice: String?
    public var lastAutoSavedNotesURL: URL?

    // MARK: - Classroom Settings (persisted)
    public var wakePhrase: String {
        didSet {
            UserDefaults.standard.set(wakePhrase, forKey: PrefKey.wakePhrase)
            wakeDetector.updateWakePhrase(wakePhrase)
            scheduleContextHintsRefresh()
        }
    }
    public var contextWindowSeconds: Double {
        didSet {
            UserDefaults.standard.set(contextWindowSeconds, forKey: PrefKey.contextWindow)
            transcriptBuffer.retentionSeconds = max(30, min(90, contextWindowSeconds + 15))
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
    private var undoStack: [[ClassroomNote]] = []
    private let maxUndoDepth = 25
    private var hasUnsavedNotesChanges = false
    private var hasUnsavedTranscriptChanges = false

    // MARK: - Private Pipeline Components
    private let speechEngine = LiveSpeechEngine()
    private let transcriptBuffer = RollingTranscriptBuffer(retentionSeconds: 60)
    private let wakeDetector = WakePhraseDetector(wakePhrase: "note that", cooldownSeconds: 3.2)
    private let noteDistiller = NoteDistiller()

    private var levelPollingTask: Task<Void, Never>?
    private var volatileTriggerTask: Task<Void, Never>?
    private var contextRefreshTask: Task<Void, Never>?
    private var autoSaveTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var didBootstrap = false

    public init() {
        let ud = UserDefaults.standard
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM"
        self.lessonTitle = "Lesson Notes — \(formatter.string(from: Date()))"

        self.theme = BoardTheme(rawValue: ud.string(forKey: PrefKey.theme) ?? "") ?? .whiteboard
        self.boardFont = BoardFontStyle(rawValue: ud.string(forKey: PrefKey.boardFont) ?? "") ?? .serif
        self.layoutStyle = NoteLayoutStyle(rawValue: ud.string(forKey: PrefKey.layoutStyle) ?? "") ?? .cornell
        self.showTakeaways = ud.object(forKey: PrefKey.showTakeaways) as? Bool ?? true
        self.showNumbers = ud.object(forKey: PrefKey.showNumbers) as? Bool ?? true
        let savedScale = ud.double(forKey: PrefKey.textScale)
        self.textScale = savedScale > 0 ? CGFloat(min(1.6, max(0.75, savedScale))) : 1.0
        self.playCaptureChime = ud.object(forKey: PrefKey.playCaptureChime) as? Bool ?? false

        let savedWake = ud.string(forKey: PrefKey.wakePhrase) ?? "note that"
        self.wakePhrase = savedWake
        let savedWindow = ud.double(forKey: PrefKey.contextWindow)
        self.contextWindowSeconds = savedWindow > 0 ? min(75, max(25, savedWindow)) : 45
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

        wakeDetector.updateWakePhrase(savedWake)
        transcriptBuffer.retentionSeconds = max(30, min(90, self.contextWindowSeconds + 15))
        refreshMicrophones()
    }

    public var canUndo: Bool {
        !undoStack.isEmpty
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

    /// Invoked on `NSApplicationDelegate.applicationShouldTerminate(_:)`:
    /// 1. If `autoSaveNotes` is on, automatically saves the lesson's PDF + Markdown.
    /// 2. Prompts cleanly before quitting if there are unsaved notes (when auto-save is off)
    ///    and/or an unsaved session transcript in RAM.
    public func handleApplicationShouldTerminate() -> NSApplication.TerminateReply {
        autoSaveTask?.cancel()
        if autoSaveNotes && !notes.isEmpty {
            autoSaveCurrentNotesNow()
        }

        // Flush any in-progress live line into the session transcript before asking
        let pendingLive = liveInProgressText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pendingLive.isEmpty {
            appendLiveTranscriptEntry(pendingLive, at: Date(), triggeredNote: false)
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
        if newTier == .highQuality && contextWindowSeconds < 60 {
            contextWindowSeconds = 60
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
                await stopListeningAsync()
                await startListening()
            }
        }
    }

    // MARK: - Listening Controls

    public func toggleListening() {
        if listeningState.isActivelyListening {
            stopListening()
        } else {
            Task { await startListening() }
        }
    }

    public func startListening() async {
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
                        await self.stopListeningAsync()
                        self.listeningState = .error(message)
                    }
                }
            )
            listeningState = .listening
            startLevelPolling()
        } catch {
            listeningState = .error(error.localizedDescription)
        }
    }

    public func stopListening() {
        Task { await stopListeningAsync() }
    }

    private func stopListeningAsync() async {
        volatileTriggerTask?.cancel()
        volatileTriggerTask = nil
        levelPollingTask?.cancel()
        levelPollingTask = nil
        audioLevel = 0

        // Preserve any spoken partial line in the session transcript before pausing
        let trailing = liveInProgressText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trailing.isEmpty {
            appendLiveTranscriptEntry(trailing, at: Date(), triggeredNote: false)
            liveInProgressText = ""
        }

        await speechEngine.stop()
        // Clear the wake-trigger rolling window on pause, while keeping the full session transcript in RAM until quit
        transcriptBuffer.clear()
        wakeDetector.resetCooldown()

        if case .error = listeningState { return }
        if listeningState != .loadingEngine && listeningState != .permissionDenied {
            listeningState = .ready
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

    // MARK: - Manual Capture & Board Actions

    public func triggerManualCapture() {
        Task {
            let liveTail = liveInProgressText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !liveTail.isEmpty {
                transcriptBuffer.append(liveTail, at: Date())
                appendLiveTranscriptEntry(liveTail, at: Date(), triggeredNote: true)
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

    public func addManualBlankNote() {
        addNote(ClassroomNote(heading: "New Heading", takeaway: ""))
        showNotice("Added heading")
    }

    public func addNote(_ note: ClassroomNote) {
        pushUndoSnapshot()
        withAnimation(.easeOut(duration: 0.28)) {
            notes.append(note)
            newestNoteID = note.id
        }
        scheduleAutoSaveNotes()
    }

    public func updateNote(id: UUID, heading: String, takeaway: String) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        let cleanHeading = heading.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTakeaway = takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
        guard notes[idx].heading != cleanHeading || notes[idx].takeaway != cleanTakeaway else { return }
        pushUndoSnapshot()
        notes[idx].heading = cleanHeading.isEmpty ? "Untitled" : cleanHeading
        notes[idx].takeaway = cleanTakeaway
        scheduleAutoSaveNotes()
    }

    public func deleteNote(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        withAnimation(.easeInOut(duration: 0.2)) {
            notes.remove(at: idx)
            if newestNoteID == id {
                newestNoteID = notes.last?.id
            }
        }
        scheduleAutoSaveNotes()
        showNotice("Removed note")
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

    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            notes = previous
            newestNoteID = notes.last?.id
        }
        scheduleAutoSaveNotes()
        showNotice("Undone")
    }

    public func clearBoard() {
        guard !notes.isEmpty else { return }
        pushUndoSnapshot()
        withAnimation(.easeInOut(duration: 0.2)) {
            notes.removeAll()
            newestNoteID = nil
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
            layoutStyle: layoutStyle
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
            layoutStyle: layoutStyle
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

    // MARK: - Real-Time Speech -> Wake -> Distill Pipeline

    private func handleSpeechUpdate(_ update: SpeechUpdate) {
        guard listeningState.isActivelyListening else { return }

        if !update.isFinal {
            liveInProgressText = update.text

            if wakeDetector.containsPhrase(in: update.text) {
                volatileTriggerTask?.cancel()
                let capturedText = update.text
                let capturedAt = update.timestamp
                volatileTriggerTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(240))
                    guard let self, !Task.isCancelled else { return }
                    await self.processWakeTriggerIfMatched(text: capturedText, at: capturedAt, commitEntry: true)
                }
            }
            return
        }

        volatileTriggerTask?.cancel()
        volatileTriggerTask = nil
        liveInProgressText = ""

        Task { [weak self] in
            guard let self else { return }
            let triggered = await self.processWakeTriggerIfMatched(
                text: update.text,
                at: update.timestamp,
                commitEntry: true
            )
            if !triggered {
                self.transcriptBuffer.append(update.text, at: update.timestamp)
                self.appendLiveTranscriptEntry(update.text, at: update.timestamp, triggeredNote: false)
            }
        }
    }

    @discardableResult
    private func processWakeTriggerIfMatched(
        text: String,
        at timestamp: Date,
        commitEntry: Bool
    ) async -> Bool {
        guard let match = wakeDetector.detect(in: text, now: timestamp) else {
            return false
        }

        if !match.textBeforePhrase.isEmpty {
            transcriptBuffer.append(match.textBeforePhrase, at: timestamp)
        }
        let recentContext = transcriptBuffer.recentContext(
            windowSeconds: contextWindowSeconds,
            now: timestamp
        )
        transcriptBuffer.markNoteCaptured(at: timestamp)

        if commitEntry {
            appendLiveTranscriptEntry(text, at: timestamp, triggeredNote: true)
            liveInProgressText = ""
        }

        await captureAndDistill(
            recentTranscript: recentContext,
            highlightedAfterPhrase: match.textAfterPhrase
        )
        return true
    }

    private func appendLiveTranscriptEntry(_ text: String, at timestamp: Date, triggeredNote: Bool) {
        if let last = liveTranscriptEntries.last,
           last.text == text,
           abs(timestamp.timeIntervalSince(last.timestamp)) < 3.0 {
            return
        }
        liveTranscriptEntries.append(
            LiveTranscriptEntry(text: text, timestamp: timestamp, triggeredNote: triggeredNote)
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

        let existingHeadings = notes.map(\.heading)
        let currentTitle = lessonTitle

        let distilled = await noteDistiller.distill(
            recentTranscript: recentTranscript,
            highlightedAfterPhrase: highlightedAfterPhrase,
            existingHeadings: existingHeadings,
            lessonTitle: currentTitle
        )

        transcriptBuffer.markNoteCaptured(at: Date())

        let note = ClassroomNote(
            heading: distilled.heading,
            takeaway: distilled.takeaway
        )
        addNote(note)

        if playCaptureChime, let sound = NSSound(named: NSSound.Name("Tink")) {
            sound.volume = 0.35
            sound.play()
        }
    }

    private func currentContextualHints() -> [String] {
        var hints: [String] = [wakePhrase, wakePhrase.capitalized]
        let topicWords = lessonTitle
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 4 }
        hints.append(contentsOf: topicWords.prefix(12))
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
        undoStack.append(notes)
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst(undoStack.count - maxUndoDepth)
        }
    }
}
