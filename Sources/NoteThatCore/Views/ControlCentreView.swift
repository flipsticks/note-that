import AppKit
import SwiftUI

/// Teacher's laptop Control Centre window: listening controls, processing indicator light,
/// live rolling transcription, board display controls, and note editor.
public struct ControlCentreView: View {
    @Bindable var controller: ClassroomSessionController
    public let onOpenBoardWindow: () -> Void
    @Environment(\.openSettings) private var openSettings

    @State private var showClearConfirmation = false

    public init(
        controller: ClassroomSessionController,
        onOpenBoardWindow: @escaping () -> Void
    ) {
        self.controller = controller
        self.onOpenBoardWindow = onOpenBoardWindow
    }

    public var body: some View {
        VStack(spacing: 0) {
            topControlBar
            Divider()
            lessonTitleStrip
            Divider()
            statusAlertIfNeeded

            HSplitView {
                boardNotesPane
                    .frame(minWidth: 340, idealWidth: 460, maxWidth: .infinity, maxHeight: .infinity)

                liveTranscriptPane
                    .frame(minWidth: 260, idealWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 680, minHeight: 460)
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
    }

    // MARK: - Top Controls

    private var topControlBar: some View {
        HStack(spacing: 10) {
            listenButton

            if controller.listeningState.isActivelyListening {
                MicLevelBar(level: controller.audioLevel)
                    .frame(width: 34, height: 6)
            }

            // Processing indicator light: on while "note that" is processing, off when completed
            HStack(spacing: 6) {
                ProcessingIndicatorLight(
                    isOn: controller.isProcessingNote,
                    onColor: controller.theme.indicatorOnColor,
                    offColor: Color(nsColor: .quaternaryLabelColor),
                    size: 9,
                    hideWhenOff: false
                )
                if controller.isProcessingNote {
                    Text("Noting")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: controller.isProcessingNote)
            .help("Lights up while \"\(controller.wakePhrase)\" is processing, turns off when done")

            if controller.listeningState != .loadingEngine {
                Button("Note That") {
                    controller.triggerManualCapture()
                }
                .controlSize(.regular)
                .disabled(controller.isProcessingNote)
                .help("Capture the most recent point (⌘⇧N)")
            }

            if let notice = controller.statusNotice {
                Text(notice)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }

            Spacer(minLength: 8)

            // Common-sense board controls
            HStack(spacing: 4) {
                Button {
                    controller.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .disabled(!controller.canUndo)
                .help("Undo (⌘Z)")

                Divider()
                    .frame(height: 15)
                    .padding(.horizontal, 2)

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        controller.showTakeaways.toggle()
                    }
                } label: {
                    Image(systemName: controller.showTakeaways ? "text.alignleft" : "list.dash")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(controller.showTakeaways ? .primary : .secondary)
                .help(controller.showTakeaways ? "Hide takeaways on board" : "Show takeaways on board")

                Button {
                    controller.decreaseTextScale()
                } label: {
                    Text("A−")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Smaller board text (⌘−)")

                Button {
                    controller.increaseTextScale()
                } label: {
                    Text("A+")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Larger board text (⌘+)")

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
                    Image(systemName: "paintpalette")
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Board colour scheme (\(controller.theme.rawValue))")

                Divider()
                    .frame(height: 15)
                    .padding(.horizontal, 2)

                Button {
                    onOpenBoardWindow()
                } label: {
                    Label("Board", systemImage: "macwindow")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Show Projector Board window (⌘2)")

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

                    Button("Clear Board…", role: .destructive) {
                        showClearConfirmation = true
                    }
                    .disabled(controller.notes.isEmpty)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Export or clear notes")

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
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var listenButton: some View {
        switch controller.listeningState {
        case .loadingEngine:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Preparing…")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)

        case .listening:
            Button {
                controller.stopListening()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(.borderedProminent)
            .tint(controller.theme.accentColor)
            .controlSize(.regular)
            .help("Stop listening (⌘⇧L)")

        case .ready, .permissionDenied, .error:
            Button {
                controller.toggleListening()
            } label: {
                Label("Listen", systemImage: "mic.fill")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(.borderedProminent)
            .tint(controller.theme.accentColor)
            .controlSize(.regular)
            .help("Start listening (⌘⇧L)")
        }
    }

    // MARK: - Lesson Title Strip

    private var lessonTitleStrip: some View {
        HStack(spacing: 10) {
            Text("Title")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("Lesson title shown on board", text: $controller.lessonTitle)
                .textFieldStyle(.plain)
                .font(.custom("Avenir Next Medium", size: 15))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
    }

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
            .background(Color.orange.opacity(0.12))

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
            .background(Color.red.opacity(0.12))

        default:
            EmptyView()
        }
    }

    // MARK: - Left Pane: Board Notes Editor

    private var boardNotesPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Board Notes")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                if !controller.notes.isEmpty {
                    Text("\(controller.notes.count)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                Button {
                    controller.addManualBlankNote()
                } label: {
                    Label("Add", systemImage: "plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help("Add a heading directly")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            if controller.notes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No notes yet")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Say \"\(controller.wakePhrase)\" after any point to post a heading to the Board window.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(20)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(controller.notes.enumerated()), id: \.element.id) { index, note in
                                ControlNoteRow(
                                    index: index,
                                    totalCount: controller.notes.count,
                                    note: note,
                                    isNewest: note.id == controller.newestNoteID,
                                    boardFont: controller.boardFont,
                                    showNumbers: controller.showNumbers,
                                    accentColor: controller.theme.accentColor,
                                    onUpdate: { heading, takeaway in
                                        controller.updateNote(id: note.id, heading: heading, takeaway: takeaway)
                                    },
                                    onMoveUp: { controller.moveNote(id: note.id, direction: -1) },
                                    onMoveDown: { controller.moveNote(id: note.id, direction: 1) },
                                    onDelete: { controller.deleteNote(id: note.id) }
                                )
                                .id(note.id)

                                if index < controller.notes.count - 1 {
                                    Divider()
                                        .padding(.leading, 40)
                                }
                            }
                        }
                    }
                    .onChange(of: controller.newestNoteID) { _, newID in
                        guard let newID else { return }
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(newID, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Right Pane: Live Transcription

    private var liveTranscriptPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Live Transcript")
                    .font(.system(size: 12, weight: .semibold))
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
                                 : "Press Listen to see live transcription.")
                                .font(.system(size: 13))
                                .foregroundStyle(.tertiary)
                                .padding(.top, 4)
                        } else {
                            ForEach(controller.liveTranscriptEntries) { entry in
                                HStack(alignment: .top, spacing: 8) {
                                    if entry.triggeredNote {
                                        Rectangle()
                                            .fill(controller.theme.indicatorOnColor)
                                            .frame(width: 2.5)
                                            .padding(.vertical, 2)
                                    }

                                    Text(entry.text)
                                        .font(.custom("Avenir Next", size: 13.5))
                                        .foregroundStyle(entry.triggeredNote ? .primary : .secondary)
                                        .lineSpacing(3)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .id(entry.id)
                            }

                            if !controller.liveInProgressText.isEmpty {
                                Text(controller.liveInProgressText)
                                    .font(.custom("Avenir Next", size: 13.5))
                                    .foregroundStyle(.primary.opacity(0.65))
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
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.55))
    }
}

private struct ControlNoteRow: View {
    let index: Int
    let totalCount: Int
    let note: ClassroomNote
    let isNewest: Bool
    let boardFont: BoardFontStyle
    let showNumbers: Bool
    let accentColor: Color
    let onUpdate: (String, String) -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var isEditing = false
    @State private var draftHeading = ""
    @State private var draftTakeaway = ""
    @FocusState private var focusedField: EditField?

    private enum EditField {
        case heading, takeaway
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if showNumbers {
                Text("\(index + 1).")
                    .font(boardFont.indexFont(size: 13))
                    .foregroundStyle(isNewest ? accentColor : .secondary)
                    .frame(width: 24, alignment: .trailing)
                    .padding(.top, 2)
            }

            VStack(alignment: .leading, spacing: 4) {
                if isEditing {
                    TextField("Heading", text: $draftHeading, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .font(boardFont.headingFont(size: 14))
                        .focused($focusedField, equals: .heading)
                        .onSubmit { commit() }

                    TextField("Takeaway (optional)", text: $draftTakeaway, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .font(boardFont.takeawayFont(size: 12.5))
                        .focused($focusedField, equals: .takeaway)
                        .onSubmit { commit() }

                    HStack(spacing: 8) {
                        Button("Save") { commit() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .keyboardShortcut(.return, modifiers: .command)
                        Button("Cancel") { isEditing = false }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .keyboardShortcut(.escape, modifiers: [])
                    }
                    .padding(.top, 2)
                } else {
                    Text(note.heading)
                        .font(boardFont.headingFont(size: 15))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentShape(Rectangle())
                        .onTapGesture { beginEdit(.heading) }

                    let trimmedTakeaway = note.takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmedTakeaway.isEmpty {
                        Text(trimmedTakeaway)
                            .font(boardFont.takeawayFont(size: 12.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentShape(Rectangle())
                            .onTapGesture { beginEdit(.takeaway) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !isEditing && isHovered {
                HStack(spacing: 2) {
                    Button { beginEdit(.heading) } label: {
                        Image(systemName: "pencil").frame(width: 22, height: 22)
                    }
                    .help("Edit")

                    if index > 0 {
                        Button(action: onMoveUp) {
                            Image(systemName: "arrow.up").frame(width: 22, height: 22)
                        }
                        .help("Move up")
                    }

                    if index < totalCount - 1 {
                        Button(action: onMoveDown) {
                            Image(systemName: "arrow.down").frame(width: 22, height: 22)
                        }
                        .help("Move down")
                    }

                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash").frame(width: 22, height: 22)
                    }
                    .help("Delete")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    private func beginEdit(_ field: EditField) {
        draftHeading = note.heading
        draftTakeaway = note.takeaway
        isEditing = true
        focusedField = field
    }

    private func commit() {
        onUpdate(draftHeading, draftTakeaway)
        isEditing = false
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
                    .fill(Color.accentColor.opacity(0.85))
                    .frame(width: max(4, geo.size.width * CGFloat(min(1, max(0, level)))))
                    .animation(.easeOut(duration: 0.08), value: level)
            }
        }
    }
}
