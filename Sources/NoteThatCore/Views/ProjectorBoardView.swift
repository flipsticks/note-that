import SwiftUI

/// Clean loose-leaf horizontal ruled lines (no punch holes, no yellow highlighting).
public struct RuledPaperBackgroundView: View {
    public let theme: BoardTheme
    public let lineSpacing: CGFloat

    public init(theme: BoardTheme, lineSpacing: CGFloat = 34) {
        self.theme = theme
        self.lineSpacing = lineSpacing
    }

    public var body: some View {
        ZStack {
            theme.canvasColor
            if let lineColor = theme.ruledLineColor {
                Canvas { context, size in
                    let step = max(20, lineSpacing)
                    var y = step
                    while y < size.height {
                        let rect = CGRect(x: 0, y: y, width: size.width, height: 1)
                        context.fill(Path(rect), with: .color(lineColor.opacity(0.85)))
                        y += step
                    }
                }
                .allowsHitTesting(false)
            }
        }
    }
}

/// Blank dashed shape reserved on the board so students draw/visualise the concept themselves.
public struct DiagramPlaceholderView: View {
    public let diagram: DiagramPlaceholder
    public let theme: BoardTheme
    public let boardFont: BoardFontStyle
    public let scale: CGFloat
    public let compact: Bool

    public init(
        diagram: DiagramPlaceholder,
        theme: BoardTheme,
        boardFont: BoardFontStyle,
        scale: CGFloat = 1.0,
        compact: Bool = false
    ) {
        self.diagram = diagram
        self.theme = theme
        self.boardFont = boardFont
        self.scale = scale
        self.compact = compact
    }

    private var frameSize: CGSize {
        let s = compact ? min(1.0, scale) : scale
        let base: CGFloat = compact ? 116 : 210
        switch diagram.shape {
        case .square:
            return CGSize(width: base * s, height: base * s)
        case .rectangle:
            return CGSize(width: base * 1.95 * s, height: base * 0.98 * s)
        case .circle:
            return CGSize(width: base * 1.04 * s, height: base * 1.04 * s)
        }
    }

    public var body: some View {
        let dash = StrokeStyle(lineWidth: compact ? 1.5 : 2.2, dash: compact ? [5, 4] : [8, 6])
        let size = frameSize

        ZStack {
            Group {
                switch diagram.shape {
                case .square:
                    RoundedRectangle(cornerRadius: compact ? 6 : 10)
                        .stroke(theme.diagramStrokeColor, style: dash)
                        .background(
                            RoundedRectangle(cornerRadius: compact ? 6 : 10)
                                .fill(theme.canvasColor.opacity(theme.isRuledPaper ? 0.55 : 0.25))
                        )
                case .rectangle:
                    RoundedRectangle(cornerRadius: compact ? 6 : 10)
                        .stroke(theme.diagramStrokeColor, style: dash)
                        .background(
                            RoundedRectangle(cornerRadius: compact ? 6 : 10)
                                .fill(theme.canvasColor.opacity(theme.isRuledPaper ? 0.55 : 0.25))
                        )
                case .circle:
                    Circle()
                        .stroke(theme.diagramStrokeColor, style: dash)
                        .background(
                            Circle()
                                .fill(theme.canvasColor.opacity(theme.isRuledPaper ? 0.55 : 0.25))
                        )
                }
            }

            VStack(spacing: compact ? 4 : 8) {
                Image(systemName: "pencil.and.outline")
                    .font(.system(size: (compact ? 13 : 20) * min(1.25, scale), weight: .regular))
                    .foregroundStyle(theme.mutedText)

                Text(diagram.label)
                    .font(boardFont.takeawayFont(size: (compact ? 11.5 : 17) * scale))
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .lineSpacing(compact ? 1.5 : 3)
                    .padding(.horizontal, diagram.shape == .circle ? (compact ? 14 : 26) : (compact ? 10 : 18))
            }
            .padding(compact ? 6 : 10)
        }
        .frame(maxWidth: size.width, minHeight: size.height)
        .frame(height: size.height)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(diagram.shape.rawValue) drawing space: \(diagram.label)")
    }
}

/// Dedicated, distraction-free classroom projection window.
/// Renders Cornell multi-point sections, Standard layout, Differentiated green-star summary
/// strictly on the newest item, Diagram Placeholders, Ruled Paper rows, and Lesson Review slides.
public struct ProjectorBoardView: View {
    @Bindable var controller: ClassroomSessionController
    @State private var contentWidth: CGFloat = 960

