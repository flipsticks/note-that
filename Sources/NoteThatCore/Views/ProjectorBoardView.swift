import SwiftUI

/// Dedicated, distraction-free classroom projection window.
/// Renders either the Standard single-column layout or the two-column Cornell layout
/// matching `controller.layoutStyle` (and matching the exported PDF).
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
            controller.theme.canvasColor
                .ignoresSafeArea()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if !trimmedTitle.isEmpty {
                            HStack(alignment: .center, spacing: 16) {
                                Text(trimmedTitle)
                                    .font(controller.boardFont.titleFont(size: 20 * min(1.25, controller.textScale)))
                                    .foregroundStyle(controller.theme.secondaryText)
                                    .lineLimit(1)

                                Spacer()

                                ProcessingIndicatorLight(
                                    isOn: controller.isProcessingNote,
                                    onColor: controller.theme.indicatorOnColor,
                                    offColor: controller.theme.indicatorOffColor,
                                    size: 10,
                                    hideWhenOff: true
                                )
                            }
                            .padding(.bottom, 16)

                            Rectangle()
                                .fill(controller.theme.dividerColor)
                                .frame(height: 1.25)
                        }

                        switch controller.layoutStyle {
                        case .standard:
                            standardBody
                        case .cornell:
                            cornellBody
                        }

                        Spacer(minLength: 96)
                    }
                    .frame(maxWidth: controller.layoutStyle == .cornell ? 1240 : 1040, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.width
                    } action: { newWidth in
                        if newWidth > 200 {
                            contentWidth = newWidth
                        }
                    }
                    .padding(.horizontal, 56)
                    .padding(.top, 40)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: controller.newestNoteID) { _, newID in
                    guard let newID else { return }
                    withAnimation(.easeOut(duration: 0.3)) {
                        proxy.scrollTo(newID, anchor: .bottom)
                    }
                }
            }

            if trimmedTitle.isEmpty {
                ProcessingIndicatorLight(
                    isOn: controller.isProcessingNote,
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

    // MARK: - Standard Single-Column Board

    @ViewBuilder
    private var standardBody: some View {
        if !controller.notes.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(controller.notes.enumerated()), id: \.element.id) { index, note in
                    StandardNoteRow(
                        index: index + 1,
                        note: note,
                        isNewest: note.id == controller.newestNoteID,
                        theme: controller.theme,
                        boardFont: controller.boardFont,
                        textScale: controller.textScale,
                        showNumbers: controller.showNumbers,
                        showTakeaway: controller.showTakeaways,
                        showDivider: index < controller.notes.count - 1
                    )
                    .id(note.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(.top, 24 * min(1.15, controller.textScale))
        }
    }

    // MARK: - Cornell Two-Column Board

    private var cornellBody: some View {
        let totalWidth = max(360, contentWidth)
        let cueWidth = floor(totalWidth * 0.35)
        let gap: CGFloat = 32
        let notesWidth = max(180, totalWidth - cueWidth - gap)

        return VStack(alignment: .leading, spacing: 0) {
            // Cornell Column Headers
            HStack(alignment: .center, spacing: 0) {
                Text("Cues & Headings")
                    .font(.system(size: 13 * min(1.2, controller.textScale), weight: .semibold))
                    .foregroundStyle(controller.theme.mutedText)
                    .frame(width: cueWidth, alignment: .leading)

                Rectangle()
                    .fill(controller.theme.dividerColor)
                    .frame(width: 1.25, height: 34)
                    .padding(.horizontal, (gap - 1.25) / 2)

                Text("Notes")
                    .font(.system(size: 13 * min(1.2, controller.textScale), weight: .semibold))
                    .foregroundStyle(controller.theme.mutedText)
                    .frame(width: notesWidth, alignment: .leading)
            }

            Rectangle()
                .fill(controller.theme.dividerColor)
                .frame(height: 1)

            // Cornell Rows
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(controller.notes.enumerated()), id: \.element.id) { index, note in
                    CornellNoteRow(
                        index: index + 1,
                        note: note,
                        isNewest: note.id == controller.newestNoteID,
                        theme: controller.theme,
                        boardFont: controller.boardFont,
                        textScale: controller.textScale,
                        showNumbers: controller.showNumbers,
                        showTakeaway: controller.showTakeaways,
                        cueWidth: cueWidth,
                        notesWidth: notesWidth,
                        gap: gap
                    )
                    .id(note.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
    }
}

private struct StandardNoteRow: View {
    let index: Int
    let note: ClassroomNote
    let isNewest: Bool
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let textScale: CGFloat
    let showNumbers: Bool
    let showTakeaway: Bool
    let showDivider: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: showNumbers ? 20 * min(1.2, textScale) : 0) {
                if showNumbers {
                    Text("\(index).")
                        .font(boardFont.indexFont(size: 24 * textScale))
                        .foregroundStyle(isNewest ? theme.accentColor : theme.mutedText)
                        .frame(width: 40 * textScale, alignment: .trailing)
                }

                VStack(alignment: .leading, spacing: 10 * textScale) {
                    Text(note.heading)
                        .font(boardFont.headingFont(size: 40 * textScale))
                        .foregroundStyle(theme.primaryText)
                        .lineSpacing(4 * textScale)
                        .fixedSize(horizontal: false, vertical: true)

                    let trimmedTakeaway = note.takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
                    if showTakeaway && !trimmedTakeaway.isEmpty {
                        Text(trimmedTakeaway)
                            .font(boardFont.takeawayFont(size: 21 * textScale))
                            .foregroundStyle(theme.secondaryText)
                            .lineSpacing(5 * textScale)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 26 * min(1.2, textScale))

            if showDivider {
                Rectangle()
                    .fill(theme.dividerColor.opacity(0.75))
                    .frame(height: 1)
                    .padding(.leading, showNumbers ? 60 * min(1.2, textScale) : 0)
            }
        }
    }
}

private struct CornellNoteRow: View {
    let index: Int
    let note: ClassroomNote
    let isNewest: Bool
    let theme: BoardTheme
    let boardFont: BoardFontStyle
    let textScale: CGFloat
    let showNumbers: Bool
    let showTakeaway: Bool
    let cueWidth: CGFloat
    let notesWidth: CGFloat
    let gap: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                // Left Cue / Heading column
                HStack(alignment: .firstTextBaseline, spacing: showNumbers ? 10 * min(1.15, textScale) : 0) {
                    if showNumbers {
                        Text("\(index).")
                            .font(boardFont.indexFont(size: 20 * textScale))
                            .foregroundStyle(isNewest ? theme.accentColor : theme.mutedText)
                    }
                    Text(note.heading)
                        .font(boardFont.headingFont(size: 28 * textScale))
                        .foregroundStyle(isNewest ? theme.primaryText : theme.primaryText.opacity(0.92))
                        .lineSpacing(4 * textScale)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: cueWidth, alignment: .leading)
                .padding(.vertical, 24 * min(1.15, textScale))

                // Continuous vertical Cornell divider
                Rectangle()
                    .fill(theme.dividerColor)
                    .frame(width: 1.25)
                    .padding(.horizontal, (gap - 1.25) / 2)

                // Right Notes / Takeaway column
                Group {
                    let trimmedTakeaway = note.takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
                    if showTakeaway && !trimmedTakeaway.isEmpty {
                        Text(trimmedTakeaway)
                            .font(boardFont.takeawayFont(size: 22 * textScale))
                            .foregroundStyle(theme.secondaryText)
                            .lineSpacing(6 * textScale)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Color.clear.frame(height: 1)
                    }
                }
                .frame(width: notesWidth, alignment: .leading)
                .padding(.vertical, 24 * min(1.15, textScale))
            }
            .fixedSize(horizontal: false, vertical: true)

            Rectangle()
                .fill(theme.dividerColor.opacity(0.65))
                .frame(height: 1)
        }
    }
}
