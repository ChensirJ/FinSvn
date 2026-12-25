import AppKit
import CoreGraphics

/// Programmatically draws crisp, Retina-ready Finder status badge icons.
public enum BadgeIcons {
    public struct BadgeDescriptor {
        public let identifier: String
        public let label: String
        public let color: NSColor
        public let symbol: SymbolKind
    }

    public enum SymbolKind {
        case checkmark
        case exclamation
        case plus
        case minus
        case warning
        case question
        case slash
        case lock
    }

    public static var allBadges: [BadgeDescriptor] {
        [
            BadgeDescriptor(identifier: "normal", label: L10n.t("SVN 已同步", "SVN Clean"), color: NSColor(calibratedRed: 0.16, green: 0.72, blue: 0.36, alpha: 1.0), symbol: .checkmark),
            BadgeDescriptor(identifier: "modified", label: L10n.t("SVN 已修改", "SVN Modified"), color: NSColor(calibratedRed: 0.95, green: 0.56, blue: 0.12, alpha: 1.0), symbol: .exclamation),
            BadgeDescriptor(identifier: "added", label: L10n.t("SVN 已添加", "SVN Added"), color: NSColor(calibratedRed: 0.14, green: 0.52, blue: 0.96, alpha: 1.0), symbol: .plus),
            BadgeDescriptor(identifier: "deleted", label: L10n.t("SVN 已删除", "SVN Deleted"), color: NSColor(calibratedRed: 0.88, green: 0.24, blue: 0.24, alpha: 1.0), symbol: .minus),
            BadgeDescriptor(identifier: "conflicted", label: L10n.t("SVN 冲突", "SVN Conflicted"), color: NSColor(calibratedRed: 0.86, green: 0.16, blue: 0.18, alpha: 1.0), symbol: .warning),
            BadgeDescriptor(identifier: "unversioned", label: L10n.t("SVN 未版本控制", "SVN Unversioned"), color: NSColor(calibratedRed: 0.50, green: 0.54, blue: 0.60, alpha: 1.0), symbol: .question),
            BadgeDescriptor(identifier: "ignored", label: L10n.t("SVN 已忽略", "SVN Ignored"), color: NSColor(calibratedRed: 0.68, green: 0.70, blue: 0.74, alpha: 0.85), symbol: .slash),
            BadgeDescriptor(identifier: "locked", label: L10n.t("SVN 已锁定", "SVN Locked"), color: NSColor(calibratedRed: 0.56, green: 0.34, blue: 0.88, alpha: 1.0), symbol: .lock)
        ]
    }

    public static func image(for descriptor: BadgeDescriptor, size: CGFloat = 32) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let inset: CGFloat = size * 0.08
            let circleRect = rect.insetBy(dx: inset, dy: inset)

            // Soft drop shadow for visibility on both light and dark Finder backgrounds
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.03), blur: size * 0.08, color: NSColor.black.withAlphaComponent(0.32).cgColor)

            if descriptor.symbol == .warning {
                // Warning triangle
                let path = CGMutablePath()
                let top = CGPoint(x: rect.midX, y: rect.maxY - inset)
                let left = CGPoint(x: rect.minX + inset, y: rect.minY + inset * 1.2)
                let right = CGPoint(x: rect.maxX - inset, y: rect.minY + inset * 1.2)
                path.move(to: top)
                path.addLine(to: right)
                path.addLine(to: left)
                path.closeSubpath()

                ctx.setFillColor(descriptor.color.cgColor)
                ctx.addPath(path)
                ctx.fillPath()
                ctx.restoreGState()

                ctx.setStrokeColor(NSColor.white.cgColor)
                ctx.setLineWidth(size * 0.06)
                ctx.setLineJoin(.round)
                ctx.addPath(path)
                ctx.strokePath()
            } else {
                ctx.setFillColor(descriptor.color.cgColor)
                ctx.fillEllipse(in: circleRect)
                ctx.restoreGState()

                // Crisp white ring border
                ctx.setStrokeColor(NSColor.white.cgColor)
                ctx.setLineWidth(size * 0.065)
                ctx.strokeEllipse(in: circleRect.insetBy(dx: size * 0.02, dy: size * 0.02))
            }

            // Inner white glyph
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.setLineWidth(size * 0.105)

            switch descriptor.symbol {
            case .checkmark:
                ctx.move(to: CGPoint(x: size * 0.29, y: size * 0.50))
                ctx.addLine(to: CGPoint(x: size * 0.44, y: size * 0.34))
                ctx.addLine(to: CGPoint(x: size * 0.72, y: size * 0.65))
                ctx.strokePath()

            case .exclamation:
                ctx.move(to: CGPoint(x: size * 0.50, y: size * 0.70))
                ctx.addLine(to: CGPoint(x: size * 0.50, y: size * 0.46))
                ctx.strokePath()
                let dotR = size * 0.065
                ctx.fillEllipse(in: CGRect(x: size * 0.50 - dotR, y: size * 0.30 - dotR, width: dotR * 2, height: dotR * 2))

            case .plus:
                ctx.move(to: CGPoint(x: size * 0.50, y: size * 0.30))
                ctx.addLine(to: CGPoint(x: size * 0.50, y: size * 0.70))
                ctx.move(to: CGPoint(x: size * 0.30, y: size * 0.50))
                ctx.addLine(to: CGPoint(x: size * 0.70, y: size * 0.50))
                ctx.strokePath()

            case .minus:
                ctx.move(to: CGPoint(x: size * 0.30, y: size * 0.50))
                ctx.addLine(to: CGPoint(x: size * 0.70, y: size * 0.50))
                ctx.strokePath()

            case .warning:
                ctx.setLineWidth(size * 0.09)
                ctx.move(to: CGPoint(x: size * 0.50, y: size * 0.64))
                ctx.addLine(to: CGPoint(x: size * 0.50, y: size * 0.41))
                ctx.strokePath()
                let dotR = size * 0.055
                ctx.fillEllipse(in: CGRect(x: size * 0.50 - dotR, y: size * 0.28 - dotR, width: dotR * 2, height: dotR * 2))

            case .question:
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: size * 0.56, weight: .bold),
                    .foregroundColor: NSColor.white
                ]
                let str = NSAttributedString(string: "?", attributes: attrs)
                let textSize = str.size()
                str.draw(at: NSPoint(x: (size - textSize.width) / 2, y: (size - textSize.height) / 2 - size * 0.02))

            case .slash:
                ctx.setLineWidth(size * 0.09)
                ctx.move(to: CGPoint(x: size * 0.33, y: size * 0.33))
                ctx.addLine(to: CGPoint(x: size * 0.67, y: size * 0.67))
                ctx.strokePath()

            case .lock:
                ctx.setLineWidth(size * 0.075)
                let body = CGRect(x: size * 0.34, y: size * 0.29, width: size * 0.32, height: size * 0.24)
                let bodyPath = CGPath(roundedRect: body, cornerWidth: size * 0.04, cornerHeight: size * 0.04, transform: nil)
                ctx.addPath(bodyPath)
                ctx.fillPath()
                ctx.addArc(center: CGPoint(x: size * 0.50, y: size * 0.53), radius: size * 0.11, startAngle: 0, endAngle: .pi, clockwise: false)
                ctx.strokePath()
            }

            return true
        }
        img.isTemplate = false
        return img
    }

    public static func image(forStatus status: SVNFileStatus, size: CGFloat = 16) -> NSImage {
        let id = status.badgeIdentifier
        let desc = allBadges.first(where: { $0.identifier == id }) ?? allBadges[0]
        return image(for: desc, size: size)
    }
}
