import AppKit
import CoreText
import Foundation
import os
import SwiftUI

// MARK: - Bundled Font Registration

/// Registers bundled OFL fonts once per process so both SwiftUI Board previews and CoreGraphics PDF
/// exports render identically in `.app` bundles and `swift test` runs without touching crashing accessors.
public enum BundledFontRegistry {
    private static let registeredLock = OSAllocatedUnfairLock<Bool>(initialState: false)

    public static func registerAll() {
        let shouldRun = registeredLock.withLock { alreadyRegistered -> Bool in
            if alreadyRegistered { return false }
            alreadyRegistered = true
            return true
        }
        guard shouldRun else { return }

        var fontURLs: [URL] = []
        let fm = FileManager.default

        if let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") {
            fontURLs.append(contentsOf: urls)
        }
        if let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Resources/Fonts") {
            fontURLs.append(contentsOf: urls)
        }

        // Safely check SwiftPM resource bundle beside executable or inside Contents/Resources
        var searchDirs: [URL] = []
        if let resURL = Bundle.main.resourceURL {
            searchDirs.append(resURL.appendingPathComponent("Fonts", isDirectory: true))
            searchDirs.append(resURL.appendingPathComponent("NoteThat_NoteThatCore.bundle/Resources/Fonts", isDirectory: true))
        }
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            searchDirs.append(execDir.appendingPathComponent("NoteThat_NoteThatCore.bundle/Resources/Fonts", isDirectory: true))
            searchDirs.append(execDir.deletingLastPathComponent().appendingPathComponent("Resources/Fonts", isDirectory: true))
        }
        searchDirs.append(
            URL(fileURLWithPath: fm.currentDirectoryPath)
                .appendingPathComponent("Sources/NoteThatCore/Resources/Fonts", isDirectory: true)
        )

        for dir in searchDirs {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
                continue
            }
            fontURLs.append(contentsOf: items.filter { $0.pathExtension.lowercased() == "ttf" })
        }

        var seenPaths = Set<String>()
        for url in fontURLs where seenPaths.insert(url.standardizedFileURL.path).inserted {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

// MARK: - Diagram Space Placeholders

public enum DiagramShape: String, CaseIterable, Identifiable, Sendable, Codable {
    case square = "Square"
    case rectangle = "Rectangle"
    case circle = "Circle"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .square: return "square.dashed"
        case .rectangle: return "rectangle.dashed"
        case .circle: return "circle.dashed"
        }
    }

    public var aspectRatio: CGFloat {
        switch self {
        case .square: return 1.0
        case .rectangle: return 2.0
        case .circle: return 1.0
        }
    }
}

public struct DiagramPlaceholder: Equatable, Hashable, Sendable, Codable {
    public var shape: DiagramShape
    public var label: String

    public init(shape: DiagramShape, label: String) {
        self.shape = shape
        self.label = label
    }
}

// MARK: - Classroom Note Data Model (Cornell Multi-Point Sections)

public struct NotePoint: Identifiable, Equatable, Hashable, Sendable, Codable {
    public let id: UUID
    public var text: String
    /// Plain-language differentiated summary (up to one sentence / one line) displayed with a green star ONLY while this is the latest point.
    public var differentiatedText: String
    /// Optional blank drawing/visualisation space reserved for students to complete themselves.
    public var diagram: DiagramPlaceholder?

    public init(
        id: UUID = UUID(),
        text: String = "",
        differentiatedText: String = "",
        diagram: DiagramPlaceholder? = nil
    ) {
        self.id = id
        self.text = text
        self.differentiatedText = differentiatedText
        self.diagram = diagram
    }

    public var isDiagram: Bool {
        diagram != nil
    }
}

public struct ClassroomNote: Identifiable, Equatable, Hashable, Sendable, Codable {
    public let id: UUID
    public var heading: String
    public var points: [NotePoint]
    /// Concise differentiated summary shown with a green star when a newly added heading has no points yet.
    public var differentiatedHeading: String
    /// Marks a vocabulary entry (bold highlighted term in Headings column + definition in Notes column).
    public var isVocabulary: Bool

    private enum CodingKeys: String, CodingKey {
        case id
        case heading
        case points
        case differentiatedHeading
        case isVocabulary
    }

