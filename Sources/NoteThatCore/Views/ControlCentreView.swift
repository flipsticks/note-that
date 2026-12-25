import AppKit
import SwiftUI

/// Streamlined Teacher's Presenter Control Centre:
/// - Decluttered top bar focusing on active classroom buttons (Start/Stop, Pause/Resume, Note, Scrub, Change, Draw, New Topic, Review, Undo).
/// - All display preferences tucked cleanly into a single `Display` dropdown menu on the right.
/// - Three-column main workspace: 2-column row-aligned interactive Board Preview (pinned title) + Live Transcript with Context Window Meter.
private struct PreviewLayoutMetrics {
    let previewScale: CGFloat
    let bodySize: CGFloat
    let headingSize: CGFloat
    let rowHeight: CGFloat
    let horizontalPadding: CGFloat
    let effectiveWidth: CGFloat
    let cornellGap: CGFloat
    let dividerThickness: CGFloat
    let cueWidth: CGFloat
    let notesWidth: CGFloat

    init(
        paneWidth: CGFloat,
        boardFont: BoardFontStyle,
        theme: BoardTheme,
        layoutStyle: NoteLayoutStyle
    ) {
        let scale: CGFloat = paneWidth < 680 ? 0.92 : (paneWidth > 1120 ? 1.06 : 1.0)
        self.previewScale = scale
        self.bodySize = 14.5 * scale
        self.headingSize = 16.5 * scale
        self.rowHeight = boardFont.ruledRowHeight(bodySize: self.bodySize, headingSize: self.headingSize)
        self.horizontalPadding = paneWidth < 680 ? 16 : (paneWidth < 920 ? 22 : 28)
        let maxContentWidth: CGFloat = layoutStyle == .cornell ? 1160 : 960
        self.effectiveWidth = min(maxContentWidth, max(240, paneWidth - self.horizontalPadding * 2))
        self.cornellGap = paneWidth < 680 ? 16 : 24
        self.dividerThickness = theme.isRuledPaper ? 2.0 : 1.25
        self.cueWidth = floor(self.effectiveWidth * 0.34)
        self.notesWidth = max(120, self.effectiveWidth - self.cueWidth - self.cornellGap)
    }
}

private struct AdaptivePresenterDeckLayout: Layout {
    var horizontalSpacing: CGFloat = 10
    var rowSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 5 else { return .zero }
        let sessionSize = subviews[0].sizeThatFits(.unspecified)
        let actionsOneRow = subviews[2].sizeThatFits(.unspecified)
        let utilSize = subviews[3].sizeThatFits(.unspecified)

        let singleRowNeeded = sessionSize.width + horizontalSpacing + 1 + horizontalSpacing
            + actionsOneRow.width + horizontalSpacing + utilSize.width

        let maxWidth: CGFloat
        if let proposed = proposal.width, proposed.isFinite {
            maxWidth = max(120, proposed)
        } else {
            return CGSize(
                width: singleRowNeeded,
                height: max(sessionSize.height, actionsOneRow.height, utilSize.height)
            )
        }

        if singleRowNeeded <= maxWidth + 0.5 {
            return CGSize(
                width: maxWidth,
                height: max(sessionSize.height, actionsOneRow.height, utilSize.height)
            )
        }

        let row1Fits = (sessionSize.width + horizontalSpacing + utilSize.width) <= maxWidth + 0.5
        let row1Height = row1Fits
            ? max(sessionSize.height, utilSize.height)
            : (sessionSize.height + rowSpacing + utilSize.height)
        let actionsWrapped = subviews[2].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))

        return CGSize(
            width: maxWidth,
            height: row1Height + rowSpacing + 1 + rowSpacing + actionsWrapped.height
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 5 else { return }
        let maxWidth = max(120, bounds.width)
        let sessionSize = subviews[0].sizeThatFits(.unspecified)
        let actionsOneRow = subviews[2].sizeThatFits(.unspecified)
        let utilSize = subviews[3].sizeThatFits(.unspecified)

        let singleRowNeeded = sessionSize.width + horizontalSpacing + 1 + horizontalSpacing
            + actionsOneRow.width + horizontalSpacing + utilSize.width

        if singleRowNeeded <= maxWidth + 0.5 {
            let rowH = bounds.height
            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + (rowH - sessionSize.height) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(sessionSize)
            )
            let vDivH = min(28, max(18, rowH - 8))
            let vDivX = bounds.minX + sessionSize.width + horizontalSpacing
            subviews[1].place(
                at: CGPoint(x: vDivX, y: bounds.minY + (rowH - vDivH) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: 1, height: vDivH)
            )
            let actionsX = vDivX + 1 + horizontalSpacing
            let actionsSlotWidth = max(actionsOneRow.width, bounds.maxX - utilSize.width - horizontalSpacing - actionsX)
            subviews[2].place(
                at: CGPoint(x: actionsX, y: bounds.minY + (rowH - actionsOneRow.height) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: actionsSlotWidth, height: actionsOneRow.height)
            )
            subviews[3].place(
                at: CGPoint(x: bounds.maxX - utilSize.width, y: bounds.minY + (rowH - utilSize.height) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(utilSize)
            )
            subviews[4].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: 0, height: 0)
            )
            return
        }

        // Collapse vertical divider in multi-row mode.
        subviews[1].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: 0, height: 0)
        )

        var y = bounds.minY
        let row1Fits = (sessionSize.width + horizontalSpacing + utilSize.width) <= maxWidth + 0.5
        if row1Fits {
            let row1H = max(sessionSize.height, utilSize.height)
            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: y + (row1H - sessionSize.height) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(sessionSize)
            )
            subviews[3].place(
                at: CGPoint(x: bounds.maxX - utilSize.width, y: y + (row1H - utilSize.height) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(utilSize)
            )
            y += row1H + rowSpacing
        } else {
            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(sessionSize)
            )
            y += sessionSize.height + rowSpacing
            subviews[3].place(
                at: CGPoint(x: bounds.minX, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(utilSize)
            )
            y += utilSize.height + rowSpacing
        }

        subviews[4].place(
            at: CGPoint(x: bounds.minX, y: y),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: maxWidth, height: 1)
        )
        y += 1 + rowSpacing

        let actionsWrapped = subviews[2].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
        subviews[2].place(
            at: CGPoint(x: bounds.minX, y: y),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: maxWidth, height: actionsWrapped.height)
        )
    }
}

