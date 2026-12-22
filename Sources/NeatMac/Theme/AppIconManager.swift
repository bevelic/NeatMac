import AppKit
import NeatMacCore
import SwiftUI

public enum AppIconPreset: String, CaseIterable, Identifiable, Sendable {
    case classic
    case auroraNeon
    case sunsetGold
    case obsidianPro
    case liquidCrystal
    case sakuraRose

    public var id: String { rawValue }

    /// Classic Indigo is free forever; the other 5 curated icon styles require NeatMac Pro.
    public var isProExclusive: Bool {
        self != .classic
    }

    public var title: String {
        switch self {
        case .classic: return L10n.t("经典星耀", "Classic Indigo")
        case .auroraNeon: return L10n.t("极光霓虹", "Aurora Neon")
        case .sunsetGold: return L10n.t("晨曦琥珀", "Sunset Gold")
        case .obsidianPro: return L10n.t("黑曜钛银", "Obsidian Pro")
        case .liquidCrystal: return L10n.t("液态冰晶", "Liquid Crystal")
        case .sakuraRose: return L10n.t("樱花绯梦", "Sakura Rose")
        }
    }

    public var subtitle: String {
        switch self {
        case .classic: return L10n.t("原版蓝紫星耀", "Original blue-indigo")
        case .auroraNeon: return L10n.t("深海极光青紫", "Deep teal-violet glow")
        case .sunsetGold: return L10n.t("温暖琥珀日落", "Warm amber sunset")
        case .obsidianPro: return L10n.t("极简哑光黑金", "Matte obsidian & gold")
        case .liquidCrystal: return L10n.t("通透冷调冰晶", "Frosted icy crystal")
        case .sakuraRose: return L10n.t("柔美樱粉玫红", "Soft sakura & rose")
        }
    }

    var gradientColors: [NSColor] {
        switch self {
        case .classic:
            return [
                NSColor(calibratedRed: 0.25, green: 0.36, blue: 0.96, alpha: 1),
                NSColor(calibratedRed: 0.08, green: 0.66, blue: 0.92, alpha: 1)
            ]
        case .auroraNeon:
            return [
                NSColor(calibratedRed: 0.05, green: 0.11, blue: 0.22, alpha: 1),
                NSColor(calibratedRed: 0.08, green: 0.68, blue: 0.68, alpha: 1),
                NSColor(calibratedRed: 0.54, green: 0.28, blue: 0.94, alpha: 1)
            ]
        case .sunsetGold:
            return [
                NSColor(calibratedRed: 0.98, green: 0.56, blue: 0.14, alpha: 1),
                NSColor(calibratedRed: 0.92, green: 0.28, blue: 0.42, alpha: 1)
            ]
        case .obsidianPro:
            return [
                NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.19, alpha: 1),
                NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.09, alpha: 1)
            ]
        case .liquidCrystal:
            return [
                NSColor(calibratedRed: 0.90, green: 0.96, blue: 1.00, alpha: 1),
                NSColor(calibratedRed: 0.68, green: 0.85, blue: 0.98, alpha: 1)
            ]
        case .sakuraRose:
            return [
                NSColor(calibratedRed: 0.98, green: 0.48, blue: 0.66, alpha: 1),
                NSColor(calibratedRed: 0.72, green: 0.28, blue: 0.86, alpha: 1)
            ]
        }
    }

    var symbolColor: NSColor {
        switch self {
        case .obsidianPro:
            return NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.36, alpha: 1)
        case .liquidCrystal:
            return NSColor(calibratedRed: 0.14, green: 0.36, blue: 0.78, alpha: 1)
        default:
            return .white
        }
    }

    var borderColor: NSColor {
        switch self {
        case .obsidianPro:
            return NSColor(calibratedRed: 0.96, green: 0.78, blue: 0.38, alpha: 0.42)
        case .liquidCrystal:
            return NSColor.white.withAlphaComponent(0.90)
        default:
            return NSColor.white.withAlphaComponent(0.28)
        }
    }
}

@MainActor
enum AppIconManager {
    private static var cache: [AppIconPreset: NSImage] = [:]

    static func apply(_ preset: AppIconPreset) {
        if preset == .classic, let bundleIcon = loadBundleAppIcon() {
            NSApplication.shared.applicationIconImage = bundleIcon
            return
        }
        let img = image(for: preset, size: 512)
        NSApplication.shared.applicationIconImage = img
    }

    static func previewImage(for preset: AppIconPreset) -> NSImage {
        if preset == .classic, let bundleIcon = loadBundleAppIcon() {
            return bundleIcon
        }
        return image(for: preset, size: 256)
    }