    public init(
        id: UUID = UUID(),
        heading: String,
        points: [NotePoint],
        differentiatedHeading: String = "",
        isVocabulary: Bool = false
    ) {
        self.id = id
        self.heading = heading
        self.points = points
        self.differentiatedHeading = differentiatedHeading
        self.isVocabulary = isVocabulary
    }

    /// Backward-compatible convenience initializer creating 0 or 1 bullet point from a takeaway string.
    public init(
        id: UUID = UUID(),
        heading: String,
        takeaway: String = "",
        isVocabulary: Bool = false
    ) {
        self.id = id
        self.heading = heading
        let cleaned = takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
        self.points = cleaned.isEmpty ? [] : [NotePoint(text: cleaned)]
        self.differentiatedHeading = ""
        self.isVocabulary = isVocabulary
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.heading = try container.decode(String.self, forKey: .heading)
        self.points = try container.decodeIfPresent([NotePoint].self, forKey: .points) ?? []
        self.differentiatedHeading = try container.decodeIfPresent(String.self, forKey: .differentiatedHeading) ?? ""
        self.isVocabulary = try container.decodeIfPresent(Bool.self, forKey: .isVocabulary) ?? false
    }

    public var takeaway: String {
        points.compactMap { point in
            if let diagram = point.diagram {
                let caption = diagram.label.trimmingCharacters(in: .whitespacesAndNewlines)
                return "[\(diagram.shape.rawValue) drawing: \(caption)]"
            }
            let trimmed = point.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }.joined(separator: "\n")
    }
}

// MARK: - Board Themes

public enum BoardTheme: String, CaseIterable, Identifiable, Sendable {
    case whiteboard = "Whiteboard"
    case ivoryPaper = "Ivory Paper"
    case ruledPaper = "Ruled Paper"
    case darkBoard = "Dark Board"
    case chalkboard = "Chalkboard"
    case highContrast = "High Contrast"

    public var id: String { rawValue }

    public var isRuledPaper: Bool {
        self == .ruledPaper
    }

    public var canvasColor: Color {
        switch self {
        case .whiteboard: return Color(red: 0.985, green: 0.988, blue: 0.992)
        case .ivoryPaper: return Color(red: 0.976, green: 0.965, blue: 0.937)
        case .ruledPaper: return Color(red: 0.992, green: 0.988, blue: 0.976) // #FDFCF9 warm loose-leaf
        case .darkBoard: return Color(red: 0.09, green: 0.10, blue: 0.12)
        case .chalkboard: return Color(red: 0.11, green: 0.21, blue: 0.16)
        case .highContrast: return Color.black
        }
    }

    public var primaryText: Color {
        switch self {
        case .whiteboard: return Color(red: 0.08, green: 0.10, blue: 0.14)
        case .ivoryPaper: return Color(red: 0.16, green: 0.14, blue: 0.12)
        case .ruledPaper: return Color(red: 0.09, green: 0.145, blue: 0.275) // #172546 deep navy ink
        case .darkBoard: return Color(red: 0.94, green: 0.95, blue: 0.97)
        case .chalkboard: return Color(red: 0.95, green: 0.96, blue: 0.92)
        case .highContrast: return Color.white
        }
    }

    public var secondaryText: Color {
        switch self {
        case .whiteboard: return Color(red: 0.28, green: 0.32, blue: 0.39)
        case .ivoryPaper: return Color(red: 0.33, green: 0.30, blue: 0.26)
        case .ruledPaper: return Color(red: 0.145, green: 0.239, blue: 0.431) // #253D6E ballpoint blue
        case .darkBoard: return Color(red: 0.72, green: 0.75, blue: 0.81)
        case .chalkboard: return Color(red: 0.78, green: 0.85, blue: 0.79)
        case .highContrast: return Color(red: 0.92, green: 0.92, blue: 0.92)
        }
    }

    public var mutedText: Color {
        switch self {
        case .whiteboard: return Color(red: 0.47, green: 0.51, blue: 0.58)
        case .ivoryPaper: return Color(red: 0.50, green: 0.46, blue: 0.40)
        case .ruledPaper: return Color(red: 0.349, green: 0.424, blue: 0.549) // #596C8C muted blue
        case .darkBoard: return Color(red: 0.52, green: 0.56, blue: 0.63)
        case .chalkboard: return Color(red: 0.58, green: 0.69, blue: 0.61)
        case .highContrast: return Color(red: 0.75, green: 0.75, blue: 0.75)
        }
    }

