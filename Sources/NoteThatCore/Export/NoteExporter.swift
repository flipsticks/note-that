import AppKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

public enum NoteExporter {
    public static func defaultSaveFolderURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
        return docs.appendingPathComponent("Note That", isDirectory: true)
    }

    public static func renderMarkdown(
        lessonTitle: String,
        date: Date = Date(),
        notes: [ClassroomNote],
        includeTakeaways: Bool = true
    ) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.timeStyle = .none

        let title = lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines: [String] = [
            "# \(title.isEmpty ? "Lesson Notes" : title)",
            "*\(formatter.string(from: date))*",
            ""
        ]

        if notes.isEmpty {
            lines.append("_No notes captured yet._")
        } else {
            for (index, note) in notes.enumerated() {
                if note.isVocabulary {
                    lines.append("## \(index + 1). **\(note.heading)** _(Vocab)_")
                } else {
                    lines.append("## \(index + 1). \(note.heading)")
                }
                if includeTakeaways {
                    let singleDef = note.isVocabulary && note.points.count == 1 && note.points.first?.diagram == nil
                    for point in note.points {
                        if let diagram = point.diagram {
                            let label = diagram.label.trimmingCharacters(in: .whitespacesAndNewlines)
                            lines.append("- _[\(diagram.shape.rawValue) drawing space: \(label)]_")
                        } else {
                            let text = point.text.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !text.isEmpty {
                                lines.append(singleDef ? text : "- \(text)")
                            }
                        }
                    }
                }
                lines.append("")
            }
        }

        return lines.joined(separator: "\n")
    }

    public static func renderTranscriptText(
        lessonTitle: String,
        date: Date = Date(),
        entries: [LiveTranscriptEntry]
    ) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .long
        dateFormatter.timeStyle = .short

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm:ss"

        let title = lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines: [String] = [
            "\(title.isEmpty ? "Lesson Notes" : title) — Transcript",
            dateFormatter.string(from: date),
            String(repeating: "-", count: 48),
            ""
        ]

        for entry in entries {
            let stamp = timeFormatter.string(from: entry.timestamp)
            let marker: String
            if let kind = entry.commandKind {
                marker = " [\(kind.rawValue)]"
            } else if entry.triggeredNote {
                marker = " [NOTE]"
            } else {
                marker = ""
            }
            lines.append("[\(stamp)]\(marker) \(entry.text)")
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    /// Renders a paginated PDF matching the selected `layoutStyle` (`Standard` or `Cornell`)
    /// and `theme` (including clean pale-blue ruled rows + red lines when `.ruledPaper` is active).
    public static func renderPDFData(
        lessonTitle: String,
        date: Date = Date(),
        notes: [ClassroomNote],
        includeTakeaways: Bool = true,
        fontStyle: BoardFontStyle = .serif,
        showNumbers: Bool = true,
        layoutStyle: NoteLayoutStyle = .cornell,
        theme: BoardTheme = .whiteboard
    ) -> Data? {
        BundledFontRegistry.registerAll()
        switch layoutStyle {
        case .cornell:
            return renderCornellPDFData(
                lessonTitle: lessonTitle,
                date: date,
                notes: notes,
                includeTakeaways: includeTakeaways,
                fontStyle: fontStyle,
                showNumbers: showNumbers,
                theme: theme
            )
        case .standard:
            return renderStandardPDFData(
                lessonTitle: lessonTitle,
                date: date,
                notes: notes,
                includeTakeaways: includeTakeaways,
                fontStyle: fontStyle,
                showNumbers: showNumbers,
                theme: theme
            )
        }
    }

    // MARK: - Shared PDF Drawing Helpers

    private static func drawRuledPaperBackgroundIfNeeded(
        pageWidth: CGFloat,
        pageHeight: CGFloat,
        theme: BoardTheme
    ) {
        guard theme.isRuledPaper else { return }
        theme.pdfCanvasColor.setFill()
        NSRect(x: 0, y: 0, width: pageWidth, height: pageHeight).fill()

        if let lineColor = theme.pdfRuledLineColor {
            lineColor.setFill()
            let spacing: CGFloat = 20
            var y: CGFloat = spacing
            while y < pageHeight {
                NSRect(x: 0, y: y, width: pageWidth, height: 0.65).fill()
                y += spacing
            }
        }
    }

    private static func diagramBoxSize(for shape: DiagramShape, maxWidth: CGFloat) -> CGSize {
        let clampedMax = max(110, maxWidth)
        switch shape {
        case .square:
            let side = min(180, clampedMax * 0.80)
            return CGSize(width: side, height: side)
        case .rectangle:
            let width = min(330, clampedMax * 0.96)
            return CGSize(width: width, height: min(170, width * 0.52))
        case .circle:
            let side = min(184, clampedMax * 0.80)
            return CGSize(width: side, height: side)
        }
    }

    private static func drawDiagramPlaceholder(
        _ diagram: DiagramPlaceholder,
        in rect: NSRect,
        theme: BoardTheme,
        bodyFont: NSFont
    ) {
        let strokeColor = theme.isRuledPaper
            ? theme.pdfSecondaryInk.withAlphaComponent(0.75)
            : NSColor(calibratedRed: 0.45, green: 0.49, blue: 0.56, alpha: 0.85)
        let fillColor = theme.pdfCanvasColor.withAlphaComponent(theme.isRuledPaper ? 0.65 : 1.0)

        let path: NSBezierPath
        if diagram.shape == .circle {
            path = NSBezierPath(ovalIn: rect)
        } else {
            path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        }

        fillColor.setFill()
        path.fill()

        let pattern: [CGFloat] = [5.0, 4.0]
        path.setLineDash(pattern, count: pattern.count, phase: 0)
        path.lineWidth = 1.25
        strokeColor.setStroke()
        path.stroke()

        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineSpacing = 2.5

        let labelFont = NSFont(descriptor: bodyFont.fontDescriptor, size: max(9.5, bodyFont.pointSize - 0.8)) ?? bodyFont
        let attrs: [NSAttributedString.Key: Any] = [
            .font: labelFont,
            .foregroundColor: theme.pdfSecondaryInk,
            .paragraphStyle: para
        ]
        let attrStr = NSAttributedString(string: diagram.label, attributes: attrs)
        let horizPad: CGFloat = diagram.shape == .circle ? 20 : 12
        let textMaxW = max(40, rect.width - horizPad * 2)
        let textRect = attrStr.boundingRect(
            with: NSSize(width: textMaxW, height: rect.height - 16),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let drawY = rect.minY + (rect.height - ceil(textRect.height)) * 0.5
        attrStr.draw(in: NSRect(x: rect.minX + horizPad, y: drawY, width: textMaxW, height: ceil(textRect.height) + 4))
    }

    private static func drawVocabHighlightRect(
        in rect: NSRect,
        theme: BoardTheme
    ) {
        let bgPath = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
        theme.pdfVocabHighlightFill.setFill()
        bgPath.fill()

        let barRect = NSRect(x: rect.minX, y: rect.minY, width: 2.5, height: rect.height)
        let barPath = NSBezierPath(roundedRect: barRect, xRadius: 1.25, yRadius: 1.25)
        theme.pdfVocabHighlightBorder.setFill()
        barPath.fill()
    }

    private static func measurePointsHeight(
        points: [NotePoint],
        width: CGFloat,
        bodyFont: NSFont,
        bodyPara: NSParagraphStyle,
        secondaryColor: NSColor,
        omitBullet: Bool = false
    ) -> CGFloat {
        guard !points.isEmpty else { return 0 }
        let bulletIndent: CGFloat = omitBullet ? 0 : 12
        let textWidth = max(40, width - bulletIndent)
        var total: CGFloat = 0

        for (i, point) in points.enumerated() {
            if let diagram = point.diagram {
                total += diagramBoxSize(for: diagram.shape, maxWidth: width).height + 4
            } else {
                let text = point.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    let attr = NSAttributedString(
                        string: text,
                        attributes: [.font: bodyFont, .foregroundColor: secondaryColor, .paragraphStyle: bodyPara]
                    )
                    total += ceil(attr.boundingRect(
                        with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
                        options: [.usesLineFragmentOrigin, .usesFontLeading]
                    ).height) + 2
                }
            }
            if i < points.count - 1 {
                total += 7
            }
        }
        return total
    }

    private static func drawPoints(
        points: [NotePoint],
        atX x: CGFloat,
        startY: CGFloat,
        width: CGFloat,
        bodyFont: NSFont,
        bulletFont: NSFont,
        bodyPara: NSParagraphStyle,
        theme: BoardTheme,
        omitBullet: Bool = false
    ) {
        let bulletIndent: CGFloat = omitBullet ? 0 : 12
        let textWidth = max(40, width - bulletIndent)
        var y = startY

        for (i, point) in points.enumerated() {
            if let diagram = point.diagram {
                let box = diagramBoxSize(for: diagram.shape, maxWidth: width)
                drawDiagramPlaceholder(
                    diagram,
                    in: NSRect(x: x, y: y + 2, width: box.width, height: box.height),
                    theme: theme,
                    bodyFont: bodyFont
                )
                y += box.height + 4
            } else {
                let text = point.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    if !omitBullet {
                        let bulletAttr = NSAttributedString(
                            string: "•",
                            attributes: [.font: bulletFont, .foregroundColor: theme.pdfMutedInk]
                        )
                        bulletAttr.draw(at: NSPoint(x: x, y: y))
                    }

                    let attr = NSAttributedString(
                        string: text,
                        attributes: [.font: bodyFont, .foregroundColor: theme.pdfSecondaryInk, .paragraphStyle: bodyPara]
                    )
                    let h = ceil(attr.boundingRect(
                        with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
                        options: [.usesLineFragmentOrigin, .usesFontLeading]
                    ).height)
                    attr.draw(in: NSRect(x: x + bulletIndent, y: y, width: textWidth, height: h + 4))
                    y += h + 2
                }
            }
            if i < points.count - 1 {
                y += 7
            }
        }
    }

    // MARK: - Standard Single-Column PDF

    private static func renderStandardPDFData(
        lessonTitle: String,
        date: Date,
        notes: [ClassroomNote],
        includeTakeaways: Bool,
        fontStyle: BoardFontStyle,
        showNumbers: Bool,
        theme: BoardTheme
    ) -> Data? {
        let pageWidth: CGFloat = 612
        let pageHeight: CGFloat = 792
        let marginX: CGFloat = 52
        let marginTop: CGFloat = 50
        let marginBottom: CGFloat = 50
        let contentWidth = pageWidth - marginX * 2

        let pdfData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)

        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let cgContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return nil
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .long
        dateFormatter.timeStyle = .none

        let title = lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTitle = title.isEmpty ? "Lesson Notes" : title
        let dateString = dateFormatter.string(from: date)

        let titleFont = fontStyle.pdfHeadingFont(size: 21)
        let metaFont = fontStyle.pdfBodyFont(size: 10.5)
        let numFont = fontStyle.pdfBodyFont(size: 13.5)
        let headingFont = fontStyle.pdfHeadingFont(size: 15.5)
        let vocabHeadingFont = fontStyle.pdfVocabHeadingFont(size: 15.5)
        let bodyFont = fontStyle.pdfBodyFont(size: 11.4)
        let bulletFont = fontStyle.pdfHeadingFont(size: 12)
        let footerFont = NSFont(name: "Avenir Next", size: 9) ?? NSFont.systemFont(ofSize: 9)

        let headingPara = NSMutableParagraphStyle()
        headingPara.lineSpacing = 3

        let bodyPara = NSMutableParagraphStyle()
        bodyPara.lineSpacing = 4

        var currentPage = 0
        var cursorY: CGFloat = 0

        func drawFooter(pageNumber: Int) {
            let attrs: [NSAttributedString.Key: Any] = [.font: footerFont, .foregroundColor: theme.pdfMutedInk]
            let leftText = NSAttributedString(string: effectiveTitle, attributes: attrs)
            let rightText = NSAttributedString(string: "Page \(pageNumber)", attributes: attrs)
            let footerY = pageHeight - marginBottom + 16
            leftText.draw(at: NSPoint(x: marginX, y: footerY))
            rightText.draw(at: NSPoint(x: pageWidth - marginX - rightText.size().width, y: footerY))
        }

        func beginPage() {
            if currentPage > 0 {
                drawFooter(pageNumber: currentPage)
                NSGraphicsContext.restoreGraphicsState()
                cgContext.endPDFPage()
            }
            currentPage += 1
            cgContext.beginPDFPage(nil)
            cgContext.translateBy(x: 0, y: pageHeight)
            cgContext.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cgContext, flipped: true)
            drawRuledPaperBackgroundIfNeeded(pageWidth: pageWidth, pageHeight: pageHeight, theme: theme)
            cursorY = marginTop
        }

        beginPage()

        let titleAttr = NSAttributedString(
            string: effectiveTitle,
            attributes: [.font: titleFont, .foregroundColor: theme.pdfPrimaryInk]
        )
        let titleHeight = ceil(titleAttr.boundingRect(
            with: NSSize(width: contentWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        ).height)
        titleAttr.draw(in: NSRect(x: marginX, y: cursorY, width: contentWidth, height: titleHeight + 2))
        cursorY += titleHeight + 4

        let dateAttr = NSAttributedString(
            string: dateString,
            attributes: [.font: metaFont, .foregroundColor: theme.pdfSecondaryInk]
        )
        dateAttr.draw(at: NSPoint(x: marginX, y: cursorY))
        cursorY += dateAttr.size().height + 12

        theme.pdfBorderRuleColor.setFill()
        NSRect(x: marginX, y: cursorY, width: contentWidth, height: theme.isRuledPaper ? 1.6 : 1.1).fill()
        cursorY += 20

        let indentX: CGFloat = showNumbers ? 30 : 0
        let textX = marginX + indentX
        let textWidth = contentWidth - indentX

        for (index, note) in notes.enumerated() {
            let effectiveHeadingFont = note.isVocabulary ? vocabHeadingFont : headingFont
            let headingAttr = NSAttributedString(
                string: note.heading,
                attributes: [.font: effectiveHeadingFont, .foregroundColor: theme.pdfPrimaryInk, .paragraphStyle: headingPara]
            )
            let headingMeasureW = note.isVocabulary ? max(40, textWidth - 16) : textWidth
            let headingBounds = headingAttr.boundingRect(
                with: NSSize(width: headingMeasureW, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            let headingHeight = ceil(headingBounds.height)
            let pts = includeTakeaways ? note.points : []
            let omitBullet = note.isVocabulary && pts.count == 1 && pts.first?.diagram == nil
            let ptsHeight = measurePointsHeight(
                points: pts,
                width: textWidth,
                bodyFont: bodyFont,
                bodyPara: bodyPara,
                secondaryColor: theme.pdfSecondaryInk,
                omitBullet: omitBullet
            )

            let blockHeight = headingHeight + (ptsHeight > 0 ? ptsHeight + 8 : 0) + 22
            if cursorY + blockHeight > pageHeight - marginBottom - 12 && cursorY > marginTop + 20 {
                beginPage()
            }

            if showNumbers {
                let numAttr = NSAttributedString(
                    string: "\(index + 1).",
                    attributes: [.font: numFont, .foregroundColor: theme.pdfAccentColor]
                )
                numAttr.draw(at: NSPoint(x: marginX, y: cursorY + 2))
            }

            if note.isVocabulary {
                let highlightW = min(textWidth, ceil(headingBounds.width) + 16)
                drawVocabHighlightRect(
                    in: NSRect(x: textX, y: cursorY - 2, width: highlightW, height: headingHeight + 4),
                    theme: theme
                )
                headingAttr.draw(in: NSRect(x: textX + 8, y: cursorY, width: headingMeasureW, height: headingHeight + 4))
            } else {
                headingAttr.draw(in: NSRect(x: textX, y: cursorY, width: textWidth, height: headingHeight + 4))
            }
            cursorY += headingHeight

            if !pts.isEmpty {
                cursorY += 8
                drawPoints(
                    points: pts,
                    atX: textX,
                    startY: cursorY,
                    width: textWidth,
                    bodyFont: bodyFont,
                    bulletFont: bulletFont,
                    bodyPara: bodyPara,
                    theme: theme,
                    omitBullet: omitBullet
                )
                cursorY += ptsHeight
            }

            cursorY += 20
            if index < notes.count - 1 {
                theme.pdfSoftRuleColor.setFill()
                NSRect(x: textX, y: cursorY - 10, width: textWidth, height: 0.75).fill()
            }
        }

        drawFooter(pageNumber: currentPage)
        NSGraphicsContext.restoreGraphicsState()
        cgContext.endPDFPage()
        cgContext.closePDF()
        return pdfData as Data
    }

    // MARK: - Cornell Two-Column PDF (No Summary Box — Matches Live Board)

    private static func renderCornellPDFData(
        lessonTitle: String,
        date: Date = Date(),
        notes: [ClassroomNote],
        includeTakeaways: Bool = true,
        fontStyle: BoardFontStyle = .serif,
        showNumbers: Bool = true,
        theme: BoardTheme = .whiteboard
    ) -> Data? {
        let pageWidth: CGFloat = 612   // US Letter 8.5 in
        let pageHeight: CGFloat = 792  // US Letter 11 in
        let marginX: CGFloat = 46
        let marginTop: CGFloat = 46
        let marginBottom: CGFloat = 48
        let contentWidth = pageWidth - marginX * 2

        let cueColumnWidth: CGFloat = floor(contentWidth * 0.33)
        let columnGap: CGFloat = 20
        let dividerX: CGFloat = marginX + cueColumnWidth + (columnGap * 0.5)
        let notesColumnX: CGFloat = marginX + cueColumnWidth + columnGap
        let notesColumnWidth: CGFloat = contentWidth - cueColumnWidth - columnGap

        let pdfData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)

        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let cgContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return nil
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .long
        dateFormatter.timeStyle = .none

        let title = lessonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTitle = title.isEmpty ? "Lesson Notes" : title
        let dateString = dateFormatter.string(from: date)

        let titleFont = fontStyle.pdfHeadingFont(size: 20)
        let metaFont = fontStyle.pdfBodyFont(size: 10.5)
        let columnLabelFont = NSFont(name: "Avenir Next Demi Bold", size: 9.5) ?? NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        let cueFont = fontStyle.pdfHeadingFont(size: 12.5)
        let vocabCueFont = fontStyle.pdfVocabHeadingFont(size: 12.5)
        let bodyFont = fontStyle.pdfBodyFont(size: 11.1)
        let bulletFont = fontStyle.pdfHeadingFont(size: 11.5)
        let footerFont = NSFont(name: "Avenir Next", size: 9) ?? NSFont.systemFont(ofSize: 9)

        let cuePara = NSMutableParagraphStyle()
        cuePara.lineSpacing = 3

        let bodyPara = NSMutableParagraphStyle()
        bodyPara.lineSpacing = 4

        var currentPage = 0
        var cursorY: CGFloat = 0
        var columnsStartY: CGFloat = 0
        var pageHasVerticalDivider = false

        func drawPageChrome(pageNumber: Int, verticalEndY: CGFloat) {
            if pageHasVerticalDivider && verticalEndY > columnsStartY {
                theme.pdfBorderRuleColor.setFill()
                let thickness: CGFloat = theme.isRuledPaper ? 1.5 : 1.0
                NSRect(x: dividerX, y: columnsStartY, width: thickness, height: verticalEndY - columnsStartY).fill()
            }

            let footerAttrs: [NSAttributedString.Key: Any] = [
                .font: footerFont,
                .foregroundColor: theme.pdfMutedInk
            ]
            let leftText = NSAttributedString(string: "\(effectiveTitle)  •  Cornell Notes", attributes: footerAttrs)
            let rightText = NSAttributedString(string: "Page \(pageNumber)", attributes: footerAttrs)
            let footerY = pageHeight - marginBottom + 16
            leftText.draw(at: NSPoint(x: marginX, y: footerY))
            let rightSize = rightText.size()
            rightText.draw(at: NSPoint(x: pageWidth - marginX - rightSize.width, y: footerY))
        }

        func beginPage(isFirstPage: Bool) {
            if currentPage > 0 {
                drawPageChrome(pageNumber: currentPage, verticalEndY: pageHeight - marginBottom)
                NSGraphicsContext.restoreGraphicsState()
                cgContext.endPDFPage()
            }

            currentPage += 1
            cgContext.beginPDFPage(nil)
            cgContext.translateBy(x: 0, y: pageHeight)
            cgContext.scaleBy(x: 1, y: -1)

            let nsContext = NSGraphicsContext(cgContext: cgContext, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsContext
            drawRuledPaperBackgroundIfNeeded(pageWidth: pageWidth, pageHeight: pageHeight, theme: theme)
            cursorY = marginTop

            if isFirstPage {
                let titleAttr = NSAttributedString(
                    string: effectiveTitle,
                    attributes: [.font: titleFont, .foregroundColor: theme.pdfPrimaryInk]
                )
                let titleBounds = titleAttr.boundingRect(
                    with: NSSize(width: contentWidth - 140, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading]
                )
                titleAttr.draw(in: NSRect(x: marginX, y: cursorY, width: contentWidth - 140, height: ceil(titleBounds.height) + 2))

                let dateAttr = NSAttributedString(
                    string: dateString,
                    attributes: [.font: metaFont, .foregroundColor: theme.pdfSecondaryInk]
                )
                let dateSize = dateAttr.size()
                dateAttr.draw(at: NSPoint(x: pageWidth - marginX - dateSize.width, y: cursorY + 4))

                cursorY += max(ceil(titleBounds.height), dateSize.height) + 12

                theme.pdfBorderRuleColor.setFill()
                NSRect(x: marginX, y: cursorY, width: contentWidth, height: theme.isRuledPaper ? 1.6 : 1.25).fill()
                cursorY += 10
            }

            columnsStartY = cursorY
            pageHasVerticalDivider = true
            let colAttrs: [NSAttributedString.Key: Any] = [
                .font: columnLabelFont,
                .foregroundColor: theme.pdfMutedInk
            ]
            NSAttributedString(string: "HEADINGS", attributes: colAttrs)
                .draw(at: NSPoint(x: marginX, y: cursorY))
            NSAttributedString(string: "NOTES", attributes: colAttrs)
                .draw(at: NSPoint(x: notesColumnX, y: cursorY))

            cursorY += 18
            (theme.isRuledPaper ? theme.pdfBorderRuleColor.withAlphaComponent(0.65) : theme.pdfSoftRuleColor).setFill()
            NSRect(x: marginX, y: cursorY, width: contentWidth, height: 0.75).fill()
            cursorY += 14
        }

        beginPage(isFirstPage: true)

        let bodyLimitY = pageHeight - marginBottom - 10

        for (index, note) in notes.enumerated() {
            let prefix = showNumbers ? "\(index + 1). " : ""
            let effectiveCueFont = note.isVocabulary ? vocabCueFont : cueFont
            let cueMeasureW = note.isVocabulary ? max(40, cueColumnWidth - 16) : cueColumnWidth
            let cueAttr = NSAttributedString(
                string: prefix + note.heading,
                attributes: [
                    .font: effectiveCueFont,
                    .foregroundColor: theme.pdfPrimaryInk,
                    .paragraphStyle: cuePara
                ]
            )
            let cueBounds = cueAttr.boundingRect(
                with: NSSize(width: cueMeasureW, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            let cueHeight = ceil(cueBounds.height)

            let pts = includeTakeaways ? note.points : []
            let omitBullet = note.isVocabulary && pts.count == 1 && pts.first?.diagram == nil
            let notesHeight = measurePointsHeight(
                points: pts,
                width: notesColumnWidth,
                bodyFont: bodyFont,
                bodyPara: bodyPara,
                secondaryColor: theme.pdfSecondaryInk,
                omitBullet: omitBullet
            )

            let minRowHeight: CGFloat = pts.isEmpty ? 36 : 26
            let rowContentHeight = max(minRowHeight, max(cueHeight, notesHeight))
            let rowTotalHeight = rowContentHeight + 22

            if cursorY + rowTotalHeight > bodyLimitY && cursorY > columnsStartY + 40 {
                beginPage(isFirstPage: false)
            }

            if note.isVocabulary {
                let highlightW = min(cueColumnWidth, ceil(cueBounds.width) + 16)
                drawVocabHighlightRect(
                    in: NSRect(x: marginX, y: cursorY - 2, width: highlightW, height: cueHeight + 4),
                    theme: theme
                )
                cueAttr.draw(in: NSRect(x: marginX + 8, y: cursorY, width: cueMeasureW, height: cueHeight + 4))
            } else {
                cueAttr.draw(in: NSRect(x: marginX, y: cursorY, width: cueColumnWidth, height: cueHeight + 4))
            }

            if !pts.isEmpty {
                drawPoints(
                    points: pts,
                    atX: notesColumnX,
                    startY: cursorY,
                    width: notesColumnWidth,
                    bodyFont: bodyFont,
                    bulletFont: bulletFont,
                    bodyPara: bodyPara,
                    theme: theme,
                    omitBullet: omitBullet
                )
            }

            cursorY += rowContentHeight + 11
            theme.pdfSoftRuleColor.setFill()
            NSRect(x: marginX, y: cursorY, width: contentWidth, height: 0.65).fill()
            cursorY += 11
        }

        drawPageChrome(pageNumber: currentPage, verticalEndY: pageHeight - marginBottom)
        NSGraphicsContext.restoreGraphicsState()
        cgContext.endPDFPage()
        cgContext.closePDF()

        return pdfData as Data
    }

    // MARK: - Automatic Notes Save & Transcript Save

    @discardableResult
    public static func autoSaveNotes(
        to folderURL: URL,
        lessonTitle: String,
        sessionDate: Date,
        notes: [ClassroomNote],
        includeTakeaways: Bool,
        fontStyle: BoardFontStyle,
        showNumbers: Bool,
        layoutStyle: NoteLayoutStyle = .cornell,
        theme: BoardTheme = .whiteboard
    ) -> URL? {
        guard !notes.isEmpty else { return nil }
        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
            let stem = datedFileStem(lessonTitle: lessonTitle, date: sessionDate)

            let mdURL = folderURL.appendingPathComponent("\(stem).md")
            let md = renderMarkdown(
                lessonTitle: lessonTitle,
                date: sessionDate,
                notes: notes,
                includeTakeaways: includeTakeaways
            )
            try md.write(to: mdURL, atomically: true, encoding: .utf8)

            let suffix = layoutStyle == .cornell ? " — Cornell Notes.pdf" : ".pdf"
            let pdfURL = folderURL.appendingPathComponent("\(stem)\(suffix)")
            if let pdfData = renderPDFData(
                lessonTitle: lessonTitle,
                date: sessionDate,
                notes: notes,
                includeTakeaways: includeTakeaways,
                fontStyle: fontStyle,
                showNumbers: showNumbers,
                layoutStyle: layoutStyle,
                theme: theme
            ) {
                try pdfData.write(to: pdfURL, options: .atomic)
                return pdfURL
            }
            return mdURL
        } catch {
            return nil
        }
    }

    @discardableResult
    public static func saveTranscriptFile(
        to folderURL: URL,
        lessonTitle: String,
        sessionDate: Date,
        entries: [LiveTranscriptEntry]
    ) -> URL? {
        guard !entries.isEmpty else { return nil }
        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
            let stem = datedFileStem(lessonTitle: lessonTitle, date: sessionDate)
            let url = folderURL.appendingPathComponent("\(stem) — Transcript.txt")
            let content = renderTranscriptText(lessonTitle: lessonTitle, date: sessionDate, entries: entries)
            try content.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - Interactive Save Panels & Clipboard

    @MainActor
    public static func copyMarkdownToClipboard(
        lessonTitle: String,
        notes: [ClassroomNote],
        includeTakeaways: Bool
    ) {
        let md = renderMarkdown(lessonTitle: lessonTitle, notes: notes, includeTakeaways: includeTakeaways)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(md, forType: .string)
    }

    @MainActor
    public static func saveMarkdownPanel(
        lessonTitle: String,
        notes: [ClassroomNote],
        includeTakeaways: Bool
    ) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "\(sanitizedFileName(lessonTitle)).md"
        panel.title = "Export Notes as Markdown"

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let md = renderMarkdown(lessonTitle: lessonTitle, notes: notes, includeTakeaways: includeTakeaways)
        try? md.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @MainActor
    public static func savePDFPanel(
        lessonTitle: String,
        notes: [ClassroomNote],
        includeTakeaways: Bool,
        fontStyle: BoardFontStyle,
        showNumbers: Bool,
        layoutStyle: NoteLayoutStyle = .cornell,
        theme: BoardTheme = .whiteboard
    ) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        let suffix = layoutStyle == .cornell ? " — Cornell Notes.pdf" : ".pdf"
        panel.nameFieldStringValue = "\(sanitizedFileName(lessonTitle))\(suffix)"
        panel.title = layoutStyle == .cornell ? "Export Cornell Notes (PDF)" : "Export Notes (PDF)"

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard let data = renderPDFData(
            lessonTitle: lessonTitle,
            notes: notes,
            includeTakeaways: includeTakeaways,
            fontStyle: fontStyle,
            showNumbers: showNumbers,
            layoutStyle: layoutStyle,
            theme: theme
        ) else {
            return nil
        }
        try? data.write(to: url, options: .atomic)
        return url
    }

    @MainActor
    public static func saveTranscriptPanel(
        lessonTitle: String,
        entries: [LiveTranscriptEntry]
    ) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(sanitizedFileName(lessonTitle)) — Transcript.txt"
        panel.title = "Save Session Transcript"

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let text = renderTranscriptText(lessonTitle: lessonTitle, entries: entries)
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func datedFileStem(lessonTitle: String, date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let base = sanitizedFileName(lessonTitle)
        return "\(df.string(from: date)) — \(base)"
    }

    private static func sanitizedFileName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "Lesson Notes" : trimmed
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        return base.components(separatedBy: invalid).joined(separator: "-")
    }
}
