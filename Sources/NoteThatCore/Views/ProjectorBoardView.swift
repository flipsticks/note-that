import SwiftUI

/// Clean loose-leaf horizontal ruled lines (no punch holes, no yellow highlighting).
/// Draws lines at exact multiples of `lineSpacing` (`R, 2R, 3R...`) so text rests cleanly on every row.
public struct RuledPaperBackgroundView: View {
    public let theme: BoardTheme
    public let lineSpacing: CGFloat
    public let drawRows: Bool

    public init(theme: BoardTheme, lineSpacing: CGFloat = 34, drawRows: Bool = true) {
        self.theme = theme
        self.lineSpacing = lineSpacing
        self.drawRows = drawRows
    }

    public var body: some View {
        ZStack {
            theme.canvasColor
            if drawRows, let lineColor = theme.ruledLineColor {
                Canvas { context, size in
                    let step = max(18, lineSpacing)
                    var y = step
                    while y <= size.height + 1 {
                        let rect = CGRect(x: 0, y: floor(y) - 0.5, width: size.width, height: 1)
                        context.fill(Path(rect), with: .color(lineColor.opacity(0.9)))
                        y += step
                    }
                }
                .allowsHitTesting(false)
            }
        }
    }
}

/// Blank dashed shape reserved on the board so students draw/visualise the concept themselves.
/// Sizes cleanly to an exact multiple of the ruled row height (`7 * R` on projector, `6 * Rp` on preview).
public struct DiagramPlaceholderView: View {
    public let diagram: DiagramPlaceholder
    public let theme: BoardTheme
    public let boardFont: BoardFontStyle
    public let scale: CGFloat
    public let compact: Bool
    public let rowHeight: CGFloat?
    public let maxAvailableWidth: CGFloat?

    public init(
        diagram: DiagramPlaceholder,
        theme: BoardTheme,
        boardFont: BoardFontStyle,
        scale: CGFloat = 1.0,
        compact: Bool = false,
        rowHeight: CGFloat? = nil,
        maxAvailableWidth: CGFloat? = nil
    ) {
        self.diagram = diagram
        self.theme = theme
        self.boardFont = boardFont
        self.scale = scale
        self.compact = compact
        self.rowHeight = rowHeight
        self.maxAvailableWidth = maxAvailableWidth
    }

    private var slotHeight: CGFloat {
        if let rowHeight {
            return rowHeight * (compact ? 6.0 : 7.0)
        }
        return compact ? 168 : 266
    }

    private var boxSize: CGSize {
        let boxH = max(compact ? 110 : 180, slotHeight - 10)
        let maxW = maxAvailableWidth ?? (compact ? 360 : 680)
        switch diagram.shape {
        case .square:
            let side = min(boxH, maxW)
            return CGSize(width: side, height: side)
        case .rectangle:
            let width = min(maxW, boxH * 1.85)
            return CGSize(width: Swift.max(120, width), height: boxH)
        case .circle:
            let side = min(boxH, maxW)
            return CGSize(width: side, height: side)
        }
    }

    public var body: some View {
        let dash = StrokeStyle(lineWidth: compact ? 1.6 : 2.3, dash: compact ? [6, 4] : [9, 6])
        let size = boxSize

        ZStack {
            Group {
                switch diagram.shape {
                case .square, .rectangle:
                    RoundedRectangle(cornerRadius: compact ? 8 : 12)
                        .stroke(theme.diagramStrokeColor, style: dash)
                        .background(
                            RoundedRectangle(cornerRadius: compact ? 8 : 12)
                                .fill(theme.canvasColor.opacity(theme.isRuledPaper ? 0.58 : 0.25))
                        )
                case .circle:
                    Circle()
                        .stroke(theme.diagramStrokeColor, style: dash)
                        .background(
                            Circle()
                                .fill(theme.canvasColor.opacity(theme.isRuledPaper ? 0.58 : 0.25))
                        )
                }
            }

            VStack(spacing: compact ? 6 : 10) {
                Image(systemName: "pencil.and.outline")
                    .font(.system(size: (compact ? 15 : 22) * min(1.2, scale), weight: .regular))
                    .foregroundStyle(theme.mutedText)

                Text(diagram.label)
                    .font(boardFont.takeawayFont(size: (compact ? 13 : 19) * scale))
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .lineSpacing(compact ? 2 : 4)
                    .padding(.horizontal, diagram.shape == .circle ? (compact ? 18 : 34) : (compact ? 14 : 24))
            }
            .padding(compact ? 8 : 14)
        }
        .frame(width: size.width, height: size.height)
        .frame(height: slotHeight, alignment: .center)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(diagram.shape.rawValue) drawing space: \(diagram.label)")
    }
}