    public var dividerColor: Color {
        switch self {
        case .whiteboard: return Color(red: 0.84, green: 0.86, blue: 0.90)
        case .ivoryPaper: return Color(red: 0.84, green: 0.81, blue: 0.75)
        case .ruledPaper: return Color(red: 0.776, green: 0.863, blue: 0.957) // #C6DCF4 pale-blue row rule
        case .darkBoard: return Color(red: 0.22, green: 0.25, blue: 0.30)
        case .chalkboard: return Color(red: 0.24, green: 0.37, blue: 0.30)
        case .highContrast: return Color(red: 0.42, green: 0.42, blue: 0.42)
        }
    }

    /// Strong horizontal header line and vertical Cornell margin line (crisp red on Ruled Paper).
    public var borderRuleColor: Color {
        switch self {
        case .ruledPaper: return Color(red: 0.839, green: 0.200, blue: 0.231) // #D6333B red margin/border
        case .highContrast: return Color.yellow
        default: return dividerColor
        }
    }

    public var ruledLineColor: Color? {
        switch self {
        case .ruledPaper: return Color(red: 0.776, green: 0.863, blue: 0.957) // #C6DCF4
        default: return nil
        }
    }

    public var accentColor: Color {
        switch self {
        case .whiteboard: return Color(red: 0.145, green: 0.388, blue: 0.875)
        case .ivoryPaper: return Color(red: 0.65, green: 0.31, blue: 0.14)
        case .ruledPaper: return Color(red: 0.839, green: 0.200, blue: 0.231)
        case .darkBoard: return Color(red: 0.37, green: 0.62, blue: 0.99)
        case .chalkboard: return Color(red: 0.95, green: 0.81, blue: 0.42)
        case .highContrast: return Color.yellow
        }
    }

    public var indicatorOnColor: Color {
        switch self {
        case .darkBoard, .chalkboard, .highContrast:
            return Color(red: 0.99, green: 0.68, blue: 0.22)
        default:
            return Color(red: 0.91, green: 0.45, blue: 0.08)
        }
    }

    public var indicatorOffColor: Color {
        mutedText.opacity(0.3)
    }

    public var differentiatedStarColor: Color {
        switch self {
        case .darkBoard, .chalkboard, .highContrast:
            return Color(red: 0.35, green: 0.88, blue: 0.48)
        default:
            return Color(red: 0.12, green: 0.62, blue: 0.29)
        }
    }

    public var diagramStrokeColor: Color {
        switch self {
        case .ruledPaper:
            return Color(red: 0.20, green: 0.34, blue: 0.60).opacity(0.75)
        case .highContrast:
            return Color.yellow.opacity(0.85)
        default:
            return secondaryText.opacity(0.65)
        }
    }

    public var vocabHighlightFill: Color {
        switch self {
        case .whiteboard:
            return Color(red: 0.996, green: 0.945, blue: 0.722).opacity(0.68)
        case .ivoryPaper:
            return Color(red: 0.96, green: 0.89, blue: 0.67).opacity(0.62)
        case .ruledPaper:
            return Color(red: 0.996, green: 0.945, blue: 0.68).opacity(0.72)
        case .darkBoard:
            return Color(red: 0.95, green: 0.76, blue: 0.28).opacity(0.20)
        case .chalkboard:
            return Color(red: 0.95, green: 0.81, blue: 0.42).opacity(0.22)
        case .highContrast:
            return Color.yellow.opacity(0.28)
        }
    }

    public var vocabHighlightBorder: Color {
        switch self {
        case .darkBoard, .chalkboard:
            return Color(red: 0.96, green: 0.80, blue: 0.35).opacity(0.65)
        case .highContrast:
            return Color.yellow.opacity(0.85)
        default:
            return Color(red: 0.82, green: 0.58, blue: 0.08).opacity(0.55)
        }
    }

    public var preferredColorScheme: ColorScheme {
        switch self {
        case .darkBoard, .chalkboard, .highContrast: return .dark
        case .whiteboard, .ivoryPaper, .ruledPaper: return .light
        }
    }

    // MARK: - AppKit Colours for PDF Export Parity

    public var pdfCanvasColor: NSColor {
        switch self {
        case .ruledPaper:
            return NSColor(calibratedRed: 0.992, green: 0.988, blue: 0.976, alpha: 1.0)
        default:
            return NSColor.white
        }
    }