private struct AdaptiveSplitRowLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let leadNat = subviews[0].sizeThatFits(.unspecified)
        let trailNat = subviews[1].sizeThatFits(.unspecified)
        let oneRowWidth = leadNat.width + horizontalSpacing + trailNat.width

        guard let proposed = proposal.width, proposed.isFinite else {
            return CGSize(width: oneRowWidth, height: max(leadNat.height, trailNat.height))
        }
        let maxWidth = max(80, proposed)
        if oneRowWidth <= maxWidth + 0.5 {
            return CGSize(width: maxWidth, height: max(leadNat.height, trailNat.height))
        }
        let leadWrap = subviews[0].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
        let trailWrap = subviews[1].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
        return CGSize(width: maxWidth, height: leadWrap.height + verticalSpacing + trailWrap.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let maxWidth = max(80, bounds.width)
        let leadNat = subviews[0].sizeThatFits(.unspecified)
        let trailNat = subviews[1].sizeThatFits(.unspecified)
        let oneRowWidth = leadNat.width + horizontalSpacing + trailNat.width

        if oneRowWidth <= maxWidth + 0.5 {
            let rowH = bounds.height
            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + (rowH - leadNat.height) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(leadNat)
            )
            subviews[1].place(
                at: CGPoint(x: bounds.maxX - trailNat.width, y: bounds.minY + (rowH - trailNat.height) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(trailNat)
            )
        } else {
            let leadWrap = subviews[0].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: maxWidth, height: leadWrap.height)
            )
            let trailWrap = subviews[1].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            subviews[1].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + leadWrap.height + verticalSpacing),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: min(maxWidth, trailWrap.width), height: trailWrap.height)
            )
        }
    }
}