    private static func loadBundleAppIcon() -> NSImage? {
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: icnsURL) {
            return img
        }
        return nil
    }

    private static func image(for preset: AppIconPreset, size: CGFloat) -> NSImage {
        if size == 256, let cached = cache[preset] {
            return cached
        }
        let img = renderIcon(preset: preset, size: size)
        if size == 256 {
            cache[preset] = img
        }
        return img
    }

    private static func renderIcon(preset: AppIconPreset, size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        defer { image.unlockFocus() }

        guard let ctx = NSGraphicsContext.current?.cgContext else { return image }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // macOS standard icon inset & rounded squircle-like rect
        let inset = size * 0.085
        let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
        let cornerRadius = rect.width * 0.225
        let roundedPath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

        // Subtle outer drop shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.025), blur: size * 0.055, color: NSColor.black.withAlphaComponent(0.30).cgColor)
        ctx.addPath(roundedPath)
        ctx.setFillColor(preset.gradientColors.first?.cgColor ?? NSColor.black.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Clipped background gradient
        ctx.saveGState()
        ctx.addPath(roundedPath)
        ctx.clip()

        let cgColors = preset.gradientColors.map(\.cgColor) as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: nil) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.minX, y: rect.maxY),
                end: CGPoint(x: rect.maxX, y: rect.minY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Top glass specular sheen
        let glossColors = [
            NSColor.white.withAlphaComponent(preset == .liquidCrystal ? 0.55 : 0.26).cgColor,
            NSColor.white.withAlphaComponent(0.0).cgColor
        ] as CFArray
        if let gloss = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glossColors, locations: [0, 1]) {
            ctx.drawRadialGradient(
                gloss,
                startCenter: CGPoint(x: rect.midX, y: rect.maxY),
                startRadius: 0,
                endCenter: CGPoint(x: rect.midX, y: rect.maxY * 0.62),
                endRadius: rect.width * 0.72,
                options: []
            )
        }

        // Decorative subtle ambient ring for Aurora / Obsidian / Liquid Crystal
        if preset == .auroraNeon || preset == .obsidianPro || preset == .liquidCrystal {
            let ringRect = rect.insetBy(dx: rect.width * 0.14, dy: rect.height * 0.14)
            ctx.setStrokeColor(preset.symbolColor.withAlphaComponent(preset == .obsidianPro ? 0.22 : 0.18).cgColor)
            ctx.setLineWidth(size * 0.012)
            ctx.strokeEllipse(in: ringRect)
        }

        // Crisp 4-point primary sparkle + 2 secondary stars (NeatMac emblem)
        drawFourPointStar(
            in: ctx,
            center: CGPoint(x: rect.midX - rect.width * 0.04, y: rect.midY - rect.height * 0.02),
            outerRadius: rect.width * 0.28,
            innerRadius: rect.width * 0.085,
            color: preset.symbolColor
        )
        drawFourPointStar(
            in: ctx,
            center: CGPoint(x: rect.midX + rect.width * 0.22, y: rect.midY + rect.height * 0.20),
            outerRadius: rect.width * 0.115,
            innerRadius: rect.width * 0.036,
            color: preset.symbolColor.withAlphaComponent(0.90)
        )
        drawFourPointStar(
            in: ctx,
            center: CGPoint(x: rect.midX + rect.width * 0.24, y: rect.midY - rect.height * 0.17),
            outerRadius: rect.width * 0.072,
            innerRadius: rect.width * 0.024,
            color: preset.symbolColor.withAlphaComponent(0.72)
        )

        ctx.restoreGState()

        // Inner specular rim stroke
        ctx.saveGState()
        ctx.addPath(roundedPath)
        ctx.setStrokeColor(preset.borderColor.cgColor)
        ctx.setLineWidth(size * 0.014)
        ctx.strokePath()
        ctx.restoreGState()

        return image
    }

    private static func drawFourPointStar(
        in ctx: CGContext,
        center: CGPoint,
        outerRadius: CGFloat,
        innerRadius: CGFloat,
        color: NSColor
    ) {
        let path = CGMutablePath()
        let top = CGPoint(x: center.x, y: center.y + outerRadius)
        let right = CGPoint(x: center.x + outerRadius, y: center.y)
        let bottom = CGPoint(x: center.x, y: center.y - outerRadius)
        let left = CGPoint(x: center.x - outerRadius, y: center.y)

        path.move(to: top)
        path.addQuadCurve(to: right, control: CGPoint(x: center.x + innerRadius * 0.55, y: center.y + innerRadius * 0.55))
        path.addQuadCurve(to: bottom, control: CGPoint(x: center.x + innerRadius * 0.55, y: center.y - innerRadius * 0.55))
        path.addQuadCurve(to: left, control: CGPoint(x: center.x - innerRadius * 0.55, y: center.y - innerRadius * 0.55))
        path.addQuadCurve(to: top, control: CGPoint(x: center.x - innerRadius * 0.55, y: center.y + innerRadius * 0.55))
        path.closeSubpath()

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -outerRadius * 0.08), blur: outerRadius * 0.22, color: NSColor.black.withAlphaComponent(0.22).cgColor)
        ctx.addPath(path)
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }
}