    public var pdfPrimaryInk: NSColor {
        switch self {
        case .ruledPaper:
            return NSColor(calibratedRed: 0.09, green: 0.145, blue: 0.275, alpha: 1.0)
        default:
            return NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
        }
    }

    public var pdfSecondaryInk: NSColor {
        switch self {
        case .ruledPaper:
            return NSColor(calibratedRed: 0.145, green: 0.239, blue: 0.431, alpha: 1.0)
        default:
            return NSColor(calibratedRed: 0.30, green: 0.33, blue: 0.38, alpha: 1.0)
        }
    }

    public var pdfMutedInk: NSColor {
        switch self {
        case .ruledPaper:
            return NSColor(calibratedRed: 0.349, green: 0.424, blue: 0.549, alpha: 1.0)
        default:
            return NSColor(calibratedRed: 0.45, green: 0.48, blue: 0.53, alpha: 1.0)
        }
    }

    public var pdfBorderRuleColor: NSColor {
        switch self {
        case .ruledPaper:
            return NSColor(calibratedRed: 0.839, green: 0.200, blue: 0.231, alpha: 1.0)
        default:
            return NSColor(calibratedRed: 0.72, green: 0.75, blue: 0.80, alpha: 1.0)
        }
    }

    public var pdfSoftRuleColor: NSColor {
        switch self {
        case .ruledPaper:
            return NSColor(calibratedRed: 0.776, green: 0.863, blue: 0.957, alpha: 0.95)
        default:
            return NSColor(calibratedRed: 0.88, green: 0.90, blue: 0.93, alpha: 1.0)
        }
    }

    public var pdfRuledLineColor: NSColor? {
        switch self {
        case .ruledPaper:
            return NSColor(calibratedRed: 0.776, green: 0.863, blue: 0.957, alpha: 0.78)
        default:
            return nil
        }
    }

    public var pdfAccentColor: NSColor {
        switch self {
        case .ruledPaper:
            return NSColor(calibratedRed: 0.839, green: 0.200, blue: 0.231, alpha: 1.0)
        default:
            return NSColor(calibratedRed: 0.145, green: 0.388, blue: 0.875, alpha: 1.0)
        }
    }

    public var pdfVocabHighlightFill: NSColor {
        NSColor(calibratedRed: 0.996, green: 0.945, blue: 0.70, alpha: 0.75)
    }

    public var pdfVocabHighlightBorder: NSColor {
        NSColor(calibratedRed: 0.82, green: 0.58, blue: 0.08, alpha: 0.65)
    }
}

// MARK: - Board Display Fonts (Bundled OFL + macOS System Fallbacks)

public enum BoardFontStyle: String, CaseIterable, Identifiable, Sendable {
    case serif = "Classic Serif"
    case sans = "Clean Sans"
    case editorial = "Editorial"
    case modern = "Modern"
    case literary = "Literary Serif"
    case rounded = "Rounded"
    case handwritten = "Handwritten"
    case notebookPrint = "Notebook Print"
    case humanist = "Humanist"
    case mono = "Monospace"

    public var id: String { rawValue }

    public func titleFont(size: CGFloat) -> Font {
        headingFont(size: size)
    }

    public func headingFont(size: CGFloat) -> Font {
        switch self {
        case .serif:
            return Self.safeSwiftUIFont(postScript: "Georgia-Bold", size: size, fallback: .system(size: size, weight: .bold, design: .serif))
        case .sans:
            return Self.safeSwiftUIFont(postScript: "AvenirNext-DemiBold", size: size, fallback: .system(size: size, weight: .semibold, design: .default))
        case .editorial:
            return Self.safeSwiftUIFont(postScript: "DMSerifDisplay-Regular", size: size * 1.06, fallback: .system(size: size, weight: .bold, design: .serif))
        case .modern:
            return Self.safeSwiftUIFont(postScript: "Poppins-SemiBold", size: size, fallback: .system(size: size, weight: .semibold, design: .default))
        case .literary:
            return Self.safeSwiftUIFont(postScript: "Spectral-Bold", size: size * 1.04, fallback: .system(size: size, weight: .bold, design: .serif))
        case .rounded:
            return .system(size: size, weight: .bold, design: .rounded)
        case .handwritten:
            return Self.safeSwiftUIFont(postScript: "Kalam-Bold", size: size * 1.08, fallback: Self.safeSwiftUIFont(postScript: "Noteworthy-Bold", size: size, fallback: .system(size: size, weight: .semibold, design: .rounded)))
        case .notebookPrint:
            return Self.safeSwiftUIFont(postScript: "PatrickHand-Regular", size: size * 1.12, fallback: Self.safeSwiftUIFont(postScript: "Noteworthy-Bold", size: size, fallback: .system(size: size, weight: .medium, design: .rounded)))
        case .humanist:
            return Self.safeSwiftUIFont(postScript: "Optima-Bold", size: size, fallback: .system(size: size, weight: .bold, design: .default))
        case .mono:
            return .system(size: size * 0.94, weight: .semibold, design: .monospaced)
        }
    }