    public init(controller: ClassroomSessionController) {
        self.controller = controller
    }

    private var trimmedTitle: String {
        controller.lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var body: some View {
        ZStack(alignment: .topTrailing) {
            RuledPaperBackgroundView(
                theme: controller.theme,
                lineSpacing: 34 * min(1.25, controller.textScale)
            )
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
                .padding(.top, 24)
                .padding(.trailing, 28)
            }
        }
        .preferredColorScheme(controller.theme.preferredColorScheme)
        .frame(minWidth: 680, minHeight: 460)
    }

    // MARK: - Live Board Scroll Body

    private var liveBoardBody: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !trimmedTitle.isEmpty {
                        HStack(alignment: .center, spacing: 16) {
                            Text(trimmedTitle)
                                .font(controller.boardFont.titleFont(size: 22 * min(1.25, controller.textScale)))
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
                        .padding(.bottom, 14)

                        Rectangle()
                            .fill(controller.theme.borderRuleColor)
                            .frame(height: controller.theme.isRuledPaper ? 2.0 : 1.25)
                    }

                    switch controller.layoutStyle {
                    case .standard:
                        standardBody
                    case .cornell:
                        cornellBody
                    }

                    Spacer(minLength: 96)
                }
                .frame(maxWidth: controller.layoutStyle == .cornell ? 1280 : 1060, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { newWidth in
                    if newWidth > 200 {
                        contentWidth = newWidth
                    }
                }
                .padding(.horizontal, 56)
                .padding(.top, 38)
                .frame(maxWidth: .infinity)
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

    // MARK: - Standard Single-Column Board

    @ViewBuilder
    private var standardBody: some View {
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
                        showNumbers: controller.showNumbers,
                        showTakeaways: controller.showTakeaways,
                        showDifferentiatedNote: controller.showDifferentiatedNote,
                        showDivider: index < controller.notes.count - 1
                    )
                    .id(note.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(.top, 22 * min(1.15, controller.textScale))
        }
    }

    // MARK: - Cornell Two-Column Board

    private var cornellBody: some View {
        let totalWidth = max(360, contentWidth)
        let cueWidth = floor(totalWidth * 0.33)
        let gap: CGFloat = 34
        let dividerThickness: CGFloat = controller.theme.isRuledPaper ? 2.0 : 1.25
        let notesWidth = max(180, totalWidth - cueWidth - gap)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 0) {
                Text("Cues & Headings")
                    .font(.system(size: 13 * min(1.2, controller.textScale), weight: .semibold))
                    .foregroundStyle(controller.theme.mutedText)
                    .frame(width: cueWidth, alignment: .leading)

                Rectangle()
                    .fill(controller.theme.borderRuleColor)
                    .frame(width: dividerThickness, height: 34)
                    .padding(.horizontal, (gap - dividerThickness) / 2)

                Text("Notes")
                    .font(.system(size: 13 * min(1.2, controller.textScale), weight: .semibold))
                    .foregroundStyle(controller.theme.mutedText)
                    .frame(width: notesWidth, alignment: .leading)
            }