/// Dedicated, distraction-free classroom projection window.
/// - Class / Lesson Title (and Cornell column headers) are **pinned at the top** outside the ScrollView.
/// - Every heading, bullet line, and differentiated note aligns squarely to adaptive ruled rows `R`.
/// - Drawing placeholders reserve an exact **7 ruled rows**.
public struct ProjectorBoardView: View {
    @Bindable var controller: ClassroomSessionController
    @State private var viewportWidth: CGFloat = 960
    @State private var viewportHeight: CGFloat = 600

    public init(controller: ClassroomSessionController) {
        self.controller = controller
    }

    private var trimmedTitle: String {
        controller.lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var bodyFontSize: CGFloat { 22 * controller.textScale }
    private var headingFontSize: CGFloat { 25 * controller.textScale }
    private var diffFontSize: CGFloat { 18 * controller.textScale }

    private var rowHeight: CGFloat {
        controller.boardFont.ruledRowHeight(bodySize: bodyFontSize, headingSize: headingFontSize)
    }

    private var horizontalPadding: CGFloat { 52 }
    private var maxContentWidth: CGFloat { controller.layoutStyle == .cornell ? 1320 : 1080 }

    private var effectiveContentWidth: CGFloat {
        min(maxContentWidth, max(360, viewportWidth - horizontalPadding * 2))
    }

    private var cornellGap: CGFloat { 34 }
    private var cornellDividerThickness: CGFloat { controller.theme.isRuledPaper ? 2.0 : 1.25 }
    private var cornellCueWidth: CGFloat { floor(effectiveContentWidth * 0.33) }
    private var cornellNotesWidth: CGFloat { max(180, effectiveContentWidth - cornellCueWidth - cornellGap) }

    public var body: some View {
        ZStack(alignment: .topTrailing) {
            controller.theme.canvasColor
                .ignoresSafeArea()

            if controller.isReviewMode {
                reviewPresentationBody
                    .transition(.opacity)
            } else {
                liveBoardBody
                    .transition(.opacity)
            }

            if trimmedTitle.isEmpty && !controller.isReviewMode {
                ProcessingIndicatorLight(
                    isOn: controller.isAnyProcessingActive,
                    onColor: controller.theme.indicatorOnColor,
                    offColor: controller.theme.indicatorOffColor,
                    size: 10,
                    hideWhenOff: true
                )
                .padding(.top, 20)
                .padding(.trailing, 26)
            }
        }
        .preferredColorScheme(controller.theme.preferredColorScheme)
        .frame(minWidth: 680, minHeight: 460)
    }

    // MARK: - Live Board (Pinned Title + Scroll-Synced Ruled Grid)

    private var liveBoardBody: some View {
        let R = rowHeight
        return VStack(spacing: 0) {
            // PINNED HEADER (stays fixed while notes scroll underneath!)
            VStack(spacing: 0) {
                if !trimmedTitle.isEmpty {
                    HStack(alignment: .center, spacing: 16) {
                        Text(trimmedTitle)
                            .font(controller.boardFont.titleFont(size: 26 * min(1.25, controller.textScale)))
                            .foregroundStyle(controller.theme.primaryText)
                            .lineLimit(1)

                        Spacer()

                        ProcessingIndicatorLight(
                            isOn: controller.isAnyProcessingActive,
                            onColor: controller.theme.indicatorOnColor,
                            offColor: controller.theme.indicatorOffColor,
                            size: 10,
                            hideWhenOff: true
                        )
                    }
                    .frame(maxWidth: maxContentWidth, alignment: .leading)
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, 24)
                    .padding(.bottom, 14)

                    Rectangle()
                        .fill(controller.theme.borderRuleColor)
                        .frame(height: controller.theme.isRuledPaper ? 2.0 : 1.25)
                        .frame(maxWidth: maxContentWidth)
                        .padding(.horizontal, horizontalPadding)
                }

                if controller.layoutStyle == .cornell {
                    HStack(alignment: .center, spacing: 0) {
                        Text("Headings")
                            .font(.system(size: 13 * min(1.2, controller.textScale), weight: .semibold))
                            .foregroundStyle(controller.theme.mutedText)
                            .frame(width: cornellCueWidth, alignment: .leading)

                        Rectangle()
                            .fill(controller.theme.borderRuleColor)
                            .frame(width: cornellDividerThickness, height: 32)
                            .padding(.horizontal, (cornellGap - cornellDividerThickness) / 2)

                        Text("Notes")
                            .font(.system(size: 13 * min(1.2, controller.textScale), weight: .semibold))
                            .foregroundStyle(controller.theme.mutedText)
                            .frame(width: cornellNotesWidth, alignment: .leading)
                    }
                    .frame(maxWidth: maxContentWidth, alignment: .leading)
                    .padding(.horizontal, horizontalPadding)

                    Rectangle()
                        .fill(controller.theme.isRuledPaper ? controller.theme.borderRuleColor.opacity(0.65) : controller.theme.dividerColor)
                        .frame(height: 1)
                        .frame(maxWidth: maxContentWidth)
                        .padding(.horizontal, horizontalPadding)
                }
            }
            .frame(maxWidth: .infinity)
            .background(controller.theme.canvasColor)

            // SCROLLING ROW-ALIGNED NOTES AREA
            ScrollViewReader { proxy in
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        // Scroll-synced ruled lines covering at least the full viewport height
                        RuledPaperBackgroundView(
                            theme: controller.theme,
                            lineSpacing: R,
                            drawRows: controller.theme.isRuledPaper
                        )
                        .frame(maxWidth: .infinity, minHeight: max(viewportHeight - 90, R * 16))

                        // Centered content block aligned strictly to row multiples of R
                        Group {
                            switch controller.layoutStyle {
                            case .standard:
                                standardBody(rowHeight: R)
                            case .cornell:
                                cornellBody(rowHeight: R)
                            }
                        }
                        .frame(width: effectiveContentWidth, alignment: .leading)
                        .padding(.horizontal, horizontalPadding)
                        .padding(.bottom, R * 3)
                        .frame(maxWidth: .infinity, minHeight: max(viewportHeight - 90, R * 16), alignment: .top)
                        .background(alignment: .top) {
                            if controller.layoutStyle == .cornell {
                                // Continuous vertical Cornell border line running down the full scroll height
                                HStack(spacing: 0) {
                                    Color.clear.frame(width: cornellCueWidth)
                                    Rectangle()
                                        .fill(controller.theme.borderRuleColor)
                                        .frame(width: cornellDividerThickness)
                                        .padding(.horizontal, (cornellGap - cornellDividerThickness) / 2)
                                    Color.clear.frame(width: cornellNotesWidth)
                                }
                                .frame(width: effectiveContentWidth)
                                .frame(maxHeight: .infinity)
                                .allowsHitTesting(false)
                            }
                        }
                    }
                }
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { newSize in
                    if newSize.width > 200 { viewportWidth = newSize.width }
                    if newSize.height > 120 { viewportHeight = newSize.height }
                }
                .onChange(of: controller.newestPointID) { _, newPointID in
                    if let newPointID {
                        withAnimation(.easeOut(duration: 0.3)) {
                            proxy.scrollTo(newPointID, anchor: .bottom)
                        }
                    } else if let newSecID = controller.newestSectionID {
                        withAnimation(.easeOut(duration: 0.3)) {
                            proxy.scrollTo(newSecID, anchor: .bottom)
                        }
                    }
                }
                .onChange(of: controller.newestSectionID) { _, newSecID in
                    guard controller.newestPointID == nil, let newSecID else { return }
                    withAnimation(.easeOut(duration: 0.3)) {
                        proxy.scrollTo(newSecID, anchor: .bottom)
                    }
                }
            }
        }
    }

    // MARK: - Standard Single-Column Board

    @ViewBuilder
    private func standardBody(rowHeight R: CGFloat) -> some View {
        if !controller.notes.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(controller.notes.enumerated()), id: \.element.id) { index, note in
                    StandardSectionRow(
                        index: index + 1,
                        note: note,
                        isNewestSection: note.id == controller.newestSectionID,
                        newestPointID: controller.newestPointID,
                        theme: controller.theme,
                        boardFont: controller.boardFont,
                        textScale: controller.textScale,
                        headingSize: headingFontSize,
                        bodySize: bodyFontSize,
                        diffSize: diffFontSize,
                        rowHeight: R,
                        maxContentWidth: effectiveContentWidth,
                        showNumbers: controller.showNumbers,
                        showTakeaways: controller.showTakeaways,
                        showDifferentiatedNote: controller.showDifferentiatedNote,
                        showDivider: index < controller.notes.count - 1
                    )
                    .id(note.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
    }

    // MARK: - Cornell Two-Column Board

    private func cornellBody(rowHeight R: CGFloat) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(controller.notes.enumerated()), id: \.element.id) { index, note in
                CornellSectionRow(
                    index: index + 1,
                    note: note,
                    isNewestSection: note.id == controller.newestSectionID,
                    newestPointID: controller.newestPointID,
                    theme: controller.theme,
                    boardFont: controller.boardFont,
                    textScale: controller.textScale,
                    headingSize: headingFontSize,
                    bodySize: bodyFontSize,
                    diffSize: diffFontSize,
                    rowHeight: R,
                    showNumbers: controller.showNumbers,
                    showTakeaways: controller.showTakeaways,
                    showDifferentiatedNote: controller.showDifferentiatedNote,
                    cueWidth: cornellCueWidth,
                    notesWidth: cornellNotesWidth,
                    gap: cornellGap
                )
                .id(note.id)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
    }

    // MARK: - Lesson Review Slide View (PowerPoint-style Recall)

    @ViewBuilder
    private var reviewPresentationBody: some View {
        if let section = controller.currentReviewSection {
            let safeIndex = min(max(0, controller.reviewIndex), max(0, controller.notes.count - 1))
            let R = rowHeight
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 14) {
                    Text(trimmedTitle.isEmpty ? "Lesson Review" : trimmedTitle)
                        .font(controller.boardFont.takeawayFont(size: 16 * min(1.2, controller.textScale)))
                        .foregroundStyle(controller.theme.mutedText)
                        .lineLimit(1)

                    Spacer()

                    Text("Topic \(safeIndex + 1) of \(controller.notes.count)")
                        .font(.system(size: 14 * min(1.15, controller.textScale), weight: .semibold))
                        .foregroundStyle(controller.theme.accentColor)
                        .monospacedDigit()
                }
                .padding(.horizontal, 56)
                .padding(.top, 30)
                .padding(.bottom, 14)

                Rectangle()
                    .fill(controller.theme.borderRuleColor)
                    .frame(height: controller.theme.isRuledPaper ? 2.0 : 1.25)
                    .padding(.horizontal, 56)

                ScrollView {
                    ZStack(alignment: .top) {
                        RuledPaperBackgroundView(
                            theme: controller.theme,
                            lineSpacing: R,
                            drawRows: controller.theme.isRuledPaper
                        )
                        .frame(maxWidth: .infinity, minHeight: max(viewportHeight - 90, R * 16))

                        VStack(spacing: R) {
                            VStack(spacing: 12) {
                                if section.isVocabulary {
                                    Text("VOCABULARY")
                                        .font(.system(size: 12.5 * min(1.2, controller.textScale), weight: .bold))
                                        .tracking(1.1)
                                        .foregroundStyle(controller.theme.vocabHighlightBorder)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule().fill(controller.theme.vocabHighlightFill)
                                        )
                                }

                                Text(section.heading)
                                    .font(section.isVocabulary
                                          ? controller.boardFont.vocabHeadingFont(size: 48 * min(1.25, controller.textScale))
                                          : controller.boardFont.headingFont(size: 48 * min(1.25, controller.textScale)))
                                    .fontWeight(section.isVocabulary ? .bold : .regular)
                                    .foregroundStyle(controller.theme.primaryText)
                                    .multilineTextAlignment(.center)
                                    .lineSpacing(6 * controller.textScale)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, section.isVocabulary ? 18 : 0)
                                    .padding(.vertical, section.isVocabulary ? 6 : 0)
                                    .background {
                                        if section.isVocabulary {
                                            RoundedRectangle(cornerRadius: 10)
                                                .fill(controller.theme.vocabHighlightFill)
                                        }
                                    }
                            }
                            .frame(maxWidth: 1020)
                            .padding(.top, R)

                            if controller.isReviewAnswerRevealed {
                                VStack(alignment: .leading, spacing: R * 0.5) {
                                    ForEach(section.points) { point in
                                        if let diagram = point.diagram {
                                            HStack {
                                                Spacer()
                                                DiagramPlaceholderView(
                                                    diagram: diagram,
                                                    theme: controller.theme,
                                                    boardFont: controller.boardFont,
                                                    scale: min(1.15, controller.textScale),
                                                    compact: false,
                                                    rowHeight: R,
                                                    maxAvailableWidth: min(720, effectiveContentWidth)
                                                )
                                                Spacer()
                                            }
                                        } else {
                                            let trimmed = point.text.trimmingCharacters(in: .whitespacesAndNewlines)
                                            if !trimmed.isEmpty {
                                                HStack(alignment: .firstTextBaseline, spacing: (section.isVocabulary && section.points.count == 1) ? 0 : 14) {
                                                    if !(section.isVocabulary && section.points.count == 1) {
                                                        Text("•")
                                                            .font(controller.boardFont.headingFont(size: 28 * controller.textScale))
                                                            .foregroundStyle(controller.theme.accentColor)
                                                    }

                                                    Text(trimmed)
                                                        .font(controller.boardFont.takeawayFont(size: 28 * min(1.2, controller.textScale)))
                                                        .foregroundStyle(controller.theme.secondaryText)
                                                        .lineSpacing(6 * controller.textScale)
                                                        .fixedSize(horizontal: false, vertical: true)
                                                }
                                            }
                                        }
                                    }

                                    if section.points.isEmpty {
                                        Text(section.isVocabulary ? "No definition captured yet." : "No points captured under this heading yet.")
                                            .font(controller.boardFont.takeawayFont(size: 22 * controller.textScale))
                                            .foregroundStyle(controller.theme.mutedText)
                                    }
                                }
                                .frame(maxWidth: 920, alignment: .leading)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                            } else {
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(controller.theme.borderRuleColor.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
                                    .frame(width: 300, height: 48)
                                    .overlay {
                                        Text(section.isVocabulary ? "What does this word mean?" : "What did we note here?")
                                            .font(controller.boardFont.takeawayFont(size: 16 * min(1.15, controller.textScale)))
                                            .foregroundStyle(controller.theme.mutedText)
                                    }
                                    .transition(.opacity)
                            }
                        }
                        .padding(.horizontal, 64)
                        .padding(.bottom, R * 2)
                        .frame(maxWidth: .infinity)
                    }
                }
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { newSize in
                    if newSize.width > 200 { viewportWidth = newSize.width }
                    if newSize.height > 120 { viewportHeight = newSize.height }
                }
            }
        }
    }
}

