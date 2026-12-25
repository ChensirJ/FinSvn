import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift make_dmg_background.swift <output_png_path>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let width = 1320
let height = 800
let w = CGFloat(width)
let h = CGFloat(height)

let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: width,
    height: height,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fatalError("Failed to create CGContext")
}

ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// Clean subtle light macOS installer gradient background
let bgColors = [
    CGColor(red: 0.96, green: 0.975, blue: 0.995, alpha: 1.0),
    CGColor(red: 0.91, green: 0.94, blue: 0.98, alpha: 1.0)
] as CFArray
let gradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])

// Draw sleek center arrow pointing from FinSvn.app (left) to Applications (right)
let arrowY = h * 0.50
let startX = w * 0.415
let endX = w * 0.585

ctx.saveGState()
ctx.setStrokeColor(CGColor(red: 0.16, green: 0.45, blue: 0.88, alpha: 0.72))
ctx.setLineWidth(12)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)

// Arrow shaft
ctx.move(to: CGPoint(x: startX, y: arrowY))
ctx.addLine(to: CGPoint(x: endX - 10, y: arrowY))
ctx.strokePath()

// Arrow head
ctx.move(to: CGPoint(x: endX - 44, y: arrowY + 34))
ctx.addLine(to: CGPoint(x: endX, y: arrowY))
ctx.addLine(to: CGPoint(x: endX - 44, y: arrowY - 34))
ctx.strokePath()
ctx.restoreGState()

// Subtle top title & bottom hint using NSGraphicsContext
NSGraphicsContext.saveGraphicsState()
let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
NSGraphicsContext.current = nsCtx

let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 42, weight: .semibold),
    .foregroundColor: NSColor(calibratedRed: 0.12, green: 0.18, blue: 0.28, alpha: 0.92)
]
let titleStr = NSAttributedString(string: "安装 FinSvn", attributes: titleAttrs)
let titleSize = titleStr.size()
titleStr.draw(at: NSPoint(x: (w - titleSize.width) / 2, y: h - 115))

let hintAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 24, weight: .regular),
    .foregroundColor: NSColor(calibratedRed: 0.28, green: 0.35, blue: 0.45, alpha: 0.85)
]
let hintStr = NSAttributedString(string: "将 FinSvn 拖入 Applications 文件夹即可完成安装", attributes: hintAttrs)
let hintSize = hintStr.size()
hintStr.draw(at: NSPoint(x: (w - hintSize.width) / 2, y: 74))

NSGraphicsContext.restoreGraphicsState()

let cgImage = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: cgImage)
rep.size = NSSize(width: width / 2, height: height / 2)
let pngData = rep.representation(using: .png, properties: [:])!
try pngData.write(to: URL(fileURLWithPath: outputPath))