            Rectangle()
                .fill(controller.theme.isRuledPaper ? controller.theme.borderRuleColor.opacity(0.65) : controller.theme.dividerColor)
                .frame(height: 1)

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
                        showNumbers: controller.showNumbers,
                        showTakeaways: controller.showTakeaways,
                        showDifferentiatedNote: controller.showDifferentiatedNote,
                        cueWidth: cueWidth,
                        notesWidth: notesWidth,
                        gap: gap,
                        dividerThickness: dividerThickness
                    )
                    .id(note.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
    }

    // MARK: - Lesson Review Slide View (PowerPoint-style Recall)

    @ViewBuilder
    private var reviewPresentationBody: some View {
        if let section = controller.currentReviewSection {
            let safeIndex = min(max(0, controller.reviewIndex), max(0, controller.notes.count - 1))
            VStack(spacing: 0) {
                // Slide chrome header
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
                .padding(.top, 34)
                .padding(.bottom, 16)

                Rectangle()
                    .fill(controller.theme.borderRuleColor)
                    .frame(height: controller.theme.isRuledPaper ? 2.0 : 1.25)
                    .padding(.horizontal, 56)

                ScrollView {
                    VStack(spacing: 32 * min(1.2, controller.textScale)) {
                        Text(section.heading)
                            .font(controller.boardFont.headingFont(size: 50 * min(1.25, controller.textScale)))
                            .foregroundStyle(controller.theme.primaryText)
                            .multilineTextAlignment(.center)
                            .lineSpacing(8 * controller.textScale)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 1020)

                        if controller.isReviewAnswerRevealed {
                            VStack(alignment: .leading, spacing: 20 * min(1.15, controller.textScale)) {
                                ForEach(section.points) { point in
                                    if let diagram = point.diagram {
                                        HStack {
                                            Spacer()
                                            DiagramPlaceholderView(
                                                diagram: diagram,
                                                theme: controller.theme,
                                                boardFont: controller.boardFont,
                                                scale: min(1.15, controller.textScale),
                                                compact: false
                                            )
                                            Spacer()
                                        }
                                    } else {
                                        let trimmed = point.text.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if !trimmed.isEmpty {
                                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                                Text("•")
                                                    .font(controller.boardFont.headingFont(size: 28 * controller.textScale))
                                                    .foregroundStyle(controller.theme.accentColor)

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
                                    Text("No points captured under this heading yet.")
                                        .font(controller.boardFont.takeawayFont(size: 22 * controller.textScale))
                                        .foregroundStyle(controller.theme.mutedText)
                                }
                            }
                            .frame(maxWidth: 920, alignment: .leading)
                            .padding(.top, 8)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                        } else {
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(controller.theme.borderRuleColor.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
                                .frame(width: 300, height: 48)
                                .overlay {
                                    Text("What did we note here?")
                                        .font(controller.boardFont.takeawayFont(size: 16 * min(1.15, controller.textScale)))
                                        .foregroundStyle(controller.theme.mutedText)
                                }
                                .padding(.top, 16)
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 64)
                    .padding(.vertical, 56)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

// MARK: - Differentiated Note Row (Green Star — Only on Latest Capture)

private struct DifferentiatedStarLine: View {
    let text: String
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let scale: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8 * min(1.15, scale)) {
            Image(systemName: "star.fill")
                .font(.system(size: 15 * min(1.2, scale), weight: .semibold))
                .foregroundStyle(theme.differentiatedStarColor)

            Text(text)
                .font(boardFont.takeawayFont(size: 18 * min(1.2, scale)))
                .foregroundStyle(theme.differentiatedStarColor)
                .lineSpacing(3 * scale)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4 * min(1.1, scale))
        .padding(.leading, 18 * min(1.15, scale))
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
    }
}

// MARK: - Standard Single-Column Section Row

private struct StandardSectionRow: View {
    let index: Int
    let note: ClassroomNote
    let isNewestSection: Bool
    let newestPointID: UUID?
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let textScale: CGFloat
    let showNumbers: Bool
    let showTakeaways: Bool
    let showDifferentiatedNote: Bool
    let showDivider: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: showNumbers ? 20 * min(1.2, textScale) : 0) {
                if showNumbers {
                    Text("\(index).")
                        .font(boardFont.indexFont(size: 24 * textScale))
                        .foregroundStyle(isNewestSection ? theme.accentColor : theme.mutedText)
                        .frame(width: 42 * textScale, alignment: .trailing)
                }

                VStack(alignment: .leading, spacing: 12 * textScale) {
                    Text(note.heading)
                        .font(boardFont.headingFont(size: 38 * textScale))
                        .foregroundStyle(theme.primaryText)
                        .lineSpacing(4 * textScale)
                        .fixedSize(horizontal: false, vertical: true)

                    if showDifferentiatedNote && note.points.isEmpty && isNewestSection && !note.differentiatedHeading.isEmpty {
                        DifferentiatedStarLine(
                            text: note.differentiatedHeading,
                            theme: theme,
                            boardFont: boardFont,
                            scale: textScale
                        )
                    }

                    if showTakeaways && !note.points.isEmpty {
                        VStack(alignment: .leading, spacing: 10 * textScale) {
                            ForEach(note.points) { point in
                                VStack(alignment: .leading, spacing: 4) {
                                    if let diagram = point.diagram {
                                        DiagramPlaceholderView(
                                            diagram: diagram,
                                            theme: theme,
                                            boardFont: boardFont,
                                            scale: textScale,
                                            compact: false
                                        )
                                        .padding(.top, 4)
                                    } else {
                                        let trimmed = point.text.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if !trimmed.isEmpty {
                                            HStack(alignment: .firstTextBaseline, spacing: 10 * min(1.15, textScale)) {
                                                Text("•")
                                                    .font(boardFont.headingFont(size: 22 * textScale))
                                                    .foregroundStyle(point.id == newestPointID ? theme.accentColor : theme.mutedText)

                                                Text(trimmed)
                                                    .font(boardFont.takeawayFont(size: 22 * textScale))
                                                    .foregroundStyle(theme.secondaryText)
                                                    .lineSpacing(5 * textScale)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                        }
                                    }

                                    if showDifferentiatedNote && point.id == newestPointID && !point.differentiatedText.isEmpty {
                                        DifferentiatedStarLine(
                                            text: point.differentiatedText,
                                            theme: theme,
                                            boardFont: boardFont,
                                            scale: textScale
                                        )
                                    }
                                }
                                .id(point.id)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 24 * min(1.2, textScale))

            if showDivider {
                Rectangle()
                    .fill(theme.dividerColor.opacity(theme.isRuledPaper ? 0.95 : 0.75))
                    .frame(height: 1)
                    .padding(.leading, showNumbers ? 62 * min(1.2, textScale) : 0)
            }
        }
    }
}

// MARK: - Cornell Two-Column Section Row

private struct CornellSectionRow: View {
    let index: Int
    let note: ClassroomNote
    let isNewestSection: Bool
    let newestPointID: UUID?
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let textScale: CGFloat
    let showNumbers: Bool
    let showTakeaways: Bool
    let showDifferentiatedNote: Bool
    let cueWidth: CGFloat
    let notesWidth: CGFloat
    let gap: CGFloat
    let dividerThickness: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                // Left Cue / Heading column
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: showNumbers ? 10 * min(1.15, textScale) : 0) {
                        if showNumbers {
                            Text("\(index).")
                                .font(boardFont.indexFont(size: 20 * textScale))
                                .foregroundStyle(isNewestSection ? theme.accentColor : theme.mutedText)
                        }
                        Text(note.heading)
                            .font(boardFont.headingFont(size: 27 * textScale))
                            .foregroundStyle(isNewestSection ? theme.primaryText : theme.primaryText.opacity(0.92))
                            .lineSpacing(4 * textScale)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if showDifferentiatedNote && note.points.isEmpty && isNewestSection && !note.differentiatedHeading.isEmpty {
                        DifferentiatedStarLine(
                            text: note.differentiatedHeading,
                            theme: theme,
                            boardFont: boardFont,
                            scale: textScale * 0.92
                        )
                    }
                }
                .frame(width: cueWidth, alignment: .leading)
                .padding(.vertical, 22 * min(1.15, textScale))

                // Continuous vertical Cornell divider (red on Ruled Paper)
                Rectangle()
                    .fill(theme.borderRuleColor)
                    .frame(width: dividerThickness)
                    .padding(.horizontal, (gap - dividerThickness) / 2)

                // Right Notes / Bullet Points / Diagrams column
                VStack(alignment: .leading, spacing: 12 * min(1.15, textScale)) {
                    if showTakeaways && !note.points.isEmpty {
                        ForEach(note.points) { point in
                            VStack(alignment: .leading, spacing: 4) {
                                if let diagram = point.diagram {
                                    DiagramPlaceholderView(
                                        diagram: diagram,
                                        theme: theme,
                                        boardFont: boardFont,
                                        scale: textScale,
                                        compact: false
                                    )
                                    .padding(.vertical, 4)
                                } else {
                                    let trimmed = point.text.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !trimmed.isEmpty {
                                        HStack(alignment: .firstTextBaseline, spacing: 10 * min(1.15, textScale)) {
                                            Text("•")
                                                .font(boardFont.headingFont(size: 22 * textScale))
                                                .foregroundStyle(point.id == newestPointID ? theme.accentColor : theme.mutedText)

                                            Text(trimmed)
                                                .font(boardFont.takeawayFont(size: 22 * textScale))
                                                .foregroundStyle(theme.secondaryText)
                                                .lineSpacing(5 * textScale)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }

                                if showDifferentiatedNote && point.id == newestPointID && !point.differentiatedText.isEmpty {
                                    DifferentiatedStarLine(
                                        text: point.differentiatedText,
                                        theme: theme,
                                        boardFont: boardFont,
                                        scale: textScale
                                    )
                                }
                            }
                            .id(point.id)
                        }
                    } else {
                        Color.clear.frame(height: 1)
                    }
                }
                .frame(width: notesWidth, alignment: .leading)
                .padding(.vertical, 22 * min(1.15, textScale))
            }
            .fixedSize(horizontal: false, vertical: true)

            Rectangle()
                .fill(theme.dividerColor.opacity(theme.isRuledPaper ? 0.95 : 0.65))
                .frame(height: 1)
        }
    }
}