// MARK: - Baseline-Grid Aligned Text Helpers

/// Aligns every wrapped line of a `Text` block squarely onto ruled lines spaced by `rowHeight`
/// so line 1 rests on `R`, line 2 on `2R`, etc., and total block height is an exact integer multiple of `R`.
public struct BaselineAlignedText: View {
    public let text: String
    public let font: Font
    public let naturalLineHeight: CGFloat
    public let rowHeight: CGFloat
    public let color: Color

    public init(
        text: String,
        font: Font,
        naturalLineHeight: CGFloat,
        rowHeight: CGFloat,
        color: Color
    ) {
        self.text = text
        self.font = font
        self.naturalLineHeight = naturalLineHeight
        self.rowHeight = rowHeight
        self.color = color
    }

    public var body: some View {
        let gap = max(0, rowHeight - naturalLineHeight)
        let bottomPad: CGFloat = 2
        let topPad = max(0, gap - bottomPad)

        Text(text)
            .font(font)
            .foregroundStyle(color)
            .lineSpacing(gap)
            .padding(.top, topPad)
            .padding(.bottom, bottomPad)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct DifferentiatedStarLine: View {
    let text: String
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let fontSize: CGFloat
    let rowHeight: CGFloat

    var body: some View {
        let natH = boardFont.measuredBodyLineHeight(size: fontSize)
        let gap = max(0, rowHeight - natH)
        let bottomPad: CGFloat = 2
        let topPad = max(0, gap - bottomPad)

        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "star.fill")
                .font(.system(size: max(11, fontSize * 0.78), weight: .semibold))
                .foregroundStyle(theme.differentiatedStarColor)

            Text(text)
                .font(boardFont.takeawayFont(size: fontSize))
                .foregroundStyle(theme.differentiatedStarColor)
                .lineSpacing(gap)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, topPad)
        .padding(.bottom, bottomPad)
        .padding(.leading, 18)
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
    }
}