    public func takeawayFont(size: CGFloat) -> Font {
        switch self {
        case .serif:
            return Self.safeSwiftUIFont(postScript: "Georgia", size: size, fallback: .system(size: size, weight: .regular, design: .serif))
        case .sans:
            return Self.safeSwiftUIFont(postScript: "AvenirNext-Regular", size: size, fallback: .system(size: size, weight: .regular, design: .default))
        case .editorial:
            return Self.safeSwiftUIFont(postScript: "Lato-Regular", size: size, fallback: .system(size: size, weight: .regular, design: .default))
        case .modern:
            return Self.safeSwiftUIFont(postScript: "Poppins-Regular", size: size * 0.96, fallback: .system(size: size, weight: .regular, design: .default))
        case .literary:
            return Self.safeSwiftUIFont(postScript: "Spectral-Regular", size: size * 1.04, fallback: .system(size: size, weight: .regular, design: .serif))
        case .rounded:
            return .system(size: size, weight: .regular, design: .rounded)
        case .handwritten:
            return Self.safeSwiftUIFont(postScript: "Kalam-Regular", size: size * 1.08, fallback: Self.safeSwiftUIFont(postScript: "Noteworthy-Light", size: size, fallback: .system(size: size, weight: .regular, design: .rounded)))
        case .notebookPrint:
            return Self.safeSwiftUIFont(postScript: "PatrickHand-Regular", size: size * 1.12, fallback: Self.safeSwiftUIFont(postScript: "Noteworthy-Light", size: size, fallback: .system(size: size, weight: .regular, design: .rounded)))
        case .humanist:
            return Self.safeSwiftUIFont(postScript: "Optima-Regular", size: size, fallback: .system(size: size, weight: .regular, design: .default))
        case .mono:
            return .system(size: size * 0.92, weight: .regular, design: .monospaced)
        }
    }

    public func indexFont(size: CGFloat) -> Font {
        takeawayFont(size: size)
    }

