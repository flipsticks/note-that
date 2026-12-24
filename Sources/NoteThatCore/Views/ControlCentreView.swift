import AppKit
import SwiftUI

/// Fullscreen-friendly Teacher's Presenter Control Centre:
/// - Large top presenter deck with separate Session/Mic controls and visible single-key badges.
/// - Three-column main workspace: 2-column live interactive Board Preview (left) + Live Transcript (right).
/// - Hovering into the Board Preview unlocks click-to-type editing; moving out arms direct single-key controls.
public struct ControlCentreView: View {
    @Bindable var controller: ClassroomSessionController
    public let onOpenBoardWindow: () -> Void
    @Environment(\.openSettings) private var openSettings

    @State private var showClearConfirmation = false
    @State private var previewWidth: CGFloat = 760

    public init(
        controller: ClassroomSessionController,
        onOpenBoardWindow: @escaping () -> Void
    ) {
        self.controller = controller
        self.onOpenBoardWindow = onOpenBoardWindow
    }

    private var directKeysDimmed: Bool {
        controller.isPointerInBoardPreview
    }

    public var body: some View {
        VStack(spacing: 0) {
            topPresenterDeck
            Divider()
            statusAlertIfNeeded
            voiceEditBannerIfNeeded

            GeometryReader { geo in
                let targetPreviewWidth = max(560, floor(geo.size.width * 0.69))
                HStack(spacing: 0) {
                    if controller.isReviewMode {
                        reviewPresenterConsole
                            .frame(width: targetPreviewWidth)
                            .frame(maxHeight: .infinity)
                            .onHover { controller.isPointerInBoardPreview = $0 }
                    } else {
                        interactiveBoardPreviewPane
                            .frame(width: targetPreviewWidth)
                            .frame(maxHeight: .infinity)
                            .onHover { controller.isPointerInBoardPreview = $0 }
                    }

                    Divider()

                    liveTranscriptPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 960, minHeight: 560)
        .confirmationDialog(
            "Clear all notes from the board?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear Board", role: .destructive) {
                controller.clearBoard()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $controller.showControlsOverview) {
            ControlsOverviewSheet(controller: controller)
        }
        .sheet(isPresented: $controller.showDiagramSheet) {
            DiagramComposerSheet(controller: controller)
        }
    }

    // MARK: - Fullscreen Presenter Top Deck

    private var topPresenterDeck: some View {
        HStack(spacing: 10) {
            // 1. Session & Mic Controls (separate!)
            HStack(spacing: 8) {
                sessionControlButton
                micPauseButton

                if controller.listeningState.isActivelyListening {
                    MicLevelBar(level: controller.audioLevel)
                        .frame(width: 30, height: 8)
                }

                statusIndicatorCluster
            }

            Divider()
                .frame(height: 30)
                .padding(.horizontal, 2)

            // 2. Core Live Classroom Controls
            HStack(spacing: 7) {
                presenterActionButton(
                    title: "Note",
                    systemImage: "sparkles",
                    keycap: "↩",
                    help: "Capture the latest point (\(controller.wakePhrase))",
                    isDisabled: controller.isAnyProcessingActive || controller.listeningState == .loadingEngine
                ) {
                    controller.triggerManualCapture()
                }

                presenterActionButton(
                    title: "Scrub",
                    systemImage: "delete.left",
                    keycap: "⇥",
                    help: "Remove last captured point or heading (\(controller.scrubPhrase))",
                    isDisabled: controller.notes.isEmpty
                ) {
                    controller.scrubLastCapture()
                }

                presenterActionButton(
                    title: controller.isListeningForEdit ? "Listening…" : "Change",
                    systemImage: "wand.and.stars",
                    keycap: "C",
                    help: "Speak an instant edit (\(controller.editPhrase))",
                    isHighlighted: controller.isListeningForEdit,
                    isDisabled: controller.listeningState == .loadingEngine
                ) {
                    controller.toggleVoiceEditListening()
                }

                presenterActionButton(
                    title: "Draw",
                    systemImage: "rectangle.dashed",
                    keycap: "D",
                    help: "Reserve a blank square, rectangle, or circle for student drawing"
                ) {
                    controller.showDiagramSheet = true
                }

                presenterActionButton(
                    title: controller.isReviewMode ? "Exit Review" : "Review",
                    systemImage: "play.rectangle",
                    keycap: "V",
                    help: "Toggle end-of-lesson recall slides",
                    isHighlighted: controller.isReviewMode,
                    isDisabled: !controller.isReviewMode && controller.notes.isEmpty
                ) {
                    controller.toggleReviewMode()
                }

                presenterActionButton(
                    title: "Undo",
                    systemImage: "arrow.uturn.backward",
                    keycap: "Z",
                    help: "Undo last board change",
                    isDisabled: !controller.canUndo
                ) {
                    controller.undo()
                }
            }

            if let notice = controller.statusNotice {
                Text(notice)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                    .transition(.opacity)
            }

            Spacer(minLength: 6)

            // 3. Appearance, Board Window, Controls Overview & Settings
            HStack(spacing: 6) {
                Button {
                    controller.decreaseTextScale()
                } label: {
                    HStack(spacing: 3) {
                        Text("A−").font(.system(size: 12.5, weight: .semibold))
                        KeycapBadge(label: "-", dimmed: directKeysDimmed)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help("Smaller board text (-)")

                Button {
                    controller.increaseTextScale()
                } label: {
                    HStack(spacing: 3) {
                        Text("A+").font(.system(size: 13, weight: .bold))
                        KeycapBadge(label: "=", dimmed: directKeysDimmed)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help("Larger board text (= / +)")

                Menu {
                    ForEach(BoardTheme.allCases) { scheme in
                        Button {
                            controller.theme = scheme
                        } label: {
                            if controller.theme == scheme {
                                Label(scheme.rawValue, systemImage: "checkmark")
                            } else {
                                Text(scheme.rawValue)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "paintpalette")
                        KeycapBadge(label: "T", dimmed: directKeysDimmed)
                    }
                }
                .menuStyle(.borderedButton)
                .fixedSize()
                .help("Colour scheme: \(controller.theme.rawValue) (press T to cycle)")

                Menu {
                    ForEach(BoardFontStyle.allCases) { font in
                        Button {
                            controller.boardFont = font
                        } label: {
                            if controller.boardFont == font {
                                Label(font.rawValue, systemImage: "checkmark")
                            } else {
                                Text(font.rawValue)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "textformat")
                        KeycapBadge(label: "F", dimmed: directKeysDimmed)
                    }
                }
                .menuStyle(.borderedButton)
                .fixedSize()
                .help("Display font: \(controller.boardFont.rawValue) (press F to cycle)")

                presenterActionButton(
                    title: "Board",
                    systemImage: "macwindow",
                    keycap: "B",
                    help: "Show / focus Projector Board window"
                ) {
                    onOpenBoardWindow()
                }

                Menu {
                    Button(controller.layoutStyle == .cornell ? "Export Cornell Notes (PDF)…" : "Export Notes (PDF)…") {
                        controller.exportPDF()
                    }
                    .disabled(controller.notes.isEmpty)

                    Button("Export Markdown…") {
                        controller.exportMarkdown()
                    }
                    .disabled(controller.notes.isEmpty)

                    Button("Copy Markdown") {
                        controller.copyMarkdown()
                    }
                    .disabled(controller.notes.isEmpty)

                    Divider()

                    Button("Save Transcript…") {
                        controller.exportTranscript()
                    }
                    .disabled(controller.liveTranscriptEntries.isEmpty)

                    Button("Open Saved Notes Folder") {
                        controller.revealSavedNotesFolder()
                    }

                    Divider()

                    Button(controller.showTakeaways ? "Headings Only on Board (H)" : "Show Notes on Board (H)") {
                        controller.toggleShowTakeaways()
                    }

                    Toggle("Differentiated Green Star", isOn: $controller.showDifferentiatedNote)

                    Divider()

                    Button("Clear Board…", role: .destructive) {
                        showClearConfirmation = true
                    }
                    .disabled(controller.notes.isEmpty)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .menuStyle(.borderedButton)
                .fixedSize()
                .help("Export, layout toggles, or clear board")

                presenterActionButton(
                    title: "Controls",
                    systemImage: "keyboard",
                    keycap: "?",
                    help: "Open voice commands and keyboard shortcuts overview"
                ) {
                    controller.showControlsOverview = true
                }

                Button {
                    openSettings()
                } label: {
                    Image(systemName: "gearshape")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Settings (⌘,)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 68)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
    }

    @ViewBuilder
    private var sessionControlButton: some View {
        switch controller.listeningState {
        case .loadingEngine:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Preparing…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)

        case .listening, .paused:
            Button {
                controller.stopSession()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "stop.circle.fill")
                    Text("Stop")
                        .font(.system(size: 13.5, weight: .semibold))
                    KeycapBadge(label: "R", dimmed: directKeysDimmed, inverted: true)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)
            .help("End recording session and clear rolling trigger buffer (R)")

        case .ready, .permissionDenied, .error:
            Button {
                controller.toggleSession()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "record.circle.fill")
                    Text("Start")
                        .font(.system(size: 13.5, weight: .semibold))
                    KeycapBadge(label: "R", dimmed: directKeysDimmed, inverted: true)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(controller.theme.accentColor)
            .controlSize(.large)
            .help("Start classroom listening session (R)")
        }
    }

    @ViewBuilder
    private var micPauseButton: some View {
        let isActive = controller.listeningState.isActivelyListening
        let isPaused = controller.listeningState.isPaused
        Button {
            controller.toggleMicPause()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isActive ? "mic.fill" : (isPaused ? "mic.slash.fill" : "mic"))
                Text(isActive ? "Pause" : (isPaused ? "Resume" : "Mic"))
                    .font(.system(size: 13, weight: .semibold))
                KeycapBadge(label: "Space", dimmed: directKeysDimmed)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .tint(isPaused ? .orange : (isActive ? .green : .secondary))
        .controlSize(.large)
        .disabled(controller.listeningState == .loadingEngine)
        .help(isPaused ? "Resume mic while keeping conversation context (Space)" : "Pause mic without clearing conversation context (Space)")
    }

    private var statusIndicatorCluster: some View {
        HStack(spacing: 5) {
            ProcessingIndicatorLight(
                isOn: controller.isAnyProcessingActive || controller.isListeningForEdit,
                onColor: controller.isListeningForEdit ? .orange : controller.theme.indicatorOnColor,
                offColor: controller.listeningState == .listening ? .green.opacity(0.65) : (controller.listeningState == .paused ? .orange.opacity(0.55) : Color(nsColor: .quaternaryLabelColor)),
                size: 10,
                hideWhenOff: false
            )
            if controller.isProcessingEdit {
                Text("Editing")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.orange)
            } else if controller.isProcessingNote {
                Text("Noting")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            } else if controller.isListeningForEdit {
                Text("Edit…")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.orange)
            } else if controller.listeningState == .paused {
                Text("Paused")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.orange)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: controller.isAnyProcessingActive)
        .help("Orange while processing or listening for an edit; green when mic is live")
    }

    private func presenterActionButton(
        title: String,
        systemImage: String,
        keycap: String,
        help: String,
        isHighlighted: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 12.5, weight: .medium))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                KeycapBadge(label: keycap, dimmed: directKeysDimmed, inverted: isHighlighted)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 5)
        }
        .buttonStyle(.bordered)
        .tint(isHighlighted ? .orange : nil)
        .controlSize(.regular)
        .disabled(isDisabled)
        .help(help)
    }

    // MARK: - Alert & Live Edit Banners

    @ViewBuilder
    private var statusAlertIfNeeded: some View {
        switch controller.listeningState {
        case .permissionDenied:
            HStack(spacing: 10) {
                Image(systemName: "mic.slash")
                Text("Microphone access is off. Enable Note That in System Settings → Privacy & Security → Microphone.")
                    .font(.system(size: 12.5))
                Spacer()
                Button("Open Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.14))

        case .error(let message):
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                Text(message)
                    .font(.system(size: 12.5))
                Spacer()
                Button("Retry") {
                    Task { await controller.bootstrap() }
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.red.opacity(0.14))

        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var voiceEditBannerIfNeeded: some View {
        if controller.isListeningForEdit {
            HStack(spacing: 12) {
                Image(systemName: "wand.and.stars")
                    .foregroundStyle(.orange)
                    .font(.system(size: 15, weight: .semibold))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Listening for edit instruction…")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(controller.liveEditInstructionDraft.isEmpty
                         ? "Speak what to change, e.g. \"change the last heading to Vocabulary\" or \"remove the second point\"."
                         : "\"\(controller.liveEditInstructionDraft)\"")
                        .font(.system(size: 12.5))
                        .foregroundStyle(controller.liveEditInstructionDraft.isEmpty ? .secondary : .primary)
                        .lineLimit(2)
                }

                Spacer()

                Button("Apply ↩") {
                    Task { await controller.commitVoiceEditInstruction() }
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
                .disabled(controller.liveEditInstructionDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("Cancel Esc") {
                    controller.cancelVoiceEditMode()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.orange.opacity(0.13))
            Divider()
        }
    }

    // MARK: - Left Two Columns: Interactive Board Preview (Mirrors Projector Screen)

    private var interactiveBoardPreviewPane: some View {
        VStack(spacing: 0) {
            // Subtle preview status strip (teacher-only chrome)
            HStack(spacing: 10) {
                Image(systemName: controller.isPointerInBoardPreview ? "pencil.line" : "keyboard")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(controller.isPointerInBoardPreview ? controller.theme.accentColor : .secondary)

                Text(controller.isPointerInBoardPreview
                     ? "Edit Mode — Click any heading, note, or drawing box to type"
                     : "Board Preview — Move cursor here to edit · Direct keys armed")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(controller.isPointerInBoardPreview ? .primary : .secondary)

                Spacer()

                Button {
                    controller.addManualBlankNote()
                } label: {
                    Label("Heading", systemImage: "plus")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)
                .help("Add a blank heading directly")

                Button {
                    controller.showDiagramSheet = true
                } label: {
                    Label("Draw Space", systemImage: "rectangle.dashed")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)
                .help("Add a square, rectangle, or circle placeholder")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            // Live mirrored board surface (exact theme + font + ruled paper)
            ZStack {
                RuledPaperBackgroundView(theme: controller.theme, lineSpacing: 28)

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            // Editable Lesson Title header
                            HStack(spacing: 12) {
                                TextField("Lesson title shown on board", text: $controller.lessonTitle)
                                    .textFieldStyle(.plain)
                                    .font(controller.boardFont.titleFont(size: 19))
                                    .foregroundStyle(controller.theme.primaryText)

                                if !controller.notes.isEmpty {
                                    Text("\(controller.notes.count)")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(controller.theme.mutedText)
                                }
                            }
                            .padding(.bottom, 10)

                            Rectangle()
                                .fill(controller.theme.borderRuleColor)
                                .frame(height: controller.theme.isRuledPaper ? 2.0 : 1.25)

                            if controller.notes.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Ready to capture lesson notes")
                                        .font(controller.boardFont.headingFont(size: 22))
                                        .foregroundStyle(controller.theme.primaryText.opacity(0.65))
                                    Text("Click Start (R) and say \"\(controller.wakePhrase)\" after a point, or press Return to capture manually. Say \"\(controller.scrubPhrase)\" (or Tab) to undo the latest point, or \"\(controller.editPhrase)\" (or C) to adjust anything.")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(controller.theme.mutedText)
                                        .lineSpacing(4)
                                }
                                .padding(.top, 28)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                if controller.layoutStyle == .cornell {
                                    previewCornellGrid
                                } else {
                                    previewStandardList
                                }
                            }

                            Spacer(minLength: 80)
                        }
                        .padding(.horizontal, 28)
                        .padding(.top, 22)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: controller.newestPointID) { _, newPointID in
                        if let newPointID {
                            withAnimation(.easeOut(duration: 0.25)) {
                                proxy.scrollTo(newPointID, anchor: .bottom)
                            }
                        } else if let secID = controller.newestSectionID {
                            withAnimation(.easeOut(duration: 0.25)) {
                                proxy.scrollTo(secID, anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .preferredColorScheme(controller.theme.preferredColorScheme)
        }
    }

    private var previewCornellGrid: some View {
        let total = max(360, previewWidth)
        let cueW = floor(total * 0.34)
        let gap: CGFloat = 24
        let dividerT: CGFloat = controller.theme.isRuledPaper ? 2.0 : 1.25
        let notesW = max(160, total - cueW - gap)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Cues & Headings")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(controller.theme.mutedText)
                    .frame(width: cueW, alignment: .leading)

                Rectangle()
                    .fill(controller.theme.borderRuleColor)
                    .frame(width: dividerT, height: 28)
                    .padding(.horizontal, (gap - dividerT) / 2)

                Text("Notes")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(controller.theme.mutedText)
                    .frame(width: notesW, alignment: .leading)
            }

            Rectangle()
                .fill(controller.theme.isRuledPaper ? controller.theme.borderRuleColor.opacity(0.65) : controller.theme.dividerColor)
                .frame(height: 1)

            ForEach(Array(controller.notes.enumerated()), id: \.element.id) { index, note in
                PreviewCornellRow(
                    index: index,
                    totalCount: controller.notes.count,
                    note: note,
                    isNewestSection: note.id == controller.newestSectionID,
                    newestPointID: controller.newestPointID,
                    theme: controller.theme,
                    boardFont: controller.boardFont,
                    showNumbers: controller.showNumbers,
                    showTakeaways: controller.showTakeaways,
                    showDifferentiatedNote: controller.showDifferentiatedNote,
                    cueWidth: cueW,
                    notesWidth: notesW,
                    gap: gap,
                    dividerThickness: dividerT,
                    controller: controller
                )
                .id(note.id)
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if newWidth > 200 {
                previewWidth = newWidth
            }
        }
    }

    private var previewStandardList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(controller.notes.enumerated()), id: \.element.id) { index, note in
                PreviewStandardRow(
                    index: index,
                    totalCount: controller.notes.count,
                    note: note,
                    isNewestSection: note.id == controller.newestSectionID,
                    newestPointID: controller.newestPointID,
                    theme: controller.theme,
                    boardFont: controller.boardFont,
                    showNumbers: controller.showNumbers,
                    showTakeaways: controller.showTakeaways,
                    showDifferentiatedNote: controller.showDifferentiatedNote,
                    controller: controller
                )
                .id(note.id)
            }
        }
        .padding(.top, 12)
    }

    // MARK: - Review Mode Presenter Slide Console

    @ViewBuilder
    private var reviewPresenterConsole: some View {
        if let section = controller.currentReviewSection {
            let safeIdx = min(max(0, controller.reviewIndex), max(0, controller.notes.count - 1))
            VStack(spacing: 0) {
                HStack {
                    Label("Lesson Review Console", systemImage: "play.rectangle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.orange)

                    Text("Topic \(safeIdx + 1) of \(controller.notes.count)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()

                    Spacer()

                    Text(controller.isReviewAnswerRevealed ? "Points Visible on Board" : "Points Hidden on Board")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(controller.isReviewAnswerRevealed ? .green : .orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill((controller.isReviewAnswerRevealed ? Color.green : Color.orange).opacity(0.14))
                        )
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))

                Divider()

                ZStack {
                    RuledPaperBackgroundView(theme: controller.theme, lineSpacing: 30)

                    ScrollView {
                        VStack(spacing: 26) {
                            Text(section.heading)
                                .font(controller.boardFont.headingFont(size: 32))
                                .foregroundStyle(controller.theme.primaryText)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)

                            VStack(alignment: .leading, spacing: 14) {
                                Text(controller.isReviewAnswerRevealed ? "SHOWN ON PROJECTOR" : "TEACHER PREVIEW (HIDDEN FROM STUDENTS)")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .tracking(0.6)
                                    .foregroundStyle(controller.isReviewAnswerRevealed ? .green : controller.theme.mutedText)

                                ForEach(section.points) { point in
                                    if let diagram = point.diagram {
                                        DiagramPlaceholderView(
                                            diagram: diagram,
                                            theme: controller.theme,
                                            boardFont: controller.boardFont,
                                            scale: 0.9,
                                            compact: true
                                        )
                                        .opacity(controller.isReviewAnswerRevealed ? 1.0 : 0.65)
                                    } else {
                                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                                            Text("•")
                                                .foregroundStyle(controller.theme.accentColor)
                                            Text(point.text)
                                                .font(controller.boardFont.takeawayFont(size: 18))
                                                .foregroundStyle(controller.theme.secondaryText.opacity(controller.isReviewAnswerRevealed ? 1.0 : 0.72))
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }

                                if section.points.isEmpty {
                                    Text("No points captured under this heading.")
                                        .font(.system(size: 14))
                                        .foregroundStyle(controller.theme.mutedText)
                                }
                            }
                            .padding(20)
                            .frame(maxWidth: 640, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(controller.isReviewAnswerRevealed ? Color.green.opacity(0.5) : controller.theme.borderRuleColor.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: controller.isReviewAnswerRevealed ? [] : [6, 5]))
                            )
                        }
                        .padding(32)
                        .frame(maxWidth: .infinity)
                    }
                }
                .preferredColorScheme(controller.theme.preferredColorScheme)

                Divider()

                // Big Presenter Slide Navigation Bar
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        Button {
                            controller.previousReviewTopic()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.left")
                                Text("Previous")
                                KeycapBadge(label: "←", dimmed: false)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(safeIdx == 0)

                        Button {
                            controller.toggleReviewReveal()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: controller.isReviewAnswerRevealed ? "eye.slash" : "eye.fill")
                                Text(controller.isReviewAnswerRevealed ? "Hide Points" : "Reveal Points")
                                KeycapBadge(label: "Space", dimmed: false, inverted: !controller.isReviewAnswerRevealed)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(controller.isReviewAnswerRevealed ? .secondary : controller.theme.accentColor)
                        .controlSize(.large)

                        Button {
                            controller.nextReviewTopic()
                        } label: {
                            HStack(spacing: 6) {
                                Text("Next")
                                KeycapBadge(label: "→", dimmed: false)
                                Image(systemName: "arrow.right")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(safeIdx >= controller.notes.count - 1)

                        Spacer()

                        Button {
                            controller.exitReviewMode()
                        } label: {
                            HStack(spacing: 6) {
                                Text("Exit Review")
                                KeycapBadge(label: "V", dimmed: false)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(controller.notes.enumerated()), id: \.element.id) { idx, item in
                                Button {
                                    controller.jumpToReviewTopic(idx)
                                } label: {
                                    Text("\(idx + 1). \(item.heading)")
                                        .font(.system(size: 11.5, weight: idx == safeIdx ? .semibold : .regular))
                                        .lineLimit(1)
                                        .frame(maxWidth: 180)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                }
                                .buttonStyle(.bordered)
                                .tint(idx == safeIdx ? controller.theme.accentColor : nil)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
            }
        }
    }

    // MARK: - Right Column: Live Transcript Pane

    private var liveTranscriptPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Live Transcript")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if !controller.liveTranscriptEntries.isEmpty || !controller.liveInProgressText.isEmpty {
                    HStack(spacing: 10) {
                        if !controller.liveTranscriptEntries.isEmpty {
                            Button("Save…") {
                                controller.exportTranscript()
                            }
                            .font(.system(size: 12))
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                        }

                        Button("Clear") {
                            controller.clearLiveTranscript()
                        }
                        .font(.system(size: 12))
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if controller.liveTranscriptEntries.isEmpty && controller.liveInProgressText.isEmpty {
                            Text(controller.listeningState.isActivelyListening
                                 ? "Listening…"
                                 : (controller.listeningState.isPaused
                                    ? "Mic paused (context kept)."
                                    : "Press Start (R) to see live transcription."))
                                .font(.system(size: 13.5))
                                .foregroundStyle(.tertiary)
                                .padding(.top, 4)
                        } else {
                            ForEach(controller.liveTranscriptEntries) { entry in
                                HStack(alignment: .top, spacing: 8) {
                                    if let kind = entry.commandKind {
                                        Rectangle()
                                            .fill(commandColor(for: kind))
                                            .frame(width: 3)
                                            .padding(.vertical, 2)
                                    }

                                    VStack(alignment: .leading, spacing: 3) {
                                        if let kind = entry.commandKind {
                                            Text(kind.rawValue)
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundStyle(commandColor(for: kind))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 4)
                                                        .fill(commandColor(for: kind).opacity(0.14))
                                                )
                                        }

                                        Text(entry.text)
                                            .font(.custom("Avenir Next", size: 14))
                                            .foregroundStyle(entry.commandKind != nil ? .primary : .secondary)
                                            .lineSpacing(3)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .id(entry.id)
                            }

                            if !controller.liveInProgressText.isEmpty {
                                Text(controller.liveInProgressText)
                                    .font(.custom("Avenir Next", size: 14))
                                    .foregroundStyle(.primary.opacity(0.68))
                                    .lineSpacing(3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id("live-partial")
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: controller.liveTranscriptEntries.count) { _, _ in
                    if let lastID = controller.liveTranscriptEntries.last?.id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
                .onChange(of: controller.liveInProgressText) { _, newVal in
                    if !newVal.isEmpty {
                        proxy.scrollTo("live-partial", anchor: .bottom)
                    }
                }
            }

            Divider()

            // Subtle voice trigger reference + engine badge
            HStack(spacing: 8) {
                Text("\"\(controller.wakePhrase)\" · \"\(controller.scrubPhrase)\" · \"\(controller.editPhrase)\"")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Text(controller.intelligenceStatus.shortLabel)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.55))
    }

    private func commandColor(for kind: TranscriptCommandKind) -> Color {
        switch kind {
        case .note: return controller.theme.indicatorOnColor
        case .scrub: return .red
        case .edit: return .purple
        case .diagram: return .teal
        }
    }
}

// MARK: - Keycap Badge

private struct KeycapBadge: View {
    let label: String
    let dimmed: Bool
    var inverted: Bool = false

    var body: some View {
        Text(label)
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(inverted ? Color.white.opacity(dimmed ? 0.55 : 0.95) : Color.primary.opacity(dimmed ? 0.35 : 0.78))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(inverted ? Color.white.opacity(dimmed ? 0.12 : 0.22) : Color.primary.opacity(dimmed ? 0.04 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(inverted ? Color.white.opacity(0.25) : Color.primary.opacity(dimmed ? 0.08 : 0.18), lineWidth: 0.75)
            )
    }
}

// MARK: - Interactive Preview Rows (Cornell & Standard)

private struct PreviewCornellRow: View {
    let index: Int
    let totalCount: Int
    let note: ClassroomNote
    let isNewestSection: Bool
    let newestPointID: UUID?
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let showNumbers: Bool
    let showTakeaways: Bool
    let showDifferentiatedNote: Bool
    let cueWidth: CGFloat
    let notesWidth: CGFloat
    let gap: CGFloat
    let dividerThickness: CGFloat
    let controller: ClassroomSessionController

    @State private var isHovered = false
    @State private var isEditingHeading = false
    @State private var draftHeading = ""
    @FocusState private var headingFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                    // Cue / Heading Column
                    VStack(alignment: .leading, spacing: 6) {
                        if isEditingHeading {
                            TextField("Heading", text: $draftHeading, axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .font(boardFont.headingFont(size: 16))
                                .focused($headingFocused)
                                .onSubmit { commitHeading() }

                            HStack(spacing: 6) {
                                Button("Save") { commitHeading() }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.mini)
                                Button("Cancel") { isEditingHeading = false }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: showNumbers ? 6 : 0) {
                                if showNumbers {
                                    Text("\(index + 1).")
                                        .font(boardFont.indexFont(size: 14))
                                        .foregroundStyle(isNewestSection ? theme.accentColor : theme.mutedText)
                                }
                                Text(note.heading)
                                    .font(boardFont.headingFont(size: 17))
                                    .foregroundStyle(theme.primaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                draftHeading = note.heading
                                isEditingHeading = true
                                headingFocused = true
                            }
                        }

                        if showDifferentiatedNote && note.points.isEmpty && isNewestSection && !note.differentiatedHeading.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(theme.differentiatedStarColor)
                                Text(note.differentiatedHeading)
                                    .font(boardFont.takeawayFont(size: 12))
                                    .foregroundStyle(theme.differentiatedStarColor)
                            }
                        }

                        if isHovered && !isEditingHeading {
                            HStack(spacing: 4) {
                                Button {
                                    controller.addManualPoint(toSection: note.id)
                                } label: {
                                    Label("Point", systemImage: "plus")
                                        .font(.system(size: 10.5))
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(theme.accentColor)

                                if index > 0 {
                                    Button {
                                        controller.moveNote(id: note.id, direction: -1)
                                    } label: {
                                        Image(systemName: "arrow.up").font(.system(size: 10.5))
                                    }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(theme.mutedText)
                                }

                                if index < totalCount - 1 {
                                    Button {
                                        controller.moveNote(id: note.id, direction: 1)
                                    } label: {
                                        Image(systemName: "arrow.down").font(.system(size: 10.5))
                                    }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(theme.mutedText)
                                }

                                Button(role: .destructive) {
                                    controller.deleteNote(id: note.id)
                                } label: {
                                    Image(systemName: "trash").font(.system(size: 10.5))
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.red.opacity(0.75))
                            }
                            .padding(.top, 2)
                        }
                    }
                    .frame(width: cueWidth, alignment: .leading)
                    .padding(.vertical, 14)

                    // Vertical Cornell divider (red on Ruled Paper)
                    Rectangle()
                        .fill(theme.borderRuleColor)
                        .frame(width: dividerThickness)
                        .padding(.horizontal, (gap - dividerThickness) / 2)

                    // Right Notes Column
                    VStack(alignment: .leading, spacing: 8) {
                        if showTakeaways && !note.points.isEmpty {
                            ForEach(Array(note.points.enumerated()), id: \.element.id) { pIdx, point in
                                EditablePreviewPointRow(
                                    sectionID: note.id,
                                    pointIndex: pIdx,
                                    pointCount: note.points.count,
                                    point: point,
                                    isNewestPoint: point.id == newestPointID,
                                    theme: theme,
                                    boardFont: boardFont,
                                    showDifferentiatedNote: showDifferentiatedNote,
                                    controller: controller
                                )
                                .id(point.id)
                            }
                        } else if isHovered {
                            Button {
                                controller.addManualPoint(toSection: note.id)
                            } label: {
                                Label("Add note point", systemImage: "plus.circle")
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.mutedText)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .frame(width: notesWidth, alignment: .leading)
                    .padding(.vertical, 14)
                }
                .fixedSize(horizontal: false, vertical: true)

            Rectangle()
                .fill(theme.dividerColor.opacity(theme.isRuledPaper ? 0.95 : 0.65))
                .frame(height: 1)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    private func commitHeading() {
        controller.updateHeading(id: note.id, heading: draftHeading)
        isEditingHeading = false
    }
}

private struct PreviewStandardRow: View {
    let index: Int
    let totalCount: Int
    let note: ClassroomNote
    let isNewestSection: Bool
    let newestPointID: UUID?
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let showNumbers: Bool
    let showTakeaways: Bool
    let showDifferentiatedNote: Bool
    let controller: ClassroomSessionController

    @State private var isHovered = false
    @State private var isEditingHeading = false
    @State private var draftHeading = ""
    @FocusState private var headingFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if showNumbers {
                    Text("\(index).")
                        .font(boardFont.indexFont(size: 15))
                        .foregroundStyle(isNewestSection ? theme.accentColor : theme.mutedText)
                }

                if isEditingHeading {
                    TextField("Heading", text: $draftHeading, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .font(boardFont.headingFont(size: 19))
                        .focused($headingFocused)
                        .onSubmit { commitHeading() }
                    Button("Save") { commitHeading() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    Button("Cancel") { isEditingHeading = false }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                } else {
                    Text(note.heading)
                        .font(boardFont.headingFont(size: 21))
                        .foregroundStyle(theme.primaryText)
                        .onTapGesture {
                            draftHeading = note.heading
                            isEditingHeading = true
                            headingFocused = true
                        }
                }

                Spacer()

                if isHovered && !isEditingHeading {
                    HStack(spacing: 5) {
                        Button {
                            controller.addManualPoint(toSection: note.id)
                        } label: {
                            Label("Point", systemImage: "plus").font(.system(size: 11))
                        }
                        if index > 0 {
                            Button { controller.moveNote(id: note.id, direction: -1) } label: {
                                Image(systemName: "arrow.up")
                            }
                        }
                        if index < totalCount - 1 {
                            Button { controller.moveNote(id: note.id, direction: 1) } label: {
                                Image(systemName: "arrow.down")
                            }
                        }
                        Button(role: .destructive) { controller.deleteNote(id: note.id) } label: {
                            Image(systemName: "trash")
                        }
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(theme.mutedText)
                }
            }

            if showTakeaways && !note.points.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(note.points.enumerated()), id: \.element.id) { pIdx, point in
                        EditablePreviewPointRow(
                            sectionID: note.id,
                            pointIndex: pIdx,
                            pointCount: note.points.count,
                            point: point,
                            isNewestPoint: point.id == newestPointID,
                            theme: theme,
                            boardFont: boardFont,
                            showDifferentiatedNote: showDifferentiatedNote,
                            controller: controller
                        )
                        .id(point.id)
                    }
                }
                .padding(.leading, showNumbers ? 24 : 0)
            }

            Rectangle()
                .fill(theme.dividerColor.opacity(0.75))
                .frame(height: 1)
                .padding(.top, 8)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    private func commitHeading() {
        controller.updateHeading(id: note.id, heading: draftHeading)
        isEditingHeading = false
    }
}

private struct EditablePreviewPointRow: View {
    let sectionID: UUID
    let pointIndex: Int
    let pointCount: Int
    let point: NotePoint
    let isNewestPoint: Bool
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let showDifferentiatedNote: Bool
    let controller: ClassroomSessionController

    @State private var isHovered = false
    @State private var isEditing = false
    @State private var draftText = ""
    @State private var draftShape: DiagramShape = .rectangle
    @FocusState private var textFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if isEditing {
                if point.diagram != nil {
                    Picker("Shape", selection: $draftShape) {
                        ForEach(DiagramShape.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 260)
                }

                TextField(point.diagram != nil ? "Drawing instructions" : "Note point", text: $draftText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .font(boardFont.takeawayFont(size: 13.5))
                    .focused($textFocused)
                    .onSubmit { commit() }

                HStack(spacing: 6) {
                    Button("Save") { commit() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    Button("Cancel") { isEditing = false }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
            } else {
                HStack(alignment: .top, spacing: 6) {
                    if let diagram = point.diagram {
                        DiagramPlaceholderView(
                            diagram: diagram,
                            theme: theme,
                            boardFont: boardFont,
                            scale: 0.9,
                            compact: true
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            draftShape = diagram.shape
                            draftText = diagram.label
                            isEditing = true
                            textFocused = true
                        }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text("•")
                                .font(boardFont.headingFont(size: 14))
                                .foregroundStyle(isNewestPoint ? theme.accentColor : theme.mutedText)
                            Text(point.text)
                                .font(boardFont.takeawayFont(size: 14.5))
                                .foregroundStyle(theme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            draftText = point.text
                            isEditing = true
                            textFocused = true
                        }
                    }

                    if isHovered {
                        HStack(spacing: 3) {
                            if pointIndex > 0 {
                                Button {
                                    controller.movePoint(sectionID: sectionID, pointID: point.id, direction: -1)
                                } label: {
                                    Image(systemName: "arrow.up").font(.system(size: 10))
                                }
                            }
                            if pointIndex < pointCount - 1 {
                                Button {
                                    controller.movePoint(sectionID: sectionID, pointID: point.id, direction: 1)
                                } label: {
                                    Image(systemName: "arrow.down").font(.system(size: 10))
                                }
                            }
                            Button(role: .destructive) {
                                controller.deletePoint(sectionID: sectionID, pointID: point.id)
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 10))
                            }
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(theme.mutedText)
                    }
                }
            }

            if showDifferentiatedNote && isNewestPoint && !point.differentiatedText.isEmpty && !isEditing {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.differentiatedStarColor)
                    Text(point.differentiatedText)
                        .font(boardFont.takeawayFont(size: 12.5))
                        .foregroundStyle(theme.differentiatedStarColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, point.diagram == nil ? 13 : 2)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    private func commit() {
        if point.diagram != nil {
            controller.updateDiagramLabel(sectionID: sectionID, pointID: point.id, shape: draftShape, label: draftText)
        } else {
            controller.updatePoint(sectionID: sectionID, pointID: point.id, text: draftText)
        }
        isEditing = false
    }
}

// MARK: - Controls Overview Popup Modal

private struct ControlsOverviewSheet: View {
    @Bindable var controller: ClassroomSessionController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Controls Overview")
                        .font(.system(size: 20, weight: .bold))
                    Text("Direct single-key controls work whenever you aren't editing inside the Board Preview or Settings.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.borderedProminent)
            }

            Divider()

            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Voice Commands")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.secondary)

                    shortcutRow(badge: "\"\(controller.wakePhrase)\"", desc: "Capture point under matching heading (or start a new one)")
                    shortcutRow(badge: "\"\(controller.scrubPhrase)\"", desc: "Remove the last captured point or heading")
                    shortcutRow(badge: "\"\(controller.editPhrase)\"", desc: "Speak an instant edit to headings, points, or drawings")

                    Divider().padding(.vertical, 4)

                    Text("Mouse & Hover Editing")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.secondary)

                    Text("Move your cursor into the Board Preview area to pause direct keys and click any heading, note, or drawing box to type directly. Press Esc or move your cursor out to re-arm single-key controls.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Direct Keyboard Shortcuts")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.secondary)

                    shortcutRow(badge: "↩ Return", desc: "Note That (manual capture)")
                    shortcutRow(badge: "⇥ Tab", desc: "Scrub That (remove last)")
                    shortcutRow(badge: "Space", desc: "Pause / Resume Mic (keeps context)")
                    shortcutRow(badge: "R", desc: "Start / Stop Session")
                    shortcutRow(badge: "C", desc: "Let's Change That (voice edit)")
                    shortcutRow(badge: "D", desc: "Add Drawing Space")
                    shortcutRow(badge: "V", desc: "Enter / Exit Lesson Review")
                    shortcutRow(badge: "Z", desc: "Undo last change")
                    shortcutRow(badge: "H", desc: "Toggle Notes / Headings Only")
                    shortcutRow(badge: "- / =", desc: "Smaller / Larger board text (0 resets)")
                    shortcutRow(badge: "T / F", desc: "Cycle Colour Theme / Font")
                    shortcutRow(badge: "B", desc: "Focus Projector Board window")
                    shortcutRow(badge: "?", desc: "Toggle this Controls Overview")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            HStack(spacing: 14) {
                Text("Review Mode Keys:")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("Space = Reveal / Hide points · ↩ = Reveal or Next · ← / → = Switch topic · V / Esc = Exit")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 720)
    }

    private func shortcutRow(badge: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(badge)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                .frame(minWidth: 102, alignment: .leading)

            Text(desc)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Diagram Space Composer Sheet

private struct DiagramComposerSheet: View {
    @Bindable var controller: ClassroomSessionController
    @Environment(\.dismiss) private var dismiss

    @State private var shape: DiagramShape = .rectangle
    @State private var label: String = ""
    @State private var selectedSectionID: UUID?
    @State private var newHeading: String = "Drawing Activity"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Student Drawing Space")
                .font(.system(size: 18, weight: .bold))

            Text("Reserves a clean blank shape on the board with instructions so students sketch or chart it themselves.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)

            Picker("Shape", selection: $shape) {
                ForEach(DiagramShape.allCases) { item in
                    Label(item.rawValue, systemImage: item.systemImage).tag(item)
                }
            }
            .pickerStyle(.segmented)

            TextField("What should students draw? (e.g. Chart of inflation over time)", text: $label, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)

            Picker("Place under heading", selection: $selectedSectionID) {
                ForEach(controller.notes) { note in
                    Text(note.heading).tag(Optional(note.id))
                }
                Text("New Heading").tag(Optional<UUID>.none)
            }

            if selectedSectionID == nil {
                TextField("Heading title", text: $newHeading)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                DiagramPlaceholderView(
                    diagram: DiagramPlaceholder(
                        shape: shape,
                        label: label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "Your drawing description appears here"
                            : label
                    ),
                    theme: controller.theme,
                    boardFont: controller.boardFont,
                    scale: 0.9,
                    compact: true
                )
                Spacer()
            }
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(controller.theme.canvasColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(controller.theme.dividerColor, lineWidth: 1)
            )

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Insert Drawing Space") {
                    controller.addDiagramPlaceholder(
                        shape: shape,
                        label: label,
                        targetSectionID: selectedSectionID,
                        newHeadingIfNeeded: newHeading
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 480)
        .onAppear {
            selectedSectionID = controller.newestSectionID ?? controller.notes.last?.id
        }
    }
}

private struct MicLevelBar: View {
    let level: Float

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(nsColor: .separatorColor).opacity(0.4))
                Capsule()
                    .fill(Color.green.opacity(0.85))
                    .frame(width: max(4, geo.size.width * CGFloat(min(1, max(0, level)))))
                    .animation(.easeOut(duration: 0.08), value: level)
            }
        }
    }
}
