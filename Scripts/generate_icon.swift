import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func renderIcon(px: Int) -> Data {
    let size = CGFloat(px)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Failed to create CGContext")
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let inset = size * 0.08
    let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Background gradient (macOS ocean blue -> indigo)
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()
    let colors = [
        CGColor(red: 0.10, green: 0.56, blue: 0.98, alpha: 1.0),
        CGColor(red: 0.14, green: 0.30, blue: 0.84, alpha: 1.0)
    ] as CFArray
    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 0, y: size),
        end: CGPoint(x: size, y: 0),
        options: []
    )
    ctx.restoreGState()

    // Subtle glossy border
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.25))
    ctx.setLineWidth(max(1, size * 0.014))
    ctx.strokePath()
    ctx.restoreGState()

    // Draw clean branch / SVN tree symbol
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
    ctx.setLineWidth(size * 0.068)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    let leftX = size * 0.35
    let rightX = size * 0.66
    let bottomY = size * 0.29
    let topY = size * 0.71
    let midY = size * 0.50

    // Main vertical trunk
    ctx.move(to: CGPoint(x: leftX, y: bottomY))
    ctx.addLine(to: CGPoint(x: leftX, y: topY))
    ctx.strokePath()

    // Curved branch to right node
    ctx.move(to: CGPoint(x: leftX, y: bottomY + size * 0.08))
    ctx.addCurve(
        to: CGPoint(x: rightX, y: topY - size * 0.08),
        control1: CGPoint(x: leftX, y: midY),
        control2: CGPoint(x: rightX, y: midY)
    )
    ctx.strokePath()

    // Nodes
    let nodeR = size * 0.078
    let nodes = [
        CGPoint(x: leftX, y: bottomY),
        CGPoint(x: leftX, y: topY),
        CGPoint(x: rightX, y: topY - size * 0.08)
    ]
    for pt in nodes {
        ctx.fillEllipse(in: CGRect(x: pt.x - nodeR, y: pt.y - nodeR, width: nodeR * 2, height: nodeR * 2))
    }
    ctx.restoreGState()

    // Signature green synced badge at bottom-right
    let badgeR = size * 0.145
    let badgeCenter = CGPoint(x: size * 0.72, y: size * 0.28)
    let badgeRect = CGRect(x: badgeCenter.x - badgeR, y: badgeCenter.y - badgeR, width: badgeR * 2, height: badgeR * 2)

    ctx.saveGState()
    ctx.setFillColor(CGColor(red: 0.16, green: 0.78, blue: 0.40, alpha: 1.0))
    ctx.fillEllipse(in: badgeRect)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1.0))
    ctx.setLineWidth(size * 0.025)
    ctx.strokeEllipse(in: badgeRect)

    // Checkmark inside badge
    ctx.setLineWidth(size * 0.036)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: badgeCenter.x - badgeR * 0.42, y: badgeCenter.y))
    ctx.addLine(to: CGPoint(x: badgeCenter.x - badgeR * 0.10, y: badgeCenter.y - badgeR * 0.34))
    ctx.addLine(to: CGPoint(x: badgeCenter.x + badgeR * 0.46, y: badgeCenter.y + badgeR * 0.30))
    ctx.strokePath()
    ctx.restoreGState()

    let cgImage = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])!
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in sizes {
    let data = renderIcon(px: px)
    try data.write(to: outDir.appendingPathComponent(name))
}