    public func pdfHeadingFont(size: CGFloat) -> NSFont {
        switch self {
        case .serif:
            return NSFont(name: "Georgia-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .sans:
            return NSFont(name: "AvenirNext-DemiBold", size: size) ?? .systemFont(ofSize: size, weight: .semibold)
        case .editorial:
            return NSFont(name: "DMSerifDisplay-Regular", size: size * 1.08) ?? NSFont(name: "Georgia-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .modern:
            return NSFont(name: "Poppins-SemiBold", size: size) ?? NSFont(name: "AvenirNext-DemiBold", size: size) ?? .systemFont(ofSize: size, weight: .semibold)
        case .literary:
            return NSFont(name: "Spectral-Bold", size: size * 1.05) ?? NSFont(name: "Georgia-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .rounded:
            let base = NSFont.systemFont(ofSize: size, weight: .bold)
            if let desc = base.fontDescriptor.withDesign(.rounded), let rounded = NSFont(descriptor: desc, size: size) {
                return rounded
            }
            return base
        case .handwritten:
            return NSFont(name: "Kalam-Bold", size: size * 1.1) ?? NSFont(name: "Noteworthy-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .notebookPrint:
            return NSFont(name: "PatrickHand-Regular", size: size * 1.14) ?? NSFont(name: "Noteworthy-Bold", size: size) ?? .systemFont(ofSize: size, weight: .medium)
        case .humanist:
            return NSFont(name: "Optima-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .mono:
            return NSFont.monospacedSystemFont(ofSize: size * 0.94, weight: .semibold)
        }
    }

    public func pdfBodyFont(size: CGFloat) -> NSFont {
        switch self {
        case .serif:
            return NSFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size)
        case .sans:
            return NSFont(name: "AvenirNext-Regular", size: size) ?? .systemFont(ofSize: size)
        case .editorial:
            return NSFont(name: "Lato-Regular", size: size) ?? NSFont(name: "AvenirNext-Regular", size: size) ?? .systemFont(ofSize: size)
        case .modern:
            return NSFont(name: "Poppins-Regular", size: size * 0.96) ?? NSFont(name: "AvenirNext-Regular", size: size) ?? .systemFont(ofSize: size)
        case .literary:
            return NSFont(name: "Spectral-Regular", size: size * 1.04) ?? NSFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size)
        case .rounded:
            let base = NSFont.systemFont(ofSize: size, weight: .regular)
            if let desc = base.fontDescriptor.withDesign(.rounded), let rounded = NSFont(descriptor: desc, size: size) {
                return rounded
            }
            return base
        case .handwritten:
            return NSFont(name: "Kalam-Regular", size: size * 1.1) ?? NSFont(name: "Noteworthy-Light", size: size) ?? .systemFont(ofSize: size)
        case .notebookPrint:
            return NSFont(name: "PatrickHand-Regular", size: size * 1.14) ?? NSFont(name: "Noteworthy-Light", size: size) ?? .systemFont(ofSize: size)
        case .humanist:
            return NSFont(name: "Optima-Regular", size: size) ?? .systemFont(ofSize: size)
        case .mono:
            return NSFont.monospacedSystemFont(ofSize: size * 0.92, weight: .regular)
        }
    }

    public func vocabHeadingFont(size: CGFloat) -> Font {
        switch self {
        case .serif:
            return Self.safeSwiftUIFont(postScript: "Georgia-Bold", size: size, fallback: .system(size: size, weight: .bold, design: .serif))
        case .sans:
            return Self.safeSwiftUIFont(postScript: "AvenirNext-Bold", size: size, fallback: .system(size: size, weight: .bold, design: .default))
        case .editorial:
            return Self.safeSwiftUIFont(postScript: "DMSerifDisplay-Regular", size: size * 1.06, fallback: .system(size: size, weight: .bold, design: .serif))
        case .modern:
            return Self.safeSwiftUIFont(postScript: "Poppins-Bold", size: size, fallback: .system(size: size, weight: .bold, design: .default))
        case .literary:
            return Self.safeSwiftUIFont(postScript: "Spectral-Bold", size: size * 1.04, fallback: .system(size: size, weight: .bold, design: .serif))
        case .rounded:
            return .system(size: size, weight: .bold, design: .rounded)
        case .handwritten:
            return Self.safeSwiftUIFont(postScript: "Kalam-Bold", size: size * 1.08, fallback: Self.safeSwiftUIFont(postScript: "Noteworthy-Bold", size: size, fallback: .system(size: size, weight: .bold, design: .rounded)))
        case .notebookPrint:
            return Self.safeSwiftUIFont(postScript: "PatrickHand-Regular", size: size * 1.12, fallback: Self.safeSwiftUIFont(postScript: "Noteworthy-Bold", size: size, fallback: .system(size: size, weight: .bold, design: .rounded)))
        case .humanist:
            return Self.safeSwiftUIFont(postScript: "Optima-Bold", size: size, fallback: .system(size: size, weight: .bold, design: .default))
        case .mono:
            return .system(size: size * 0.94, weight: .bold, design: .monospaced)
        }
    }

    public func pdfVocabHeadingFont(size: CGFloat) -> NSFont {
        switch self {
        case .serif:
            return NSFont(name: "Georgia-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .sans:
            return NSFont(name: "AvenirNext-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .editorial:
            return NSFont(name: "DMSerifDisplay-Regular", size: size * 1.08) ?? NSFont(name: "Georgia-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .modern:
            return NSFont(name: "Poppins-Bold", size: size) ?? NSFont(name: "AvenirNext-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .literary:
            return NSFont(name: "Spectral-Bold", size: size * 1.05) ?? NSFont(name: "Georgia-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .rounded:
            let base = NSFont.systemFont(ofSize: size, weight: .bold)
            if let desc = base.fontDescriptor.withDesign(.rounded), let rounded = NSFont(descriptor: desc, size: size) {
                return rounded
            }
            return base
        case .handwritten:
            return NSFont(name: "Kalam-Bold", size: size * 1.1) ?? NSFont(name: "Noteworthy-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .notebookPrint:
            return NSFont(name: "PatrickHand-Regular", size: size * 1.14) ?? NSFont(name: "Noteworthy-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .humanist:
            return NSFont(name: "Optima-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        case .mono:
            return NSFont.monospacedSystemFont(ofSize: size * 0.94, weight: .bold)
        }
    }

    public func measuredHeadingLineHeight(size: CGFloat) -> CGFloat {
        let f = pdfHeadingFont(size: size)
        return ceil(f.ascender - f.descender + max(0, f.leading))
    }

    public func measuredVocabHeadingLineHeight(size: CGFloat) -> CGFloat {
        let f = pdfVocabHeadingFont(size: size)
        return ceil(f.ascender - f.descender + max(0, f.leading))
    }

    public func measuredBodyLineHeight(size: CGFloat) -> CGFloat {
        let f = pdfBodyFont(size: size)
        return ceil(f.ascender - f.descender + max(0, f.leading))
    }

    /// Computes a ruled-paper row height `R` that fits both single-line headings and body lines
    /// cleanly for the current font family and scale so every wrapped line lands on a ruled row.
    public func ruledRowHeight(bodySize: CGFloat, headingSize: CGFloat) -> CGFloat {
        let bodyH = measuredBodyLineHeight(size: bodySize)
        let headH = measuredHeadingLineHeight(size: headingSize)
        return ceil(max(bodyH * 1.28, headH + 4))
    }

    private static func safeSwiftUIFont(postScript: String, size: CGFloat, fallback: Font) -> Font {
        if NSFont(name: postScript, size: size) != nil {
            return .custom(postScript, size: size)
        }
        return fallback
    }
}

// MARK: - Layout, Grouping & Intelligence Options

public enum NoteLayoutStyle: String, CaseIterable, Identifiable, Sendable {
    case cornell = "Cornell"
    case standard = "Standard"

    public var id: String { rawValue }
}

public enum HeadingGroupingMode: String, CaseIterable, Identifiable, Sendable {
    case auto = "Auto (AI Chooses)"
    case stayUntilNewTopic = "Stay Until New Topic"

    public var id: String { rawValue }
}

public enum ContextCapacityPreset: String, CaseIterable, Identifiable, Sendable {
    case auto = "Auto (Max)"
    case k8 = "8K"
    case k16 = "16K"
    case k32 = "32K"

    public var id: String { rawValue }

    public func resolvedTokens(for tier: LLMQualityTier) -> Int {
        if tier == .light {
            return 4096
        }
        switch self {
        case .k8: return 8192
        case .k16: return 16384
        case .k32: return 32768
        case .auto:
            let mem = ProcessInfo.processInfo.physicalMemory
            if mem >= 24_000_000_000 { return 32768 }
            if mem >= 14_000_000_000 { return 16384 }
            return 8192
        }
    }

    public func recommendedTranscriptChars(for tier: LLMQualityTier) -> Int {
        let tokens = resolvedTokens(for: tier)
        // Reserve ~1600 tokens for system prompt, board sections, and output; ~3.4 chars/token budget for speech.
        let usable = max(1200, tokens - 1600)
        return Int(Double(usable) * 3.4)
    }
}

public struct ContextUsageMetrics: Equatable, Sendable {
    public let systemTokens: Int
    public let boardTokens: Int
    public let transcriptTokens: Int
    public let generatedTokens: Int
    public let maxContextTokens: Int
    public let isExactFromModel: Bool

    public init(
        systemTokens: Int = 0,
        boardTokens: Int = 0,
        transcriptTokens: Int = 0,
        generatedTokens: Int = 0,
        maxContextTokens: Int = 8192,
        isExactFromModel: Bool = false
    ) {
        self.systemTokens = max(0, systemTokens)
        self.boardTokens = max(0, boardTokens)
        self.transcriptTokens = max(0, transcriptTokens)
        self.generatedTokens = max(0, generatedTokens)
        self.maxContextTokens = max(512, maxContextTokens)
        self.isExactFromModel = isExactFromModel
    }

    public var usedTokens: Int {
        systemTokens + boardTokens + transcriptTokens + generatedTokens
    }

    public var remainingTokens: Int {
        max(0, maxContextTokens - usedTokens)
    }

    public var utilization: Double {
        min(1.0, Double(usedTokens) / Double(max(1, maxContextTokens)))
    }
}

public enum LLMQualityTier: String, CaseIterable, Identifiable, Sendable {
    case light = "Light — Apple On-Device (~0 GB extra RAM)"
    case standard = "Standard — Qwen 3 4B (~3 GB RAM)"
    case highQuality = "Large — Expanded / Custom (~5–10 GB RAM)"

    public var id: String { rawValue }

    public var requiresLocalGGUF: Bool {
        self != .light
    }

    public var shortDescription: String {
        switch self {
        case .light:
            return "Built into macOS 26 with zero download and minimal memory."
        case .standard:
            return "Optional ~2.5 GB Qwen 3 4B download for sharper grouping, edits, and up to 32K context on 8 GB+ Macs."
        case .highQuality:
            return "Expanded context with Qwen 3 4B or a custom local .gguf model on 16 GB+ Macs."
        }
    }

    public var contextTokens: Int {
        switch self {
        case .light: return 4096
        case .standard: return 8192
        case .highQuality: return 16384
        }
    }

    public var recommendedTranscriptChars: Int {
        switch self {
        case .light: return 10_000
        case .standard: return 22_000
        case .highQuality: return 48_000
        }
    }

    public static func fromStoredValue(_ raw: String?) -> LLMQualityTier? {
        guard let raw, !raw.isEmpty else { return nil }
        if let exact = LLMQualityTier(rawValue: raw) {
            return exact
        }
        switch raw {
        case "Light (Apple On-Device)": return .light
        case "Standard (Qwen 3 4B)": return .standard
        case "High Quality (16 GB+)": return .highQuality
        default: return nil
        }
    }

    public static func recommendedForCurrentMac(hasLocalModel: Bool = false) -> LLMQualityTier {
        guard hasLocalModel else { return .light }
        return ProcessInfo.processInfo.physicalMemory >= 15_000_000_000 ? .highQuality : .standard
    }
}

public enum NoteFaithfulness: String, CaseIterable, Identifiable, Sendable {
    case conciseSummary = "Concise Summary"
    case closeToMyWords = "Close to My Words"

    public var id: String { rawValue }

    public var shortDescription: String {
        switch self {
        case .conciseSummary:
            return "Keeps your words and meaning while stripping filler, stutters, and fluff into one crisp board-ready sentence."
        case .closeToMyWords:
            return "Stays very close to your spoken wording, removing only filler phrases and the command cue."
        }
    }
}

// MARK: - Listening, Interaction & Transcript Models

public enum ListeningState: Equatable, Sendable {
    case loadingEngine
    case ready
    case listening
    case paused
    case permissionDenied
    case error(String)

    public var isSessionActive: Bool {
        self == .listening || self == .paused
    }

    public var isActivelyListening: Bool {
        self == .listening
    }

    public var isPaused: Bool {
        self == .paused
    }
}

public enum VoiceInteractionMode: Equatable, Sendable {
    case normal
    case listeningForEdit(startedAt: Date, hasTrailingCandidate: Bool)
    case collectingCommand(command: VoiceCommandType, startedAt: Date, hasPastContext: Bool)
}

public enum TranscriptCommandKind: String, Equatable, Sendable {
    case note = "NOTE"
    case scrub = "SCRUB"
    case edit = "EDIT"
    case diagram = "DIAGRAM"
    case vocab = "VOCAB"
    case newTopic = "TOPIC"
}

public struct LiveTranscriptEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let timestamp: Date
    public let triggeredNote: Bool
    public let commandKind: TranscriptCommandKind?

    public init(
        id: UUID = UUID(),
        text: String,
        timestamp: Date = Date(),
        triggeredNote: Bool,
        commandKind: TranscriptCommandKind? = nil
    ) {
        self.id = id
        self.text = text
        self.timestamp = timestamp
        self.triggeredNote = triggeredNote
        self.commandKind = commandKind ?? (triggeredNote ? .note : nil)
    }
}

public enum IntelligenceEngineStatus: Equatable, Sendable {
    case localModelReady(String)
    case appleFoundationModelsReady
    case fallbackOnly(String)

    public var shortLabel: String {
        switch self {
        case .localModelReady(let name): return name
        case .appleFoundationModelsReady: return "Apple On-Device"
        case .fallbackOnly: return "Fallback Mode"
        }
    }

    public var detail: String {
        switch self {
        case .localModelReady(let name): return "Offline local model ready: \(name)"
        case .appleFoundationModelsReady: return "Apple Foundation Models ready (on-device)"
        case .fallbackOnly(let reason): return "Using heuristic fallback: \(reason)"
        }
    }
}
