import AppKit
import SwiftUI

/// Streamlined Teacher's Presenter Control Centre:
/// - Decluttered top bar focusing on active classroom buttons (Start/Stop, Pause/Resume, Note, Scrub, Change, Draw, New Topic, Review, Undo).
/// - All display preferences tucked cleanly into a single `Display` dropdown menu on the right.
/// - Three-column main workspace: 2-column row-aligned interactive Board Preview (pinned title) + Live Transcript with Context Window Meter.
public struct ControlCentreView: View {
    @Bindable var controller: ClassroomSessionController
    public let onOpenBoardWindow: () -> Void
    @Environment(\.openSettings) private var openSettings

    @State private var showClearConfirmation = false
    @State private var previewViewportWidth: CGFloat = 760
    @State private var previewViewportHeight: CGFloat = 560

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

    private var previewBodySize: CGFloat { 14.5 }
    private var previewHeadingSize: CGFloat { 16.5 }
    private var previewRowHeight: CGFloat {
        controller.boardFont.ruledRowHeight(bodySize: previewBodySize, headingSize: previewHeadingSize)
    }

    private var previewHorizontalPadding: CGFloat { 26 }
    private var previewEffectiveWidth: CGFloat {
        max(360, previewViewportWidth - previewHorizontalPadding * 2)
    }
    private var previewCornellGap: CGFloat { 24 }
    private var previewDividerThickness: CGFloat { controller.theme.isRuledPaper ? 2.0 : 1.25 }
    private var previewCueWidth: CGFloat { floor(previewEffectiveWidth * 0.34) }
    private var previewNotesWidth: CGFloat { max(160, previewEffectiveWidth - previewCueWidth - previewCornellGap) }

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
        .sheet(isPresented: $controller.showVocabSheet) {
            VocabComposerSheet(controller: controller)
        }
    }

    // MARK: - Streamlined Presenter Top Deck

    private var topPresenterDeck: some View {
        HStack(spacing: 10) {
            // 1. Separate Session & Mic Controls
            HStack(spacing: 8) {
                sessionControlButton
                micPauseButton

                if controller.listeningState.isActivelyListening {
                    MicLevelBar(level: controller.audioLevel)
                        .frame(width: 28, height: 8)
                }

                statusIndicatorCluster
            }

            Divider()
                .frame(height: 30)
                .padding(.horizontal, 2)

            // 2. Active Note-Taking Controls Only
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
                    help: "Single or multi-action voice edit (\(controller.editPhrase))",
                    isHighlighted: controller.isListeningForEdit,
                    isDisabled: controller.listeningState == .loadingEngine
                ) {
                    controller.toggleVoiceEditListening()
                }

                presenterActionButton(
                    title: "Draw",
                    systemImage: "rectangle.dashed",
                    keycap: "D",
                    help: "Insert a drawing space (\(controller.drawPhrase))"
                ) {
                    controller.showDiagramSheet = true
                }

                presenterActionButton(
                    title: "Vocab",
                    systemImage: "book.closed",
                    keycap: "W",
                    help: "Capture or add a vocabulary word and definition (\(controller.vocabPhrase))",
                    isHighlighted: controller.pendingVocabCapture
                ) {
                    controller.triggerManualVocabCapture()
                }

                presenterActionButton(
                    title: "New Topic",
                    systemImage: "plus.rectangle.on.folder",
                    keycap: "N",
                    help: "Start a new heading (\(controller.newTopicPhrase))",
                    isHighlighted: controller.pendingForceNewHeading
                ) {
                    controller.startNewTopicManual()
                }

                presenterActionButton(
                    title: controller.isReviewMode ? "Exit" : "Review",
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
                    .truncationMode(.tail)
                    .frame(maxWidth: 155, alignment: .leading)
                    .layoutPriority(-1)
                    .padding(.horizontal, 4)
                    .transition(.opacity)
            }

            Spacer(minLength: 6)

            // 3. Compact Right Utilities (Update pill, single Display submenu, Board, Export, Controls, Settings)
            HStack(spacing: 6) {
                if let release = controller.updater.availableRelease {
                    Button {
                        Task { await controller.updater.installAvailableUpdate() }
                    } label: {
                        Label("Update v\(release.version)", systemImage: "arrow.down.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .controlSize(.small)
                    .help("Download and install Note That v\(release.version)")
                }

                // Single consolidated Display Settings submenu
                Menu {
                    Section("Text Size") {
                        Button("Larger Text (⌘+)") { controller.increaseTextScale() }
                        Button("Smaller Text (⌘−)") { controller.decreaseTextScale() }
                        Button("Reset Size (⌘0)") { controller.resetTextScale() }
                    }

                    Menu("Colour Scheme (\(controller.theme.rawValue))") {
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
                    }

                    Menu("Display Font (\(controller.boardFont.rawValue))") {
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
                    }

                    Menu("Layout (\(controller.layoutStyle.rawValue))") {
                        ForEach(NoteLayoutStyle.allCases) { style in
                            Button {
                                controller.layoutStyle = style
                            } label: {
                                if controller.layoutStyle == style {
                                    Label(style.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(style.rawValue)
                                }
                            }
                        }
                    }

                    Menu("Heading Mode") {
                        ForEach(HeadingGroupingMode.allCases) { mode in
                            Button {
                                controller.headingGroupingMode = mode
                            } label: {
                                if controller.headingGroupingMode == mode {
                                    Label(mode.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(mode.rawValue)
                                }
                            }
                        }
                    }

                    Menu("Wording Style (\(controller.faithfulness.rawValue))") {
                        ForEach(NoteFaithfulness.allCases) { style in
                            Button {
                                controller.setFaithfulness(style)
                            } label: {
                                if controller.faithfulness == style {
                                    Label(style.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(style.rawValue)
                                }
                            }
                        }
                    }

                    Divider()

                    Toggle("Show Notes Under Headings", isOn: $controller.showTakeaways)
                    Toggle("Numbered Headings", isOn: $controller.showNumbers)
                    Toggle("Differentiated Green Star", isOn: $controller.showDifferentiatedNote)

                    Divider()

                    Button("Toggle Presenter Full Screen") {
                        controller.toggleControlCentreFullScreen()
                    }
                    Button("Toggle Projector Board Full Screen") {
                        controller.toggleProjectorBoardFullScreen()
                    }
                } label: {
                    Label("Display", systemImage: "paintbrush")
                        .font(.system(size: 12, weight: .medium))
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .fixedSize()
                .help("Theme, font, text size, layout, heading mode, and full screen")

                Button {
                    onOpenBoardWindow()
                } label: {
                    Image(systemName: "macwindow")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Show / focus Projector Board window (B)")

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

                    Button("Check for Updates…") {
                        Task { await controller.updater.checkForUpdates(silent: false) }
                    }

                    Divider()

                    Button("Clear Board…", role: .destructive) {
                        showClearConfirmation = true
                    }
                    .disabled(controller.notes.isEmpty)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .fixedSize()
                .help("Export, updates, or clear board")

                Button {
                    controller.showControlsOverview = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "keyboard")
                        KeycapBadge(label: "?", dimmed: directKeysDimmed)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Controls overview popup (?)")

                Button {
                    openSettings()
                } label: {
                    Image(systemName: "gearshape")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help("Settings (⌘,)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(minHeight: 64)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .fixedSize(horizontal: true, vertical: false)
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
        if case .listeningForEdit(_, let hasTrailing) = controller.voiceMode {
            HStack(spacing: 12) {
                Image(systemName: "wand.and.stars")
                    .foregroundStyle(.orange)
                    .font(.system(size: 15, weight: .semibold))

                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.liveEditInstructionDraft.isEmpty && hasTrailing
                         ? "Speak your edit instruction now — or pause to apply what you just said"
                         : "Listening for edit instruction… (waits briefly after you finish speaking)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(controller.liveEditInstructionDraft.isEmpty
                         ? "e.g. \"move point 1.2 to heading 2 and remove note 2.1\", \"combine them under the same heading\", or \"remove the last point\""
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
                .disabled(controller.liveEditInstructionDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasTrailing)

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

    // MARK: - Left Two Columns: Pinned Title + Row-Aligned Interactive Board Preview

    private var interactiveBoardPreviewPane: some View {
        let Rp = previewRowHeight
        return VStack(spacing: 0) {
            // Subtle teacher-only status strip
            HStack(spacing: 10) {
                Image(systemName: controller.isPointerInBoardPreview ? "pencil.line" : "keyboard")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(controller.isPointerInBoardPreview ? controller.theme.accentColor : .secondary)

                Text(controller.isPointerInBoardPreview
                     ? "Edit Mode — Click any heading, note, or drawing box to type"
                     : "Board Preview — Hover here to edit · Direct keys armed")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(controller.isPointerInBoardPreview ? .primary : .secondary)

                if controller.pendingVocabCapture {
                    Text("Next remark → Vocab")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.72, green: 0.48, blue: 0.04))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.yellow.opacity(0.24)))
                }

                if controller.pendingForceNewHeading {
                    Text("Next note → new heading")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.orange.opacity(0.14)))
                }

                Spacer()

                Button {
                    controller.addManualBlankNote()
                } label: {
                    Label("Heading", systemImage: "plus")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)

                Button {
                    controller.showVocabSheet = true
                } label: {
                    Label("Vocab", systemImage: "book.closed")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)

                Button {
                    controller.showDiagramSheet = true
                } label: {
                    Label("Draw Space", systemImage: "rectangle.dashed")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            // PINNED LESSON TITLE & CORNELL COLUMN HEADERS (stays fixed while notes scroll!)
            VStack(spacing: 0) {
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
                .padding(.horizontal, previewHorizontalPadding)
                .padding(.top, 14)
                .padding(.bottom, 10)

                Rectangle()
                    .fill(controller.theme.borderRuleColor)
                    .frame(height: controller.theme.isRuledPaper ? 2.0 : 1.25)
                    .padding(.horizontal, previewHorizontalPadding)

                if controller.layoutStyle == .cornell {
                    HStack(spacing: 0) {
                        Text("Headings")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(controller.theme.mutedText)
                            .frame(width: previewCueWidth, alignment: .leading)

                        Rectangle()
                            .fill(controller.theme.borderRuleColor)
                            .frame(width: previewDividerThickness, height: 26)
                            .padding(.horizontal, (previewCornellGap - previewDividerThickness) / 2)

                        Text("Notes")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(controller.theme.mutedText)
                            .frame(width: previewNotesWidth, alignment: .leading)
                    }
                    .padding(.horizontal, previewHorizontalPadding)

                    Rectangle()
                        .fill(controller.theme.isRuledPaper ? controller.theme.borderRuleColor.opacity(0.65) : controller.theme.dividerColor)
                        .frame(height: 1)
                        .padding(.horizontal, previewHorizontalPadding)
                }
            }
            .frame(maxWidth: .infinity)
            .background(controller.theme.canvasColor)

            // SCROLLING ROW-ALIGNED PREVIEW SURFACE
            ScrollViewReader { proxy in
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        RuledPaperBackgroundView(
                            theme: controller.theme,
                            lineSpacing: Rp,
                            drawRows: controller.theme.isRuledPaper
                        )
                        .frame(maxWidth: .infinity, minHeight: max(previewViewportHeight - 80, Rp * 16))

                        Group {
                            if controller.notes.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Ready to capture lesson notes")
                                        .font(controller.boardFont.headingFont(size: 20))
                                        .foregroundStyle(controller.theme.primaryText.opacity(0.65))
                                    Text("Click Start (R) and say \"\(controller.wakePhrase)\" after a point, \"\(controller.vocabPhrase)\" for a bold vocabulary word and definition, \"\(controller.drawPhrase)\" for a drawing box, \"\(controller.newTopicPhrase)\" for a new heading, \"\(controller.scrubPhrase)\" to remove the last item, or \"\(controller.editPhrase)\" for single or multi-action edits.")
                                        .font(.system(size: 13))
                                        .foregroundStyle(controller.theme.mutedText)
                                        .lineSpacing(4)
                                }
                                .padding(.top, Rp)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else if controller.layoutStyle == .cornell {
                                previewCornellGrid(rowHeight: Rp)
                            } else {
                                previewStandardList(rowHeight: Rp)
                            }
                        }
                        .frame(width: previewEffectiveWidth, alignment: .leading)
                        .padding(.horizontal, previewHorizontalPadding)
                        .padding(.bottom, Rp * 2)
                        .frame(maxWidth: .infinity, minHeight: max(previewViewportHeight - 80, Rp * 16), alignment: .top)
                        .background(alignment: .top) {
                            if controller.layoutStyle == .cornell && !controller.notes.isEmpty {
                                HStack(spacing: 0) {
                                    Color.clear.frame(width: previewCueWidth)
                                    Rectangle()
                                        .fill(controller.theme.borderRuleColor)
                                        .frame(width: previewDividerThickness)
                                        .padding(.horizontal, (previewCornellGap - previewDividerThickness) / 2)
                                    Color.clear.frame(width: previewNotesWidth)
                                }
                                .frame(width: previewEffectiveWidth)
                                .frame(maxHeight: .infinity)
                                .allowsHitTesting(false)
                            }
                        }
                    }
                }
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { newSize in
                    if newSize.width > 200 { previewViewportWidth = newSize.width }
                    if newSize.height > 120 { previewViewportHeight = newSize.height }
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
            .preferredColorScheme(controller.theme.preferredColorScheme)
        }
    }

    private func previewCornellGrid(rowHeight Rp: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(controller.notes.enumerated()), id: \.element.id) { index, note in
                PreviewCornellRow(
                    index: index,
                    totalCount: controller.notes.count,
                    note: note,
                    isNewestSection: note.id == controller.newestSectionID,
                    newestPointID: controller.newestPointID,
                    theme: controller.theme,
                    boardFont: controller.boardFont,
                    headingSize: previewHeadingSize,
                    bodySize: previewBodySize,
                    rowHeight: Rp,
                    showNumbers: controller.showNumbers,
                    showTakeaways: controller.showTakeaways,
                    showDifferentiatedNote: controller.showDifferentiatedNote,
                    cueWidth: previewCueWidth,
                    notesWidth: previewNotesWidth,
                    gap: previewCornellGap,
                    controller: controller
                )
                .id(note.id)
            }
        }
    }

    private func previewStandardList(rowHeight Rp: CGFloat) -> some View {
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
                    headingSize: previewHeadingSize + 2,
                    bodySize: previewBodySize,
                    rowHeight: Rp,
                    maxContentWidth: previewEffectiveWidth,
                    showNumbers: controller.showNumbers,
                    showTakeaways: controller.showTakeaways,
                    showDifferentiatedNote: controller.showDifferentiatedNote,
                    controller: controller
                )
                .id(note.id)
            }
        }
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
                            VStack(spacing: 8) {
                                if section.isVocabulary {
                                    Text("VOCABULARY")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .tracking(0.9)
                                        .foregroundStyle(controller.theme.vocabHighlightBorder)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(controller.theme.vocabHighlightFill))
                                }
                                Text(section.heading)
                                    .font(section.isVocabulary
                                          ? controller.boardFont.vocabHeadingFont(size: 32)
                                          : controller.boardFont.headingFont(size: 32))
                                    .fontWeight(section.isVocabulary ? .bold : .regular)
                                    .foregroundStyle(controller.theme.primaryText)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, section.isVocabulary ? 12 : 0)
                                    .padding(.vertical, section.isVocabulary ? 4 : 0)
                                    .background {
                                        if section.isVocabulary {
                                            RoundedRectangle(cornerRadius: 8)
                                                .fill(controller.theme.vocabHighlightFill)
                                        }
                                    }
                            }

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
                                            compact: true,
                                            rowHeight: previewRowHeight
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

    // MARK: - Right Column: Live Transcript + Collapsible AI Context Window Meter

    private var liveTranscriptPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Live Transcript")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        controller.showContextMeter.toggle()
                    }
                } label: {
                    Label("Context", systemImage: "gauge.with.dots.needle.33percent")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .tint(controller.showContextMeter ? controller.theme.accentColor : nil)
                .controlSize(.mini)
                .help("Show or hide local AI context window consumption")

                if !controller.liveTranscriptEntries.isEmpty || !controller.liveInProgressText.isEmpty {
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
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            if controller.showContextMeter {
                Divider()
                contextWindowMeterCard
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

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

            // Voice trigger strip + engine & context capacity indicator
            HStack(spacing: 8) {
                Text("\"\(controller.wakePhrase)\" · \"\(controller.vocabPhrase)\" · \"\(controller.scrubPhrase)\" · \"\(controller.editPhrase)\" · \"\(controller.drawPhrase)\" · \"\(controller.newTopicPhrase)\"")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Text("\(controller.intelligenceStatus.shortLabel) · \(controller.resolvedContextCapacityTokens / 1024)K")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.55))
    }

    private var contextWindowMeterCard: some View {
        let m = controller.contextMetrics
        let pct = Int(round(m.utilization * 100))
        let barColor: Color = m.utilization > 0.85 ? .red : (m.utilization > 0.65 ? .orange : .blue)

        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(m.usedTokens) / \(m.maxContextTokens) tokens (\(pct)%)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()

                Text(m.isExactFromModel ? "exact" : "est.")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(m.isExactFromModel ? .green : .secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill((m.isExactFromModel ? Color.green : Color.secondary).opacity(0.14)))

                Spacer()

                Text("\(m.remainingTokens) free")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(4, geo.size.width * CGFloat(m.utilization)))
                        .animation(.easeOut(duration: 0.25), value: m.utilization)
                }
            }
            .frame(height: 6)

            HStack(spacing: 8) {
                Text("Sys \(m.systemTokens) · Board \(m.boardTokens) · Speech \(m.transcriptTokens)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)

                Spacer()

                HStack(spacing: 3) {
                    ForEach(ContextCapacityPreset.allCases) { preset in
                        Button(preset == .auto ? "Auto" : preset.rawValue) {
                            controller.setContextCapacityPreset(preset)
                        }
                        .font(.system(size: 9.5, weight: controller.contextCapacityPreset == preset ? .bold : .medium))
                        .buttonStyle(.bordered)
                        .tint(controller.contextCapacityPreset == preset ? .blue : nil)
                        .controlSize(.mini)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    private func commandColor(for kind: TranscriptCommandKind) -> Color {
        switch kind {
        case .note: return controller.theme.indicatorOnColor
        case .scrub: return .red
        case .edit: return .purple
        case .diagram: return .teal
        case .vocab: return Color(red: 0.80, green: 0.56, blue: 0.05)
        case .newTopic: return .blue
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
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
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
            .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - Interactive Row-Aligned Preview Rows (Cornell & Standard)

private struct PreviewCornellRow: View {
    let index: Int
    let totalCount: Int
    let note: ClassroomNote
    let isNewestSection: Bool
    let newestPointID: UUID?
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let headingSize: CGFloat
    let bodySize: CGFloat
    let rowHeight: CGFloat
    let showNumbers: Bool
    let showTakeaways: Bool
    let showDifferentiatedNote: Bool
    let cueWidth: CGFloat
    let notesWidth: CGFloat
    let gap: CGFloat
    let controller: ClassroomSessionController

    @State private var isHovered = false
    @State private var isEditingHeading = false
    @State private var draftHeading = ""
    @FocusState private var headingFocused: Bool

    var body: some View {
        let headNatH = note.isVocabulary
            ? boardFont.measuredVocabHeadingLineHeight(size: headingSize)
            : boardFont.measuredHeadingLineHeight(size: headingSize)
        let hGap = max(0, rowHeight - headNatH)
        let hTopPad = max(0, hGap - 2)
        let omitBullet = note.isVocabulary && note.points.count == 1 && note.points.first?.diagram == nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                // Cue / Headings Column
                VStack(alignment: .leading, spacing: 0) {
                    if isEditingHeading {
                        TextField(note.isVocabulary ? "Vocabulary word" : "Heading", text: $draftHeading, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .font(note.isVocabulary ? boardFont.vocabHeadingFont(size: headingSize) : boardFont.headingFont(size: headingSize))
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
                        .padding(.top, 4)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: showNumbers ? 6 : 0) {
                            if showNumbers {
                                Text("\(index + 1).")
                                    .font(boardFont.indexFont(size: headingSize * 0.85))
                                    .foregroundStyle(isNewestSection ? theme.accentColor : theme.mutedText)
                            }
                            if note.isVocabulary {
                                Text(note.heading)
                                    .font(boardFont.vocabHeadingFont(size: headingSize))
                                    .fontWeight(.bold)
                                    .foregroundStyle(theme.primaryText)
                                    .lineSpacing(hGap)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.leading, 8)
                                    .padding(.trailing, 6)
                                    .background {
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(theme.vocabHighlightFill)
                                            .overlay(alignment: .leading) {
                                                RoundedRectangle(cornerRadius: 2)
                                                    .fill(theme.vocabHighlightBorder)
                                                    .frame(width: 2.5)
                                            }
                                    }
                            } else {
                                Text(note.heading)
                                    .font(boardFont.headingFont(size: headingSize))
                                    .foregroundStyle(theme.primaryText)
                                    .lineSpacing(hGap)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.top, hTopPad)
                        .padding(.bottom, 2)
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
                        .padding(.top, 2)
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

                            Button {
                                controller.toggleVocabularyStyle(sectionID: note.id)
                            } label: {
                                Image(systemName: note.isVocabulary ? "book.closed.fill" : "book.closed")
                                    .font(.system(size: 10.5))
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(note.isVocabulary ? theme.vocabHighlightBorder : theme.mutedText)
                            .help(note.isVocabulary ? "Convert back to regular heading" : "Mark as vocabulary word")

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
                        .padding(.top, 4)
                    }
                }
                .frame(width: cueWidth, alignment: .leading)

                Color.clear
                    .frame(width: gap)

                // Right Notes Column
                VStack(alignment: .leading, spacing: 0) {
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
                                bodySize: bodySize,
                                rowHeight: rowHeight,
                                maxWidth: notesWidth - 4,
                                showDifferentiatedNote: showDifferentiatedNote,
                                controller: controller,
                                omitBullet: omitBullet
                            )
                            .id(point.id)
                        }
                    } else if isHovered {
                        Button {
                            controller.addManualPoint(toSection: note.id)
                        } label: {
                            Label(note.isVocabulary ? "Add definition" : "Add note point", systemImage: "plus.circle")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.mutedText)
                        }
                        .buttonStyle(.borderless)
                        .frame(height: rowHeight)
                    } else {
                        Color.clear.frame(height: rowHeight)
                    }
                }
                .frame(width: notesWidth, alignment: .leading)
            }

            // One blank ruled row between sections; divider sits ON the row boundary with zero drift.
            Color.clear
                .frame(height: rowHeight)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(theme.dividerColor.opacity(theme.isRuledPaper ? 0.95 : 0.65))
                        .frame(height: 1)
                }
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
    let headingSize: CGFloat
    let bodySize: CGFloat
    let rowHeight: CGFloat
    let maxContentWidth: CGFloat
    let showNumbers: Bool
    let showTakeaways: Bool
    let showDifferentiatedNote: Bool
    let controller: ClassroomSessionController

    @State private var isHovered = false
    @State private var isEditingHeading = false
    @State private var draftHeading = ""
    @FocusState private var headingFocused: Bool

    var body: some View {
        let headNatH = note.isVocabulary
            ? boardFont.measuredVocabHeadingLineHeight(size: headingSize)
            : boardFont.measuredHeadingLineHeight(size: headingSize)
        let hGap = max(0, rowHeight - headNatH)
        let hTopPad = max(0, hGap - 2)
        let omitBullet = note.isVocabulary && note.points.count == 1 && note.points.first?.diagram == nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if showNumbers {
                    Text("\(index).")
                        .font(boardFont.indexFont(size: headingSize * 0.85))
                        .foregroundStyle(isNewestSection ? theme.accentColor : theme.mutedText)
                }

                if isEditingHeading {
                    TextField(note.isVocabulary ? "Vocabulary word" : "Heading", text: $draftHeading, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .font(note.isVocabulary ? boardFont.vocabHeadingFont(size: headingSize) : boardFont.headingFont(size: headingSize))
                        .focused($headingFocused)
                        .onSubmit { commitHeading() }
                    Button("Save") { commitHeading() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    Button("Cancel") { isEditingHeading = false }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                } else if note.isVocabulary {
                    Text(note.heading)
                        .font(boardFont.vocabHeadingFont(size: headingSize))
                        .fontWeight(.bold)
                        .foregroundStyle(theme.primaryText)
                        .lineSpacing(hGap)
                        .padding(.leading, 8)
                        .padding(.trailing, 6)
                        .background {
                            RoundedRectangle(cornerRadius: 5)
                                .fill(theme.vocabHighlightFill)
                                .overlay(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(theme.vocabHighlightBorder)
                                        .frame(width: 2.5)
                                }
                        }
                        .onTapGesture {
                            draftHeading = note.heading
                            isEditingHeading = true
                            headingFocused = true
                        }
                } else {
                    Text(note.heading)
                        .font(boardFont.headingFont(size: headingSize))
                        .foregroundStyle(theme.primaryText)
                        .lineSpacing(hGap)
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
                        Button {
                            controller.toggleVocabularyStyle(sectionID: note.id)
                        } label: {
                            Image(systemName: note.isVocabulary ? "book.closed.fill" : "book.closed")
                        }
                        .foregroundStyle(note.isVocabulary ? theme.vocabHighlightBorder : theme.mutedText)
                        .help(note.isVocabulary ? "Convert back to regular heading" : "Mark as vocabulary word")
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
            .padding(.top, hTopPad)
            .padding(.bottom, 2)

            if showTakeaways && !note.points.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(note.points.enumerated()), id: \.element.id) { pIdx, point in
                        EditablePreviewPointRow(
                            sectionID: note.id,
                            pointIndex: pIdx,
                            pointCount: note.points.count,
                            point: point,
                            isNewestPoint: point.id == newestPointID,
                            theme: theme,
                            boardFont: boardFont,
                            bodySize: bodySize,
                            rowHeight: rowHeight,
                            maxWidth: maxContentWidth - (showNumbers ? 28 : 4),
                            showDifferentiatedNote: showDifferentiatedNote,
                            controller: controller,
                            omitBullet: omitBullet
                        )
                        .id(point.id)
                    }
                }
                .padding(.leading, showNumbers ? 24 : 0)
            }

            Color.clear
                .frame(height: rowHeight)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(theme.dividerColor.opacity(0.75))
                        .frame(height: 1)
                }
        }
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
    let bodySize: CGFloat
    let rowHeight: CGFloat
    let maxWidth: CGFloat
    let showDifferentiatedNote: Bool
    let controller: ClassroomSessionController
    var omitBullet: Bool = false

    @State private var isHovered = false
    @State private var isEditing = false
    @State private var draftText = ""
    @State private var draftShape: DiagramShape = .rectangle
    @FocusState private var textFocused: Bool

    var body: some View {
        let bodyNatH = boardFont.measuredBodyLineHeight(size: bodySize)
        let bGap = max(0, rowHeight - bodyNatH)
        let bTopPad = max(0, bGap - 2)

        VStack(alignment: .leading, spacing: 0) {
            if isEditing {
                if point.diagram != nil {
                    Picker("Shape", selection: $draftShape) {
                        ForEach(DiagramShape.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 260)
                    .padding(.vertical, 4)
                }

                TextField(point.diagram != nil ? "Drawing instructions" : (omitBullet ? "Definition" : "Note point"), text: $draftText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .font(boardFont.takeawayFont(size: bodySize - 0.5))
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
                .padding(.vertical, 4)
            } else {
                HStack(alignment: .top, spacing: 6) {
                    if let diagram = point.diagram {
                        DiagramPlaceholderView(
                            diagram: diagram,
                            theme: theme,
                            boardFont: boardFont,
                            scale: 0.95,
                            compact: true,
                            rowHeight: rowHeight,
                            maxAvailableWidth: max(140, maxWidth - 28)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            draftShape = diagram.shape
                            draftText = diagram.label
                            isEditing = true
                            textFocused = true
                        }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: omitBullet ? 0 : 7) {
                            if !omitBullet {
                                Text("•")
                                    .font(boardFont.headingFont(size: bodySize))
                                    .foregroundStyle(isNewestPoint ? theme.accentColor : theme.mutedText)
                            }
                            Text(point.text)
                                .font(boardFont.takeawayFont(size: bodySize))
                                .foregroundStyle(theme.secondaryText)
                                .lineSpacing(bGap)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, bTopPad)
                        .padding(.bottom, 2)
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
                        .padding(.top, point.diagram == nil ? bTopPad : 8)
                    }
                }
            }

            if showDifferentiatedNote && isNewestPoint && !point.differentiatedText.isEmpty && !isEditing {
                let dNatH = boardFont.measuredBodyLineHeight(size: bodySize - 2)
                let dGap = max(0, rowHeight - dNatH)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.differentiatedStarColor)
                    Text(point.differentiatedText)
                        .font(boardFont.takeawayFont(size: bodySize - 2))
                        .foregroundStyle(theme.differentiatedStarColor)
                        .lineSpacing(dGap)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, max(0, dGap - 2))
                .padding(.bottom, 2)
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
                    Text("Direct single-key controls cover active teaching actions. Display options live inside the Display menu.")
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
                VStack(alignment: .leading, spacing: 11) {
                    Text("Voice Commands")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.secondary)

                    shortcutRow(badge: "\"\(controller.wakePhrase)\"", desc: "Capture explicit point under matching heading (or new heading)")
                    shortcutRow(badge: "\"\(controller.vocabPhrase)\"", desc: "Capture a bold vocabulary word and its definition (also matches \"vocabulary word\")")
                    shortcutRow(badge: "\"\(controller.scrubPhrase)\"", desc: "Remove the last captured point or heading")
                    shortcutRow(badge: "\"\(controller.editPhrase)\"", desc: "Single or multi-action edit (move, delete, rename in one command) — trailing or leading cue")
                    shortcutRow(badge: "\"\(controller.drawPhrase)\"", desc: "Reserve a Square, Rectangle, or Circle drawing box with spoken instructions")
                    shortcutRow(badge: "\"\(controller.newTopicPhrase)\"", desc: "Move on to a new heading (also matches \"new heading\" / \"next topic\")")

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

                VStack(alignment: .leading, spacing: 9) {
                    Text("Direct Keyboard Shortcuts")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.secondary)

                    shortcutRow(badge: "↩ Return", desc: "Note That (manual capture) / apply active edit")
                    shortcutRow(badge: "⇥ Tab", desc: "Scrub That (remove last)")
                    shortcutRow(badge: "Space", desc: "Pause / Resume Mic (keeps context)")
                    shortcutRow(badge: "R", desc: "Start / Stop Session")
                    shortcutRow(badge: "C", desc: "Let's Change That (voice edit)")
                    shortcutRow(badge: "D", desc: "Add Drawing Space")
                    shortcutRow(badge: "W", desc: "Vocab (capture or add vocabulary word)")
                    shortcutRow(badge: "N", desc: "New Topic / Heading")
                    shortcutRow(badge: "V", desc: "Enter / Exit Lesson Review")
                    shortcutRow(badge: "Z", desc: "Undo last change")
                    shortcutRow(badge: "B", desc: "Focus Projector Board window")
                    shortcutRow(badge: "?", desc: "Toggle this Controls Overview")
                    shortcutRow(badge: "Esc", desc: "Cancel edit / drop field focus / exit Review")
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
        .frame(width: 740)
    }

    private func shortcutRow(badge: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(badge)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                .frame(minWidth: 112, alignment: .leading)

            Text(desc)
                .font(.system(size: 12.2))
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

            Text("Reserves a blank 7-row shape on the projector board with instructions so students sketch or chart it themselves.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)

            Picker("Shape", selection: $shape) {
                ForEach(DiagramShape.allCases) { item in
                    Label(item.rawValue, systemImage: item.systemImage).tag(item)
                }
            }
            .pickerStyle(.segmented)

            TextField("What should students draw? (e.g. Side profile of a Gothic cathedral)", text: $label, axis: .vertical)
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
                    compact: true,
                    rowHeight: 24,
                    maxAvailableWidth: 340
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
        .frame(width: 490)
        .onAppear {
            selectedSectionID = controller.newestSectionID ?? controller.notes.last?.id
        }
    }
}

// MARK: - Vocabulary Word Composer Sheet

private struct VocabComposerSheet: View {
    @Bindable var controller: ClassroomSessionController
    @Environment(\.dismiss) private var dismiss

    @State private var word: String = ""
    @State private var definition: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Vocabulary Word")
                .font(.system(size: 18, weight: .bold))

            Text("Displays the word bold and highlighted in the Headings column with its definition in the Notes column.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("Vocabulary Word")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("e.g. Conqueror", text: $word)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Definition")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("e.g. A person who takes control of land by force.", text: $definition, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Board Preview")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(alignment: .top, spacing: 16) {
                    Text(word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Conqueror" : word)
                        .font(controller.boardFont.vocabHeadingFont(size: 16))
                        .fontWeight(.bold)
                        .foregroundStyle(controller.theme.primaryText)
                        .padding(.leading, 8)
                        .padding(.trailing, 6)
                        .padding(.vertical, 2)
                        .background {
                            RoundedRectangle(cornerRadius: 5)
                                .fill(controller.theme.vocabHighlightFill)
                                .overlay(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(controller.theme.vocabHighlightBorder)
                                        .frame(width: 2.5)
                                }
                        }
                        .frame(maxWidth: 160, alignment: .leading)

                    Text(definition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "A person who takes control of land by force." : definition)
                        .font(controller.boardFont.takeawayFont(size: 14))
                        .foregroundStyle(controller.theme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(controller.theme.canvasColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(controller.theme.dividerColor, lineWidth: 1)
                )
            }

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Add Vocabulary Word") {
                    controller.addManualVocabulary(word: word, definition: definition)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 490)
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
