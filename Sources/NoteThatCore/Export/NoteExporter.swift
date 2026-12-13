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
                lines.append("## \(index + 1). \(note.heading)")
                let takeaway = note.takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
                if includeTakeaways, !takeaway.isEmpty {
                    lines.append(takeaway)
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
            let marker = entry.triggeredNote ? " [NOTE]" : ""
            lines.append("[\(stamp)]\(marker) \(entry.text)")
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    /// Renders a clean, paginated PDF matching the selected `layoutStyle` (`Standard` or `Cornell`).
    public static func renderPDFData(
        lessonTitle: String,
        date: Date = Date(),
        notes: [ClassroomNote],
        includeTakeaways: Bool = true,
        fontStyle: BoardFontStyle = .serif,
        showNumbers: Bool = true,
        layoutStyle: NoteLayoutStyle = .cornell
    ) -> Data? {
        switch layoutStyle {
        case .cornell:
            return renderCornellPDFData(
                lessonTitle: lessonTitle,
                date: date,
                notes: notes,
                includeTakeaways: includeTakeaways,
                fontStyle: fontStyle,
                showNumbers: showNumbers
            )
        case .standard:
            return renderStandardPDFData(
                lessonTitle: lessonTitle,
                date: date,
                notes: notes,
                includeTakeaways: includeTakeaways,
                fontStyle: fontStyle,
                showNumbers: showNumbers
            )
        }
    }

    private static func renderStandardPDFData(
        lessonTitle: String,
        date: Date,
        notes: [ClassroomNote],
        includeTakeaways: Bool,
        fontStyle: BoardFontStyle,
        showNumbers: Bool
    ) -> Data? {
        let pageWidth: CGFloat = 612
        let pageHeight: CGFloat = 792
        let marginX: CGFloat = 52
        let marginTop: CGFloat = 52
        let marginBottom: CGFloat = 52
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

        let inkColor = NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
        let secondaryColor = NSColor(calibratedRed: 0.34, green: 0.36, blue: 0.41, alpha: 1.0)
        let labelColor = NSColor(calibratedRed: 0.47, green: 0.50, blue: 0.55, alpha: 1.0)
        let accentColor = NSColor(calibratedRed: 0.145, green: 0.388, blue: 0.875, alpha: 1.0)
        let ruleColor = NSColor(calibratedRed: 0.88, green: 0.89, blue: 0.92, alpha: 1.0)

        let titleFont = fontStyle.pdfHeadingFont(size: 21)
        let metaFont = fontStyle.pdfBodyFont(size: 10.5)
        let numFont = fontStyle.pdfBodyFont(size: 13.5)
        let headingFont = fontStyle.pdfHeadingFont(size: 15.5)
        let bodyFont = fontStyle.pdfBodyFont(size: 11.5)
        let footerFont = NSFont(name: "Avenir Next", size: 9) ?? NSFont.systemFont(ofSize: 9)

        let headingPara = NSMutableParagraphStyle()
        headingPara.lineSpacing = 3

        let bodyPara = NSMutableParagraphStyle()
        bodyPara.lineSpacing = 4

        var currentPage = 0
        var cursorY: CGFloat = 0

        func drawFooter(pageNumber: Int) {
            let attrs: [NSAttributedString.Key: Any] = [.font: footerFont, .foregroundColor: labelColor]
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
            cursorY = marginTop
        }

        beginPage()

        let titleAttr = NSAttributedString(
            string: effectiveTitle,
            attributes: [.font: titleFont, .foregroundColor: inkColor]
        )
        let titleHeight = ceil(titleAttr.boundingRect(
            with: NSSize(width: contentWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        ).height)
        titleAttr.draw(in: NSRect(x: marginX, y: cursorY, width: contentWidth, height: titleHeight + 2))
        cursorY += titleHeight + 4

        let dateAttr = NSAttributedString(
            string: dateString,
            attributes: [.font: metaFont, .foregroundColor: secondaryColor]
        )
        dateAttr.draw(at: NSPoint(x: marginX, y: cursorY))
        cursorY += dateAttr.size().height + 14

        ruleColor.setFill()
        NSRect(x: marginX, y: cursorY, width: contentWidth, height: 1.0).fill()
        cursorY += 22

        let indentX: CGFloat = showNumbers ? 30 : 0
        let textX = marginX + indentX
        let textWidth = contentWidth - indentX

        for (index, note) in notes.enumerated() {
            let headingAttr = NSAttributedString(
                string: note.heading,
                attributes: [.font: headingFont, .foregroundColor: inkColor, .paragraphStyle: headingPara]
            )
            let takeawayText = includeTakeaways ? note.takeaway.trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let takeawayAttr = NSAttributedString(
                string: takeawayText,
                attributes: [.font: bodyFont, .foregroundColor: secondaryColor, .paragraphStyle: bodyPara]
            )

            let headingHeight = ceil(headingAttr.boundingRect(
                with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).height)
            let takeawayHeight = takeawayText.isEmpty ? 0 : ceil(takeawayAttr.boundingRect(
                with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).height)

            let blockHeight = headingHeight + (takeawayHeight > 0 ? takeawayHeight + 6 : 0) + 22
            if cursorY + blockHeight > pageHeight - marginBottom - 12 {
                beginPage()
            }

            if showNumbers {
                let numAttr = NSAttributedString(
                    string: "\(index + 1).",
                    attributes: [.font: numFont, .foregroundColor: accentColor]
                )
                numAttr.draw(at: NSPoint(x: marginX, y: cursorY + 2))
            }

            headingAttr.draw(in: NSRect(x: textX, y: cursorY, width: textWidth, height: headingHeight + 4))
            cursorY += headingHeight

            if !takeawayText.isEmpty {
                cursorY += 5
                takeawayAttr.draw(in: NSRect(x: textX, y: cursorY, width: textWidth, height: takeawayHeight + 4))
                cursorY += takeawayHeight
            }

            cursorY += 20
            if index < notes.count - 1 {
                ruleColor.withAlphaComponent(0.7).setFill()
                NSRect(x: textX, y: cursorY - 10, width: textWidth, height: 0.75).fill()
            }
        }

        drawFooter(pageNumber: currentPage)
        NSGraphicsContext.restoreGraphicsState()
        cgContext.endPDFPage()
        cgContext.closePDF()
        return pdfData as Data
    }

    /// Renders a clean, paginated **Cornell Notes** PDF handout:
    private static func renderCornellPDFData(
        lessonTitle: String,
        date: Date = Date(),
        notes: [ClassroomNote],
        includeTakeaways: Bool = true,
        fontStyle: BoardFontStyle = .serif,
        showNumbers: Bool = true
    ) -> Data? {
        let pageWidth: CGFloat = 612   // US Letter 8.5 in
        let pageHeight: CGFloat = 792  // US Letter 11 in
        let marginX: CGFloat = 46
        let marginTop: CGFloat = 46
        let marginBottom: CGFloat = 48
        let contentWidth = pageWidth - marginX * 2

        let cueColumnWidth: CGFloat = floor(contentWidth * 0.34)
        let columnGap: CGFloat = 18
        let dividerX: CGFloat = marginX + cueColumnWidth + (columnGap * 0.5)
        let notesColumnX: CGFloat = marginX + cueColumnWidth + columnGap
        let notesColumnWidth: CGFloat = contentWidth - cueColumnWidth - columnGap
        let summaryBoxHeight: CGFloat = 112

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

        let inkColor = NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
        let secondaryColor = NSColor(calibratedRed: 0.33, green: 0.35, blue: 0.40, alpha: 1.0)
        let labelColor = NSColor(calibratedRed: 0.45, green: 0.48, blue: 0.53, alpha: 1.0)
        let strongRuleColor = NSColor(calibratedRed: 0.72, green: 0.75, blue: 0.80, alpha: 1.0)
        let softRuleColor = NSColor(calibratedRed: 0.88, green: 0.90, blue: 0.93, alpha: 1.0)
        let writingLineColor = NSColor(calibratedRed: 0.92, green: 0.93, blue: 0.95, alpha: 1.0)

        let titleFont = fontStyle.pdfHeadingFont(size: 20)
        let metaFont = fontStyle.pdfBodyFont(size: 10.5)
        let columnLabelFont = NSFont(name: "Avenir Next Demi Bold", size: 9.5) ?? NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        let cueFont = fontStyle.pdfHeadingFont(size: 12.5)
        let bodyFont = fontStyle.pdfBodyFont(size: 11.2)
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
                strongRuleColor.setFill()
                NSRect(x: dividerX, y: columnsStartY, width: 1.0, height: verticalEndY - columnsStartY).fill()
            }

            let footerAttrs: [NSAttributedString.Key: Any] = [
                .font: footerFont,
                .foregroundColor: labelColor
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
            cursorY = marginTop

            if isFirstPage {
                // Cornell Top Header Block
                let titleAttr = NSAttributedString(
                    string: effectiveTitle,
                    attributes: [.font: titleFont, .foregroundColor: inkColor]
                )
                let titleBounds = titleAttr.boundingRect(
                    with: NSSize(width: contentWidth - 140, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading]
                )
                titleAttr.draw(in: NSRect(x: marginX, y: cursorY, width: contentWidth - 140, height: ceil(titleBounds.height) + 2))

                let dateAttr = NSAttributedString(
                    string: dateString,
                    attributes: [.font: metaFont, .foregroundColor: secondaryColor]
                )
                let dateSize = dateAttr.size()
                dateAttr.draw(at: NSPoint(x: pageWidth - marginX - dateSize.width, y: cursorY + 4))

                cursorY += max(ceil(titleBounds.height), dateSize.height) + 12

                // Strong horizontal header line
                strongRuleColor.setFill()
                NSRect(x: marginX, y: cursorY, width: contentWidth, height: 1.25).fill()
                cursorY += 10
            }

            // Column headers
            columnsStartY = cursorY
            pageHasVerticalDivider = true
            let colAttrs: [NSAttributedString.Key: Any] = [
                .font: columnLabelFont,
                .foregroundColor: labelColor
            ]
            NSAttributedString(string: "CUES & HEADINGS", attributes: colAttrs)
                .draw(at: NSPoint(x: marginX, y: cursorY))
            NSAttributedString(string: "NOTES", attributes: colAttrs)
                .draw(at: NSPoint(x: notesColumnX, y: cursorY))

            cursorY += 18
            softRuleColor.setFill()
            NSRect(x: marginX, y: cursorY, width: contentWidth, height: 0.75).fill()
            cursorY += 14
        }

        beginPage(isFirstPage: true)

        let bodyLimitY = pageHeight - marginBottom - 10

        for (index, note) in notes.enumerated() {
            let prefix = showNumbers ? "\(index + 1). " : ""
            let cueAttr = NSAttributedString(
                string: prefix + note.heading,
                attributes: [
                    .font: cueFont,
                    .foregroundColor: inkColor,
                    .paragraphStyle: cuePara
                ]
            )

            let takeawayText = includeTakeaways ? note.takeaway.trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let notesAttr = NSAttributedString(
                string: takeawayText,
                attributes: [
                    .font: bodyFont,
                    .foregroundColor: secondaryColor,
                    .paragraphStyle: bodyPara
                ]
            )

            let cueHeight = ceil(cueAttr.boundingRect(
                with: NSSize(width: cueColumnWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).height)
            let notesTextHeight = takeawayText.isEmpty ? 0 : ceil(notesAttr.boundingRect(
                with: NSSize(width: notesColumnWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).height)

            // Give each Cornell row comfortable height (including subtle extra note line when takeaway is empty)
            let minRowHeight: CGFloat = takeawayText.isEmpty ? 40 : 28
            let rowContentHeight = max(minRowHeight, max(cueHeight, notesTextHeight))
            let rowTotalHeight = rowContentHeight + 22

            if cursorY + rowTotalHeight > bodyLimitY {
                beginPage(isFirstPage: false)
            }

            // Left Cue column
            cueAttr.draw(in: NSRect(x: marginX, y: cursorY, width: cueColumnWidth, height: cueHeight + 4))

            // Right Notes column
            if !takeawayText.isEmpty {
                notesAttr.draw(in: NSRect(x: notesColumnX, y: cursorY, width: notesColumnWidth, height: notesTextHeight + 4))
            } else {
                // Draw two subtle ruled lines for student handwritten expansion
                writingLineColor.setFill()
                NSRect(x: notesColumnX, y: cursorY + 14, width: notesColumnWidth, height: 0.75).fill()
                NSRect(x: notesColumnX, y: cursorY + 32, width: notesColumnWidth, height: 0.75).fill()
            }

            cursorY += rowContentHeight + 11
            softRuleColor.setFill()
            NSRect(x: marginX, y: cursorY, width: contentWidth, height: 0.6).fill()
            cursorY += 11
        }

        // Bottom Cornell Summary Box on final page
        let summaryTopY = pageHeight - marginBottom - summaryBoxHeight
        if cursorY + 16 > summaryTopY {
            beginPage(isFirstPage: false)
        }

        let finalSummaryTopY = pageHeight - marginBottom - summaryBoxHeight

        // Close vertical Cornell divider right at the top of the Summary box
        drawPageChrome(pageNumber: currentPage, verticalEndY: finalSummaryTopY)

        // Draw Cornell Summary Box
        strongRuleColor.setFill()
        NSRect(x: marginX, y: finalSummaryTopY, width: contentWidth, height: 1.25).fill()

        let summaryLabelAttrs: [NSAttributedString.Key: Any] = [
            .font: columnLabelFont,
            .foregroundColor: labelColor
        ]
        NSAttributedString(string: "SUMMARY", attributes: summaryLabelAttrs)
            .draw(at: NSPoint(x: marginX, y: finalSummaryTopY + 10))

        // Clean notebook lines inside the Cornell Summary area for student synthesis
        writingLineColor.setFill()
        for lineIndex in 0..<4 {
            let ly = finalSummaryTopY + 36 + CGFloat(lineIndex) * 20
            NSRect(x: marginX, y: ly, width: contentWidth, height: 0.75).fill()
        }

        NSGraphicsContext.restoreGraphicsState()
        cgContext.endPDFPage()
        cgContext.closePDF()

        return pdfData as Data
    }

    // MARK: - Automatic Notes Save & Transcript Save

    /// Always saves the current lesson's matched PDF (Standard or Cornell) + Markdown into `folderURL`.
    @discardableResult
    public static func autoSaveNotes(
        to folderURL: URL,
        lessonTitle: String,
        sessionDate: Date,
        notes: [ClassroomNote],
        includeTakeaways: Bool,
        fontStyle: BoardFontStyle,
        showNumbers: Bool,
        layoutStyle: NoteLayoutStyle = .cornell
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
                layoutStyle: layoutStyle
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
        layoutStyle: NoteLayoutStyle = .cornell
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
            layoutStyle: layoutStyle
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