private struct WrappingHStackLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)
        let totalHeight = rows.reduce(CGFloat(0)) { $0 + $1.height }
            + CGFloat(max(0, rows.count - 1)) * verticalSpacing
        let maxRowWidth = rows.map(\.width).max() ?? 0
        let fittedWidth: CGFloat
        if let proposed = proposal.width, proposed.isFinite {
            fittedWidth = proposed
        } else {
            fittedWidth = maxRowWidth
        }
        return CGSize(width: fittedWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            for item in row.items {
                let itemY = y + (row.height - item.size.height) / 2
                subviews[item.index].place(
                    at: CGPoint(x: x, y: itemY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(item.size)
                )
                x += item.size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }

    private struct RowItem {
        let index: Int
        let size: CGSize
    }

    private struct Row {
        var items: [RowItem] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + horizontalSpacing + size.width
            if !current.items.isEmpty && needed > maxWidth + 0.5 {
                rows.append(current)
                current = Row(items: [RowItem(index: index, size: size)], width: size.width, height: size.height)
            } else {
                current.items.append(RowItem(index: index, size: size))
                current.width = needed
                current.height = max(current.height, size.height)
            }
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

public struct ControlCentreView: View {
    @Bindable var controller: ClassroomSessionController
    public let onOpenBoardWindow: () -> Void
    @Environment(\.openSettings) private var openSettings

    @State private var showClearConfirmation = false
    @State private var previewScrollHeight: CGFloat = 0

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
        GeometryReader { geo in
            let windowWidth = max(480, geo.size.width)
            let windowHeight = max(360, geo.size.height)
            let transcriptWidth = min(400, max(255, floor(windowWidth * 0.29)))
            let previewWidth = max(320, windowWidth - transcriptWidth - 1)

            VStack(spacing: 0) {
                topPresenterDeck(availableWidth: windowWidth)
                Divider()
                statusAlertIfNeeded
                voiceEditBannerIfNeeded
                collectingCommandBannerIfNeeded

                HStack(spacing: 0) {
                    ZStack(alignment: .bottom) {
                        if controller.isReviewMode {
                            reviewPresenterConsole(width: previewWidth)
                                .frame(width: previewWidth)
                                .frame(maxHeight: .infinity)
                                .clipped()
                                .onHover { controller.isPointerInBoardPreview = $0 }
                        } else {
                            interactiveBoardPreviewPane(width: previewWidth, fallbackHeight: windowHeight)
                                .frame(width: previewWidth)
                                .frame(maxHeight: .infinity)
                                .clipped()
                                .onHover { controller.isPointerInBoardPreview = $0 }
                        }

                        if let notice = controller.statusNotice {
                            HStack(spacing: 7) {
                                Image(systemName: "info.circle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                Text(notice)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(
                                Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(0.10), radius: 8, y: 2)
                            .padding(.horizontal, 18)
                            .padding(.bottom, controller.isReviewMode ? 84 : 16)
                            .allowsHitTesting(false)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                    }
                    .frame(width: previewWidth)
                    .frame(maxHeight: .infinity)

                    Divider()

                    liveTranscriptPane(width: transcriptWidth)
                        .frame(width: transcriptWidth)
                        .frame(maxHeight: .infinity)
                        .clipped()
                }
                .frame(width: windowWidth)
                .frame(maxHeight: .infinity)
            }
            .frame(width: windowWidth, height: windowHeight, alignment: .topLeading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 860, minHeight: 560)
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

    // MARK: - Runtime-Measured Responsive Presenter Top Deck

    private func topPresenterDeck(availableWidth: CGFloat) -> some View {
        AdaptivePresenterDeckLayout(horizontalSpacing: 10, rowSpacing: 8) {
            sessionCluster(controlSize: .large)

            Color(nsColor: .separatorColor).opacity(0.6)

            WrappingHStackLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                activeActionButtons(compact: true, useShortLabels: false)
            }

            rightUtilityCluster(showDisplayLabel: true)

            Color(nsColor: .separatorColor).opacity(0.45)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(width: availableWidth, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
    }

    private func sessionCluster(controlSize: ControlSize) -> some View {
        HStack(spacing: controlSize == .large ? 8 : 6) {
            sessionControlButton(controlSize: controlSize)
            micPauseButton(controlSize: controlSize)

            if controller.listeningState.isActivelyListening {
                MicLevelBar(level: controller.audioLevel)
                    .frame(width: controlSize == .large ? 28 : 22, height: 8)
            }

            statusIndicatorCluster
        }
        .fixedSize()
    }

    @ViewBuilder
    private func activeActionButtons(compact: Bool, useShortLabels: Bool) -> some View {
        presenterActionButton(
            title: "Note",
            systemImage: "sparkles",
            keycap: "↩",
            help: "Capture the latest point (\(controller.wakePhrase), \"write that down\", \"pop that on the board\")",
            compact: compact,
            isHighlighted: controller.activeCollectingCommand == .note,
            isDisabled: controller.isAnyProcessingActive || controller.listeningState == .loadingEngine
        ) {
            controller.triggerManualCapture()
        }

        presenterActionButton(
            title: "Scrub",
            systemImage: "delete.left",
            keycap: "⇥",
            help: "Remove last captured point or heading (\(controller.scrubPhrase), \"scratch that\", \"erase that\")",
            compact: compact,
            isDisabled: controller.notes.isEmpty
        ) {
            controller.scrubLastCapture()
        }

        presenterActionButton(
            title: controller.isListeningForEdit ? (useShortLabels ? "Edit…" : "Listening…") : "Change",
            systemImage: "wand.and.stars",
            keycap: "C",
            help: "Single or multi-action voice edit (\(controller.editPhrase), \"let's fix that\", \"change heading 2\")",
            compact: compact,
            isHighlighted: controller.isListeningForEdit,
            isDisabled: controller.listeningState == .loadingEngine
        ) {
            controller.toggleVoiceEditListening()
        }

        presenterActionButton(
            title: "Draw",
            systemImage: "rectangle.dashed",
            keycap: "D",
            help: "Insert a drawing space (\(controller.drawPhrase), \"sketch that\", \"draw a rectangle\")",
            compact: compact,
            isHighlighted: controller.activeCollectingCommand == .draw
        ) {
            controller.showDiagramSheet = true
        }

        presenterActionButton(
            title: "Vocab",
            systemImage: "book.closed",
            keycap: "W",
            help: "Capture or add a vocabulary word and definition (\(controller.vocabPhrase), \"vocab word\", \"key term\")",
            compact: compact,
            isHighlighted: controller.pendingVocabCapture || controller.activeCollectingCommand == .vocab
        ) {
            controller.triggerManualVocabCapture()
        }

        presenterActionButton(
            title: useShortLabels ? "Topic" : "New Topic",
            systemImage: "plus.rectangle.on.folder",
            keycap: "N",
            help: "Start a new heading (\(controller.newTopicPhrase), \"new heading\", \"let's move on\", \"next topic\")",
            compact: compact,
            isHighlighted: controller.pendingForceNewHeading || controller.activeCollectingCommand == .newTopic
        ) {
            controller.startNewTopicManual()
        }

        presenterActionButton(
            title: controller.isReviewMode ? "Exit" : "Review",
            systemImage: "play.rectangle",
            keycap: "V",
            help: "Toggle end-of-lesson recall slides",
            compact: compact,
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
            compact: compact,
            isDisabled: !controller.canUndo
        ) {
            controller.undo()
        }
    }

    private func rightUtilityCluster(showDisplayLabel: Bool) -> some View {
        HStack(spacing: 6) {
            if let release = controller.updater.availableRelease {
                Button {
                    Task { await controller.updater.installAvailableUpdate() }
                } label: {
                    Label("Update v\(release.version)", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .controlSize(.small)
                .fixedSize()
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
                if showDisplayLabel {
                    Label("Display", systemImage: "paintbrush")
                        .font(.system(size: 12, weight: .medium))
                } else {
                    Image(systemName: "paintbrush")
                        .accessibilityLabel("Display")
                }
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
            .fixedSize()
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
            .fixedSize()
            .help("Controls overview popup (?)")

            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .help("Settings (⌘,)")
        }
        .fixedSize()
    }

    @ViewBuilder
    private func sessionControlButton(controlSize: ControlSize) -> some View {
        let isLarge = controlSize == .large
        switch controller.listeningState {
        case .loadingEngine:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Preparing…")
                    .font(.system(size: isLarge ? 13 : 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, isLarge ? 8 : 4)

        case .listening, .paused:
            Button {
                controller.stopSession()
            } label: {
                HStack(spacing: isLarge ? 6 : 5) {
                    Image(systemName: "stop.circle.fill")
                    Text("Stop")
                        .font(.system(size: isLarge ? 13.5 : 12.5, weight: .semibold))
                        .fixedSize(horizontal: true, vertical: false)
                    KeycapBadge(label: "R", dimmed: directKeysDimmed, inverted: true)
                }
                .padding(.horizontal, isLarge ? 4 : 2)
                .padding(.vertical, isLarge ? 4 : 2)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(controlSize)
            .fixedSize()
            .help("End recording session and clear rolling trigger buffer (R)")

        case .ready, .permissionDenied, .error:
            Button {
                controller.toggleSession()
            } label: {
                HStack(spacing: isLarge ? 6 : 5) {
                    Image(systemName: "record.circle.fill")
                    Text("Start")
                        .font(.system(size: isLarge ? 13.5 : 12.5, weight: .semibold))
                        .fixedSize(horizontal: true, vertical: false)
                    KeycapBadge(label: "R", dimmed: directKeysDimmed, inverted: true)
                }
                .padding(.horizontal, isLarge ? 4 : 2)
                .padding(.vertical, isLarge ? 4 : 2)
            }
            .buttonStyle(.borderedProminent)
            .tint(controller.theme.accentColor)
            .controlSize(controlSize)
            .fixedSize()
            .help("Start classroom listening session (R)")
        }
    }

    @ViewBuilder
    private func micPauseButton(controlSize: ControlSize) -> some View {
        let isLarge = controlSize == .large
        let isActive = controller.listeningState.isActivelyListening
        let isPaused = controller.listeningState.isPaused
        Button {
            controller.toggleMicPause()
        } label: {
            HStack(spacing: isLarge ? 6 : 5) {
                Image(systemName: isActive ? "mic.fill" : (isPaused ? "mic.slash.fill" : "mic"))
                Text(isActive ? "Pause" : (isPaused ? "Resume" : "Mic"))
                    .font(.system(size: isLarge ? 13 : 12, weight: .semibold))
                    .fixedSize(horizontal: true, vertical: false)
                KeycapBadge(label: "Space", dimmed: directKeysDimmed)
            }
            .padding(.horizontal, isLarge ? 3 : 2)
            .padding(.vertical, isLarge ? 4 : 2)
        }
        .buttonStyle(.bordered)
        .tint(isPaused ? .orange : (isActive ? .green : .secondary))
        .controlSize(controlSize)
        .fixedSize()
        .disabled(controller.listeningState == .loadingEngine)
        .help(isPaused ? "Resume mic while keeping conversation context (Space)" : "Pause mic without clearing conversation context (Space)")
    }

    private var statusIndicatorCluster: some View {
        let isWaitingForVoice = controller.isListeningForEdit || controller.isCollectingVoiceCommand
        return HStack(spacing: 5) {
            ProcessingIndicatorLight(
                isOn: controller.isAnyProcessingActive || isWaitingForVoice,
                onColor: isWaitingForVoice ? .orange : controller.theme.indicatorOnColor,
                offColor: controller.listeningState == .listening ? .green.opacity(0.65) : (controller.listeningState == .paused ? .orange.opacity(0.55) : Color(nsColor: .quaternaryLabelColor)),
                size: 10,
                hideWhenOff: false
            )
            if controller.isProcessingEdit {
                Text("Editing")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: true, vertical: false)
            } else if controller.isProcessingNote {
                Text("Noting")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
            } else if controller.isListeningForEdit {
                Text("Edit…")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: true, vertical: false)
            } else if controller.isCollectingVoiceCommand {
                Text("Listening…")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: true, vertical: false)
            } else if controller.listeningState == .paused {
                Text("Paused")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: controller.isAnyProcessingActive)
        .help("Orange while processing or listening for more speech; green when mic is live")
    }

    private func presenterActionButton(
        title: String,
        systemImage: String,
        keycap: String,
        help: String,
        compact: Bool = false,
        isHighlighted: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: compact ? 4 : 5) {
                Image(systemName: systemImage)
                    .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
                Text(title)
                    .font(.system(size: compact ? 12 : 12.5, weight: .semibold))
                    .fixedSize(horizontal: true, vertical: false)
                KeycapBadge(label: keycap, dimmed: directKeysDimmed, inverted: isHighlighted)
            }
            .padding(.horizontal, compact ? 2.5 : 4)
            .padding(.vertical, compact ? 4 : 5)
        }
        .buttonStyle(.bordered)
        .tint(isHighlighted ? .orange : nil)
        .controlSize(.regular)
        .fixedSize()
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
                .fixedSize(horizontal: true, vertical: false)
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
                .fixedSize(horizontal: true, vertical: false)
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
                .fixedSize(horizontal: true, vertical: false)
                .disabled(controller.liveEditInstructionDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasTrailing)

                Button("Cancel Esc") {
                    controller.cancelVoiceEditMode()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.orange.opacity(0.13))
            Divider()
        }
    }

    @ViewBuilder
    private var collectingCommandBannerIfNeeded: some View {
        if case .collectingCommand(let activeCmd, _, let hasPast) = controller.voiceMode {
            let cmdInfo: (label: String, icon: String) = {
                switch activeCmd {
                case .note: return ("Note", "sparkles")
                case .draw: return ("Draw", "rectangle.dashed")
                case .vocab: return ("Vocab", "book.closed")
                case .newTopic: return ("New Topic", "plus.rectangle.on.folder")
                case .scrub: return ("Scrub", "delete.left")
                case .edit: return ("Edit", "wand.and.stars")
                }
            }()

            HStack(spacing: 12) {
                Image(systemName: cmdInfo.icon)
                    .foregroundStyle(.orange)
                    .font(.system(size: 15, weight: .semibold))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Listening for \(cmdInfo.label)…")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(controller.livePendingCommandDraft.isEmpty
                         ? (hasPast
                            ? "Keep speaking to add more, or pause briefly to capture"
                            : "Speak your \(cmdInfo.label.lowercased()) now…")
                         : "\"\(controller.livePendingCommandDraft)\"")
                        .font(.system(size: 12.5))
                        .foregroundStyle(controller.livePendingCommandDraft.isEmpty ? .secondary : .primary)
                        .lineLimit(2)
                }

                Spacer()

                Button("Save ↩") {
                    Task { await controller.commitPendingCommand() }
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                Button("Cancel Esc") {
                    controller.cancelPendingCommand()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.orange.opacity(0.13))
            Divider()
        }
    }

    // MARK: - Left Two Columns: Pinned Title + Row-Aligned Interactive Board Preview

    private func interactiveBoardPreviewPane(width: CGFloat, fallbackHeight: CGFloat) -> some View {
        let metrics = PreviewLayoutMetrics(
            paneWidth: width,
            boardFont: controller.boardFont,
            theme: controller.theme,
            layoutStyle: controller.layoutStyle
        )
        let Rp = metrics.rowHeight
        let minCanvasHeight = previewScrollHeight > 80 ? previewScrollHeight : max(240, fallbackHeight - 160)
        let isNarrow = width < 720
        let showDrawFull = width >= 660

        return VStack(spacing: 0) {
            // Subtle teacher-only status strip
            HStack(spacing: isNarrow ? 7 : 10) {
                Image(systemName: controller.isPointerInBoardPreview ? "pencil.line" : "keyboard")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(controller.isPointerInBoardPreview ? controller.theme.accentColor : .secondary)

                Text(controller.isPointerInBoardPreview
                     ? (isNarrow ? "Edit Mode — Click to edit" : "Edit Mode — Click any heading, note, or drawing box to type")
                     : (isNarrow ? "Board Preview · Keys armed" : "Board Preview — Hover here to edit · Direct keys armed"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(controller.isPointerInBoardPreview ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)

                if controller.pendingVocabCapture {
                    Text(isNarrow ? "→ Vocab" : "Next remark → Vocab")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.72, green: 0.48, blue: 0.04))
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.yellow.opacity(0.24)))
                }

                if controller.pendingForceNewHeading {
                    Text(isNarrow ? "→ New heading" : "Next note → new heading")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.orange.opacity(0.14)))
                }

                Spacer(minLength: 4)

                Button {
                    controller.addManualBlankNote()
                } label: {
                    Label("Heading", systemImage: "plus")
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.borderless)

                Button {
                    controller.showVocabSheet = true
                } label: {
                    Label("Vocab", systemImage: "book.closed")
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.borderless)

                Button {
                    controller.showDiagramSheet = true
                } label: {
                    Label(showDrawFull ? "Draw Space" : "Draw", systemImage: "rectangle.dashed")
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, isNarrow ? 12 : 16)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            // PINNED LESSON TITLE & CORNELL COLUMN HEADERS (stays fixed while notes scroll!)
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    TextField("Lesson title shown on board", text: $controller.lessonTitle)
                        .textFieldStyle(.plain)
                        .font(controller.boardFont.titleFont(size: 19 * metrics.previewScale))
                        .foregroundStyle(controller.theme.primaryText)

                    if !controller.notes.isEmpty {
                        Text("\(controller.notes.count)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(controller.theme.mutedText)
                            .monospacedDigit()
                    }
                }
                .frame(width: metrics.effectiveWidth, alignment: .leading)
                .padding(.top, isNarrow ? 11 : 14)
                .padding(.bottom, isNarrow ? 8 : 10)

                Rectangle()
                    .fill(controller.theme.borderRuleColor)
                    .frame(width: metrics.effectiveWidth, height: controller.theme.isRuledPaper ? 2.0 : 1.25)

                if controller.layoutStyle == .cornell {
                    HStack(spacing: 0) {
                        Text("Headings")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(controller.theme.mutedText)
                            .frame(width: metrics.cueWidth, alignment: .leading)

                        Rectangle()
                            .fill(controller.theme.borderRuleColor)
                            .frame(width: metrics.dividerThickness, height: 26)
                            .padding(.horizontal, (metrics.cornellGap - metrics.dividerThickness) / 2)

                        Text("Notes")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(controller.theme.mutedText)
                            .frame(width: metrics.notesWidth, alignment: .leading)
                    }
                    .frame(width: metrics.effectiveWidth, alignment: .leading)

                    Rectangle()
                        .fill(controller.theme.isRuledPaper ? controller.theme.borderRuleColor.opacity(0.65) : controller.theme.dividerColor)
                        .frame(width: metrics.effectiveWidth, height: 1)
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
                        .frame(maxWidth: .infinity, minHeight: max(minCanvasHeight, Rp * 14))

                        Group {
                            if controller.notes.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Ready to capture lesson notes")
                                        .font(controller.boardFont.headingFont(size: 20 * metrics.previewScale))
                                        .foregroundStyle(controller.theme.primaryText.opacity(0.65))
                                    Text("Click Start (R) and say \"\(controller.wakePhrase)\" after a point, \"\(controller.vocabPhrase)\" for a bold vocabulary word and definition, \"\(controller.drawPhrase)\" for a drawing box, \"\(controller.newTopicPhrase)\" for a new heading, \"\(controller.scrubPhrase)\" to remove the last item, or \"\(controller.editPhrase)\" for single or multi-action edits.")
                                        .font(.system(size: 13))
                                        .foregroundStyle(controller.theme.mutedText)
                                        .lineSpacing(4)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.top, Rp)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else if controller.layoutStyle == .cornell {
                                previewCornellGrid(metrics: metrics)
                            } else {
                                previewStandardList(metrics: metrics)
                            }
                        }
                        .frame(width: metrics.effectiveWidth, alignment: .leading)
                        .padding(.bottom, Rp * 2)
                        .frame(maxWidth: .infinity, minHeight: max(minCanvasHeight, Rp * 14), alignment: .top)
                        .background(alignment: .top) {
                            if controller.layoutStyle == .cornell && !controller.notes.isEmpty {
                                HStack(spacing: 0) {
                                    Color.clear.frame(width: metrics.cueWidth)
                                    Rectangle()
                                        .fill(controller.theme.borderRuleColor)
                                        .frame(width: metrics.dividerThickness)
                                        .padding(.horizontal, (metrics.cornellGap - metrics.dividerThickness) / 2)
                                    Color.clear.frame(width: metrics.notesWidth)
                                }
                                .frame(width: metrics.effectiveWidth)
                                .frame(maxHeight: .infinity)
                                .allowsHitTesting(false)
                            }
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { newHeight in
                    if newHeight > 80 { previewScrollHeight = newHeight }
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

    private func previewCornellGrid(metrics: PreviewLayoutMetrics) -> some View {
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
                    headingSize: metrics.headingSize,
                    bodySize: metrics.bodySize,
                    rowHeight: metrics.rowHeight,
                    showNumbers: controller.showNumbers,
                    showTakeaways: controller.showTakeaways,
                    showDifferentiatedNote: controller.showDifferentiatedNote,
                    cueWidth: metrics.cueWidth,
                    notesWidth: metrics.notesWidth,
                    gap: metrics.cornellGap,
                    controller: controller
                )
                .id(note.id)
            }
        }
    }

    private func previewStandardList(metrics: PreviewLayoutMetrics) -> some View {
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
                    headingSize: metrics.headingSize + 2,
                    bodySize: metrics.bodySize,
                    rowHeight: metrics.rowHeight,
                    maxContentWidth: metrics.effectiveWidth,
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
    private func reviewPresenterConsole(width: CGFloat) -> some View {
        if let section = controller.currentReviewSection {
            let safeIdx = min(max(0, controller.reviewIndex), max(0, controller.notes.count - 1))
            let isCompactReview = width < 680
            let reviewRowHeight = controller.boardFont.ruledRowHeight(bodySize: 14.5, headingSize: 16.5)

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Label(isCompactReview ? "Lesson Review" : "Lesson Review Console", systemImage: "play.rectangle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .lineLimit(1)

                    Text("Topic \(safeIdx + 1) of \(controller.notes.count)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(isCompactReview
                         ? (controller.isReviewAnswerRevealed ? "Visible" : "Hidden")
                         : (controller.isReviewAnswerRevealed ? "Points Visible on Board" : "Points Hidden on Board"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(controller.isReviewAnswerRevealed ? .green : .orange)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill((controller.isReviewAnswerRevealed ? Color.green : Color.orange).opacity(0.14))
                        )
                }
                .padding(.horizontal, isCompactReview ? 12 : 18)
                .padding(.vertical, 10)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))

                Divider()

                ZStack {
                    RuledPaperBackgroundView(theme: controller.theme, lineSpacing: 30)

                    ScrollView {
                        VStack(spacing: isCompactReview ? 20 : 26) {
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
                                          ? controller.boardFont.vocabHeadingFont(size: isCompactReview ? 26 : 32)
                                          : controller.boardFont.headingFont(size: isCompactReview ? 26 : 32))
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
                                            scale: isCompactReview ? 0.85 : 0.9,
                                            compact: true,
                                            rowHeight: reviewRowHeight,
                                            maxAvailableWidth: min(360, max(160, width - 112))
                                        )
                                        .opacity(controller.isReviewAnswerRevealed ? 1.0 : 0.65)
                                    } else {
                                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                                            Text("•")
                                                .foregroundStyle(controller.theme.accentColor)
                                            Text(point.text)
                                                .font(controller.boardFont.takeawayFont(size: isCompactReview ? 16 : 18))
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
                            .padding(isCompactReview ? 14 : 20)
                            .frame(maxWidth: 640, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(controller.isReviewAnswerRevealed ? Color.green.opacity(0.5) : controller.theme.borderRuleColor.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: controller.isReviewAnswerRevealed ? [] : [6, 5]))
                            )
                        }
                        .padding(isCompactReview ? 20 : 32)
                        .frame(maxWidth: .infinity)
                    }
                }
                .preferredColorScheme(controller.theme.preferredColorScheme)

                Divider()

                VStack(spacing: 10) {
                    AdaptiveSplitRowLayout(horizontalSpacing: 8, verticalSpacing: 6) {
                        WrappingHStackLayout(horizontalSpacing: isCompactReview ? 6 : 10, verticalSpacing: 6) {
                            Button {
                                controller.previousReviewTopic()
                            } label: {
                                HStack(spacing: isCompactReview ? 4 : 6) {
                                    Image(systemName: "arrow.left")
                                    Text(isCompactReview ? "Prev" : "Previous")
                                        .fixedSize(horizontal: true, vertical: false)
                                    KeycapBadge(label: "←", dimmed: false)
                                }
                                .padding(.horizontal, isCompactReview ? 6 : 8)
                                .padding(.vertical, isCompactReview ? 4 : 6)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(isCompactReview ? .regular : .large)
                            .fixedSize()
                            .disabled(safeIdx == 0)

                            Button {
                                controller.toggleReviewReveal()
                            } label: {
                                HStack(spacing: isCompactReview ? 4 : 6) {
                                    Image(systemName: controller.isReviewAnswerRevealed ? "eye.slash" : "eye.fill")
                                    Text(isCompactReview
                                         ? (controller.isReviewAnswerRevealed ? "Hide" : "Reveal")
                                         : (controller.isReviewAnswerRevealed ? "Hide Points" : "Reveal Points"))
                                        .fixedSize(horizontal: true, vertical: false)
                                    KeycapBadge(label: "Space", dimmed: false, inverted: !controller.isReviewAnswerRevealed)
                                }
                                .padding(.horizontal, isCompactReview ? 6 : 12)
                                .padding(.vertical, isCompactReview ? 4 : 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(controller.isReviewAnswerRevealed ? .secondary : controller.theme.accentColor)
                            .controlSize(isCompactReview ? .regular : .large)
                            .fixedSize()

                            Button {
                                controller.nextReviewTopic()
                            } label: {
                                HStack(spacing: isCompactReview ? 4 : 6) {
                                    Text("Next")
                                        .fixedSize(horizontal: true, vertical: false)
                                    KeycapBadge(label: "→", dimmed: false)
                                    Image(systemName: "arrow.right")
                                }
                                .padding(.horizontal, isCompactReview ? 6 : 8)
                                .padding(.vertical, isCompactReview ? 4 : 6)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(isCompactReview ? .regular : .large)
                            .fixedSize()
                            .disabled(safeIdx >= controller.notes.count - 1)
                        }

                        Button {
                            controller.exitReviewMode()
                        } label: {
                            HStack(spacing: isCompactReview ? 4 : 6) {
                                Text(isCompactReview ? "Exit" : "Exit Review")
                                    .fixedSize(horizontal: true, vertical: false)
                                KeycapBadge(label: "V", dimmed: false)
                            }
                            .padding(.horizontal, isCompactReview ? 6 : 8)
                            .padding(.vertical, isCompactReview ? 4 : 6)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(isCompactReview ? .regular : .large)
                        .fixedSize()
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
                .padding(.horizontal, isCompactReview ? 12 : 16)
                .padding(.vertical, 12)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
            }
        }
    }

    // MARK: - Right Column: Live Transcript + Collapsible AI Context Window Meter

    private func liveTranscriptPane(width: CGFloat) -> some View {
        let hasEntries = !controller.liveTranscriptEntries.isEmpty || !controller.liveInProgressText.isEmpty
        let isTightHeader = width < 305 && hasEntries

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: isTightHeader ? 6 : 8) {
                Text(isTightHeader ? "Transcript" : "Live Transcript")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        controller.showContextMeter.toggle()
                    }
                } label: {
                    if isTightHeader {
                        Image(systemName: "gauge.with.dots.needle.33percent")
                            .font(.system(size: 11.5, weight: .medium))
                            .accessibilityLabel("Context")
                    } else {
                        Label("Context", systemImage: "gauge.with.dots.needle.33percent")
                            .font(.system(size: 11.5, weight: .medium))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .buttonStyle(.bordered)
                .tint(controller.showContextMeter ? controller.theme.accentColor : nil)
                .controlSize(.mini)
                .fixedSize()
                .help("Show or hide local AI context window consumption")

                if hasEntries {
                    if !controller.liveTranscriptEntries.isEmpty {
                        Button("Save…") {
                            controller.exportTranscript()
                        }
                        .font(.system(size: 12))
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    Button("Clear") {
                        controller.clearLiveTranscript()
                    }
                    .font(.system(size: 12))
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            if controller.showContextMeter {
                Divider()
                contextWindowMeterCard(width: width)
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
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.55))
    }

    private func contextWindowMeterCard(width: CGFloat) -> some View {
        let m = controller.contextMetrics
        let pct = Int(round(m.utilization * 100))
        let barColor: Color = m.utilization > 0.85 ? .red : (m.utilization > 0.65 ? .orange : .blue)
        let compactTopLabel = width < 295

        let presetButtons = HStack(spacing: 3) {
            ForEach(ContextCapacityPreset.allCases) { preset in
                Button(preset == .auto ? "Auto" : preset.rawValue) {
                    controller.setContextCapacityPreset(preset)
                }
                .font(.system(size: 9.5, weight: controller.contextCapacityPreset == preset ? .bold : .medium))
                .buttonStyle(.bordered)
                .tint(controller.contextCapacityPreset == preset ? .blue : nil)
                .controlSize(.mini)
                .fixedSize()
            }
        }
        .fixedSize()

        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(compactTopLabel
                     ? "\(m.usedTokens) / \(m.maxContextTokens) (\(pct)%)"
                     : "\(m.usedTokens) / \(m.maxContextTokens) tokens (\(pct)%)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text(m.isExactFromModel ? "exact" : "est.")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(m.isExactFromModel ? .green : .secondary)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill((m.isExactFromModel ? Color.green : Color.secondary).opacity(0.14)))

                Spacer(minLength: 4)

                Text("\(m.remainingTokens) free")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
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

            AdaptiveSplitRowLayout(horizontalSpacing: 8, verticalSpacing: 6) {
                Text("Sys \(m.systemTokens) · Board \(m.boardTokens) · Speech \(m.transcriptTokens)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                presetButtons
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
        let fgColor: Color = inverted
            ? Color.white.opacity(dimmed ? 0.55 : 0.95)
            : Color.primary.opacity(dimmed ? 0.35 : 0.78)
        let bgColor: Color = inverted
            ? Color.white.opacity(dimmed ? 0.12 : 0.22)
            : Color.primary.opacity(dimmed ? 0.04 : 0.09)
        let borderColor: Color = inverted
            ? Color.white.opacity(0.25)
            : Color.primary.opacity(dimmed ? 0.08 : 0.18)

        Text(label)
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .foregroundStyle(fgColor)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(RoundedRectangle(cornerRadius: 4).fill(bgColor))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(borderColor, lineWidth: 0.75))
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
                    Text("\(index + 1).")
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

                    shortcutRow(badge: "\"\(controller.wakePhrase)\"", desc: "Capture point (or \"let's note that\", \"write that down\", \"pop that on the board\", \"capture that\"). Say \"under heading 2\" to target an older heading.")
                    shortcutRow(badge: "\"\(controller.vocabPhrase)\"", desc: "Bold vocabulary word + definition (or \"vocab word\", \"vocabulary word\", \"key term\", \"glossary word\", \"define the word\")")
                    shortcutRow(badge: "\"\(controller.scrubPhrase)\"", desc: "Remove last point or heading (or \"scratch that\", \"erase that\", \"undo that\", \"take that off the board\")")
                    shortcutRow(badge: "\"\(controller.editPhrase)\"", desc: "Single or multi-action edit (or \"let's fix that\", \"update the board\", \"change heading 2\") — considers past and follow-up speech")
                    shortcutRow(badge: "\"\(controller.drawPhrase)\"", desc: "Reserve a Square, Rectangle, or Circle drawing box (or \"sketch that\", \"draw a rectangle\", \"leave a drawing space\")")
                    shortcutRow(badge: "\"\(controller.newTopicPhrase)\"", desc: "Start a new heading (or \"new heading\", \"next topic\", \"next section\", \"let's move on\", \"switch topics\")")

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
