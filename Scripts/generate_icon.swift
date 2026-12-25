import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output_iconset_dir> [source_image_path] [export_png_path]\n", stderr)
    exit(1)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let sourcePath = CommandLine.arguments.count >= 3 ? CommandLine.arguments[2] : nil
let exportPngPath = CommandLine.arguments.count >= 4 ? CommandLine.arguments[3] : nil

try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

/// Crops white margin around a centered squircle icon and renders a clean 1024x1024 transparent macOS icon.
func prepareMasterCGImage(from path: String) -> CGImage? {
    guard let nsImg = NSImage(contentsOfFile: path),
          let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        return nil
    }

    let w = cgImg.width
    let h = cgImg.height
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Inspect pixels to find tight bounding box of the squircle (non-near-white pixels)
    var rawData = [UInt8](repeating: 0, count: w * h * 4)
    guard let scanCtx = CGContext(
        data: &rawData,
        width: w,
        height: h,
        bitsPerComponent: 8,
        bytesPerRow: w * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    scanCtx.draw(cgImg, in: CGRect(x: 0, y: 0, width: w, height: h))

    // If top-left corner is already transparent, the icon is already masked & padded — use directly!
    if rawData[3] == 0 {
        return cgImg
    }

    var minX = w, minY = h, maxX = 0, maxY = 0
    for y in 0..<h {
        for x in 0..<w {
            let idx = (y * w + x) * 4
            let r = rawData[idx]
            let g = rawData[idx + 1]
            let b = rawData[idx + 2]
            let a = rawData[idx + 3]
            // Non-white or non-transparent pixel
            if a > 20 && (r < 240 || g < 240 || b < 240) {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }

    // Fallback to full image if already transparent / full-bleed
    let cropRect: CGRect
    if maxX > minX + 100 && maxY > minY + 100 {
        let side = max(maxX - minX, maxY - minY)
        let cx = (minX + maxX) / 2
        let cy = (minY + maxY) / 2
        let rx = max(0, cx - side / 2)
        let ry = max(0, cy - side / 2)
        let clampedSide = min(side, min(w - rx, h - ry))
        cropRect = CGRect(x: rx, y: ry, width: clampedSide, height: clampedSide)
    } else {
        cropRect = CGRect(x: 0, y: 0, width: w, height: h)
    }

    guard let cropped = cgImg.cropping(to: cropRect) else { return nil }

    // Render onto standard macOS 1024x1024 transparent canvas with HIG ~82.4% icon body & squircle mask + subtle shadow
    let canvasSize = 1024
    let cs = CGFloat(canvasSize)
    guard let outCtx = CGContext(
        data: nil,
        width: canvasSize,
        height: canvasSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    outCtx.setAllowsAntialiasing(true)
    outCtx.setShouldAntialias(true)
    outCtx.interpolationQuality = .high

    let inset: CGFloat = cs * 0.088 // macOS HIG standard ~90px margin on 1024px canvas
    let bodyRect = CGRect(x: inset, y: inset, width: cs - inset * 2, height: cs - inset * 2)
    let cornerRadius = bodyRect.width * 0.2237 // Apple continuous squircle proportion
    let clipPath = CGPath(roundedRect: bodyRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft macOS dock shadow
    outCtx.saveGState()
    outCtx.setShadow(offset: CGSize(width: 0, height: -18), blur: 32, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.28))
    outCtx.setFillColor(CGColor(red: 0.12, green: 0.42, blue: 0.90, alpha: 1.0))
    outCtx.addPath(clipPath)
    outCtx.fillPath()
    outCtx.restoreGState()

    // Clip and draw slightly zoomed-in (1.015x) so no white edge pixel ever peeks inside the squircle
    outCtx.saveGState()
    outCtx.addPath(clipPath)
    outCtx.clip()
    let bleed = bodyRect.width * 0.012
    outCtx.draw(cropped, in: bodyRect.insetBy(dx: -bleed, dy: -bleed))
    outCtx.restoreGState()

    return outCtx.makeImage()
}

func pngData(from cgImage: CGImage, size px: Int) -> Data {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: px, height: px))
    let scaled = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: scaled)
    return rep.representation(using: .png, properties: [:])!
}

let masterImage: CGImage
if let src = sourcePath, FileManager.default.fileExists(atPath: src),
   let prepared = prepareMasterCGImage(from: src) {
    masterImage = prepared
} else {
    fatalError("Source icon image not found at \(sourcePath ?? "(nil)")")
}

if let exportPath = exportPngPath {
    let data = pngData(from: masterImage, size: 1024)
    try data.write(to: URL(fileURLWithPath: exportPath))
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
    let data = pngData(from: masterImage, size: px)
    try data.write(to: outDir.appendingPathComponent(name))
}
