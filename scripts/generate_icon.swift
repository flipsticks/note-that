import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_icns_path>\n", stderr)
    exit(1)
}

let outputICNSPath = CommandLine.arguments[1]

func renderIcon(size: CGFloat) -> Data? {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size),
        pixelsHigh: Int(size),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }

    let inset = size * 0.08
    let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = cardRect.width * 0.225

    // Subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -size * 0.015),
        blur: size * 0.04,
        color: NSColor.black.withAlphaComponent(0.22).cgColor
    )
    let bgPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.addPath(bgPath)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to rounded icon
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // Crisp outer rim
    ctx.setStrokeColor(NSColor(calibratedRed: 0.86, green: 0.87, blue: 0.90, alpha: 1.0).cgColor)
    ctx.setLineWidth(max(1, size * 0.014))
    ctx.addPath(bgPath)
    ctx.strokePath()

    // Cobalt ink accent bar on the left
    let accentBar = CGRect(
        x: cardRect.minX + cardRect.width * 0.14,
        y: cardRect.minY + cardRect.height * 0.20,
        width: cardRect.width * 0.075,
        height: cardRect.height * 0.60
    )
    let accentPath = CGPath(
        roundedRect: accentBar,
        cornerWidth: accentBar.width * 0.5,
        cornerHeight: accentBar.width * 0.5,
        transform: nil
    )
    ctx.setFillColor(NSColor(calibratedRed: 0.145, green: 0.388, blue: 0.875, alpha: 1.0).cgColor)
    ctx.addPath(accentPath)
    ctx.fillPath()

    // Editorial heading lines (deep charcoal ink)
    let ink = NSColor(calibratedRed: 0.11, green: 0.11, blue: 0.13, alpha: 1.0).cgColor
    let muted = NSColor(calibratedRed: 0.45, green: 0.45, blue: 0.48, alpha: 1.0).cgColor
    let lineX = cardRect.minX + cardRect.width * 0.29

    // Primary heading bar 1
    let h1 = CGRect(
        x: lineX,
        y: cardRect.minY + cardRect.height * 0.62,
        width: cardRect.width * 0.54,
        height: cardRect.height * 0.11
    )
    ctx.setFillColor(ink)
    ctx.addPath(CGPath(roundedRect: h1, cornerWidth: h1.height * 0.45, cornerHeight: h1.height * 0.45, transform: nil))
    ctx.fillPath()

    // Secondary heading bar 2
    let h2 = CGRect(
        x: lineX,
        y: cardRect.minY + cardRect.height * 0.44,
        width: cardRect.width * 0.42,
        height: cardRect.height * 0.085
    )
    ctx.setFillColor(ink)
    ctx.addPath(CGPath(roundedRect: h2, cornerWidth: h2.height * 0.45, cornerHeight: h2.height * 0.45, transform: nil))
    ctx.fillPath()

    // Takeaway subtle bar 3
    let h3 = CGRect(
        x: lineX,
        y: cardRect.minY + cardRect.height * 0.26,
        width: cardRect.width * 0.50,
        height: cardRect.height * 0.06
    )
    ctx.setFillColor(muted)
    ctx.addPath(CGPath(roundedRect: h3, cornerWidth: h3.height * 0.45, cornerHeight: h3.height * 0.45, transform: nil))
    ctx.fillPath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])
}

let iconEntries: [(String, CGFloat)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

var body = Data()
for (fourCC, px) in iconEntries {
    guard let png = renderIcon(size: px) else {
        fputs("Failed to render \(fourCC) (\(px)px)\n", stderr)
        exit(1)
    }
    body.append(contentsOf: fourCC.utf8)
    var chunkSize = UInt32(png.count + 8).bigEndian
    withUnsafeBytes(of: &chunkSize) { body.append(contentsOf: $0) }
    body.append(png)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
var totalSize = UInt32(body.count + 8).bigEndian
withUnsafeBytes(of: &totalSize) { icns.append(contentsOf: $0) }
icns.append(body)

try icns.write(to: URL(fileURLWithPath: outputICNSPath))