// MARK: - Standard Single-Column Section Row (Exact R multiples)

private struct VocabHighlightBackground: View {
    let theme: BoardTheme

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(theme.vocabHighlightFill)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(theme.vocabHighlightBorder)
                    .frame(width: 3)
            }
    }
}

private struct StandardSectionRow: View {
    let index: Int
    let note: ClassroomNote
    let isNewestSection: Bool
    let newestPointID: UUID?
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let textScale: CGFloat
    let headingSize: CGFloat
    let bodySize: CGFloat
    let diffSize: CGFloat
    let rowHeight: CGFloat
    let maxContentWidth: CGFloat
    let showNumbers: Bool
    let showTakeaways: Bool
    let showDifferentiatedNote: Bool
    let showDivider: Bool

    var body: some View {
        let headNatH = note.isVocabulary
            ? boardFont.measuredVocabHeadingLineHeight(size: headingSize)
            : boardFont.measuredHeadingLineHeight(size: headingSize)
        let bodyNatH = boardFont.measuredBodyLineHeight(size: bodySize)
        let omitBullet = note.isVocabulary && note.points.count == 1 && note.points.first?.diagram == nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: showNumbers ? 16 : 0) {
                if showNumbers {
                    BaselineAlignedText(
                        text: "\(index).",
                        font: boardFont.indexFont(size: headingSize * 0.85),
                        naturalLineHeight: headNatH,
                        rowHeight: rowHeight,
                        color: isNewestSection ? theme.accentColor : theme.mutedText
                    )
                    .frame(width: 42 * textScale, alignment: .trailing)
                }

                VStack(alignment: .leading, spacing: 0) {
                    if note.isVocabulary {
                        let gap = max(0, rowHeight - headNatH)
                        let topPad = max(0, gap - 2)
                        Text(note.heading)
                            .font(boardFont.vocabHeadingFont(size: headingSize))
                            .fontWeight(.bold)
                            .foregroundStyle(theme.primaryText)
                            .lineSpacing(gap)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 10)
                            .padding(.trailing, 8)
                            .background {
                                VocabHighlightBackground(theme: theme)
                            }
                            .padding(.top, topPad)
                            .padding(.bottom, 2)
                    } else {
                        BaselineAlignedText(
                            text: note.heading,
                            font: boardFont.headingFont(size: headingSize),
                            naturalLineHeight: headNatH,
                            rowHeight: rowHeight,
                            color: theme.primaryText
                        )
                    }

                    if showDifferentiatedNote && note.points.isEmpty && isNewestSection && !note.differentiatedHeading.isEmpty {
                        DifferentiatedStarLine(
                            text: note.differentiatedHeading,
                            theme: theme,
                            boardFont: boardFont,
                            fontSize: diffSize,
                            rowHeight: rowHeight
                        )
                    }

                    if showTakeaways && !note.points.isEmpty {
                        ForEach(note.points) { point in
                            VStack(alignment: .leading, spacing: 0) {
                                if let diagram = point.diagram {
                                    DiagramPlaceholderView(
                                        diagram: diagram,
                                        theme: theme,
                                        boardFont: boardFont,
                                        scale: textScale,
                                        compact: false,
                                        rowHeight: rowHeight,
                                        maxAvailableWidth: maxContentWidth - (showNumbers ? 64 : 8)
                                    )
                                } else {
                                    let trimmed = point.text.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !trimmed.isEmpty {
                                        let gap = max(0, rowHeight - bodyNatH)
                                        let topPad = max(0, gap - 2)
                                        HStack(alignment: .firstTextBaseline, spacing: omitBullet ? 0 : 10) {
                                            if !omitBullet {
                                                Text("•")
                                                    .font(boardFont.headingFont(size: bodySize))
                                                    .foregroundStyle(point.id == newestPointID ? theme.accentColor : theme.mutedText)
                                            }

                                            Text(trimmed)
                                                .font(boardFont.takeawayFont(size: bodySize))
                                                .foregroundStyle(theme.secondaryText)
                                                .lineSpacing(gap)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        .padding(.top, topPad)
                                        .padding(.bottom, 2)
                                    }
                                }

                                if showDifferentiatedNote && point.id == newestPointID && !point.differentiatedText.isEmpty {
                                    DifferentiatedStarLine(
                                        text: point.differentiatedText,
                                        theme: theme,
                                        boardFont: boardFont,
                                        fontSize: diffSize,
                                        rowHeight: rowHeight
                                    )
                                }
                            }
                            .id(point.id)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // One clean blank ruled row between sections; divider sits ON the row boundary with zero extra height.
            Color.clear
                .frame(height: rowHeight)
                .overlay(alignment: .bottom) {
                    if showDivider {
                        Rectangle()
                            .fill(theme.dividerColor.opacity(theme.isRuledPaper ? 0.95 : 0.75))
                            .frame(height: 1)
                            .padding(.leading, showNumbers ? 58 * textScale : 0)
                    }
                }
        }
    }
}

// MARK: - Cornell Two-Column Section Row (Exact R multiples)

private struct CornellSectionRow: View {
    let index: Int
    let note: ClassroomNote
    let isNewestSection: Bool
    let newestPointID: UUID?
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let textScale: CGFloat
    let headingSize: CGFloat
    let bodySize: CGFloat
    let diffSize: CGFloat
    let rowHeight: CGFloat
    let showNumbers: Bool
    let showTakeaways: Bool
    let showDifferentiatedNote: Bool
    let cueWidth: CGFloat
    let notesWidth: CGFloat
    let gap: CGFloat

    var body: some View {
        let headNatH = note.isVocabulary
            ? boardFont.measuredVocabHeadingLineHeight(size: headingSize)
            : boardFont.measuredHeadingLineHeight(size: headingSize)
        let bodyNatH = boardFont.measuredBodyLineHeight(size: bodySize)
        let omitBullet = note.isVocabulary && note.points.count == 1 && note.points.first?.diagram == nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                // Left Headings Column
                VStack(alignment: .leading, spacing: 0) {
                    let hGap = max(0, rowHeight - headNatH)
                    let hTopPad = max(0, hGap - 2)
                    HStack(alignment: .firstTextBaseline, spacing: showNumbers ? 8 : 0) {
                        if showNumbers {
                            Text("\(index).")
                                .font(boardFont.indexFont(size: headingSize * 0.8))
                                .foregroundStyle(isNewestSection ? theme.accentColor : theme.mutedText)
                        }
                        if note.isVocabulary {
                            Text(note.heading)
                                .font(boardFont.vocabHeadingFont(size: headingSize))
                                .fontWeight(.bold)
                                .foregroundStyle(theme.primaryText)
                                .lineSpacing(hGap)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.leading, 10)
                                .padding(.trailing, 8)
                                .background {
                                    VocabHighlightBackground(theme: theme)
                                }
                        } else {
                            Text(note.heading)
                                .font(boardFont.headingFont(size: headingSize))
                                .foregroundStyle(isNewestSection ? theme.primaryText : theme.primaryText.opacity(0.92))
                                .lineSpacing(hGap)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, hTopPad)
                    .padding(.bottom, 2)

                    if showDifferentiatedNote && note.points.isEmpty && isNewestSection && !note.differentiatedHeading.isEmpty {
                        DifferentiatedStarLine(
                            text: note.differentiatedHeading,
                            theme: theme,
                            boardFont: boardFont,
                            fontSize: diffSize,
                            rowHeight: rowHeight
                        )
                    }
                }
                .frame(width: cueWidth, alignment: .leading)

                Color.clear
                    .frame(width: gap)

                // Right Notes / Bullet Points / 7-row Diagrams column
                VStack(alignment: .leading, spacing: 0) {
                    if showTakeaways && !note.points.isEmpty {
                        ForEach(note.points) { point in
                            VStack(alignment: .leading, spacing: 0) {
                                if let diagram = point.diagram {
                                    DiagramPlaceholderView(
                                        diagram: diagram,
                                        theme: theme,
                                        boardFont: boardFont,
                                        scale: textScale,
                                        compact: false,
                                        rowHeight: rowHeight,
                                        maxAvailableWidth: notesWidth - 4
                                    )
                                } else {
                                    let trimmed = point.text.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !trimmed.isEmpty {
                                        let bGap = max(0, rowHeight - bodyNatH)
                                        let bTopPad = max(0, bGap - 2)
                                        HStack(alignment: .firstTextBaseline, spacing: omitBullet ? 0 : 10) {
                                            if !omitBullet {
                                                Text("•")
                                                    .font(boardFont.headingFont(size: bodySize))
                                                    .foregroundStyle(point.id == newestPointID ? theme.accentColor : theme.mutedText)
                                            }

                                            Text(trimmed)
                                                .font(boardFont.takeawayFont(size: bodySize))
                                                .foregroundStyle(theme.secondaryText)
                                                .lineSpacing(bGap)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        .padding(.top, bTopPad)
                                        .padding(.bottom, 2)
                                    }
                                }

                                if showDifferentiatedNote && point.id == newestPointID && !point.differentiatedText.isEmpty {
                                    DifferentiatedStarLine(
                                        text: point.differentiatedText,
                                        theme: theme,
                                        boardFont: boardFont,
                                        fontSize: diffSize,
                                        rowHeight: rowHeight
                                    )
                                }
                            }
                            .id(point.id)
                        }
                    } else {
                        Color.clear.frame(height: rowHeight)
                    }
                }
                .frame(width: notesWidth, alignment: .leading)
            }

            // One clean blank ruled row between Cornell sections; horizontal divider overlaid with zero height drift.
            Color.clear
                .frame(height: rowHeight)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(theme.dividerColor.opacity(theme.isRuledPaper ? 0.95 : 0.65))
                        .frame(height: 1)
                }
        }
    }
}
