#!/usr/bin/env swift
//
//  GenerateAppIcon.swift
//  myDeviceRecords — app icon generator
//
//      swift Tools/GenerateAppIcon.swift        (run from the repo root)
//
//  Renders from the same brand colours the app uses, so the icon can't drift
//  from the UI. The mark is a stacked record card set — the "records" idea —
//  over the brand gradient, drawn as vector shapes rather than an SF Symbol so
//  it stays crisp at 16pt in the Mac Finder.
//

import AppKit
import CoreGraphics
import Foundation

let canvas = 1024.0

// Matches Theme.accent / Theme.accentSecondary.
let accent = (r: 0.29, g: 0.44, b: 0.98)
let accentSecondary = (r: 0.55, g: 0.35, b: 0.98)

enum Variant {
    case light, dark, tinted

    var background: [(r: Double, g: Double, b: Double)] {
        switch self {
        case .light:
            // Deeper than the in-app gradient: an icon sits on an arbitrary
            // wallpaper and needs more contrast than a card does.
            [(r: 0.19, g: 0.33, b: 0.94), (r: 0.58, g: 0.31, b: 0.96)]
        case .dark:
            [(r: 0.08, g: 0.11, b: 0.28), (r: 0.19, g: 0.10, b: 0.34)]
        case .tinted:
            // Grayscale only — the system applies the user's tint.
            [(r: 0.10, g: 0.10, b: 0.10), (r: 0.27, g: 0.27, b: 0.27)]
        }
    }

    /// Card fills, back to front.
    var cards: [(Double, Double, Double, Double)] {
        switch self {
        case .light:  [(1, 1, 1, 0.34), (1, 1, 1, 0.62), (1, 1, 1, 1)]
        case .dark:   [(1, 1, 1, 0.26), (1, 1, 1, 0.52), (0.97, 0.98, 1, 1)]
        case .tinted: [(1, 1, 1, 0.30), (1, 1, 1, 0.58), (1, 1, 1, 1)]
        }
    }

    var showsCheck: Bool { self != .tinted }
}

func makeContext(_ size: Double) -> CGContext {
    guard let context = CGContext(
        data: nil, width: Int(size), height: Int(size),
        bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        // No alpha channel: App Store Connect rejects app icons that carry one,
        // and only says so at upload time.
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { fatalError("Could not create bitmap context") }
    return context
}

func drawBackground(_ context: CGContext, _ variant: Variant, _ size: Double) {
    let stops = variant.background
    let colors = stops.map { CGColor(red: $0.r, green: $0.g, blue: $0.b, alpha: 1) } as CFArray

    if let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]
    ) {
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0),
            options: []
        )
    }

    let highlight = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.16),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0),
    ] as CFArray
    if let glow = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: highlight, locations: [0, 1]
    ) {
        context.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: size * 0.26, y: size * 0.80), startRadius: 0,
            endCenter: CGPoint(x: size * 0.26, y: size * 0.80), endRadius: size * 0.75,
            options: []
        )
    }
}

/// Three offset rounded cards, largest in front, with a check on the top card.
func drawMark(_ context: CGContext, _ variant: Variant, _ size: Double) {
    let width = size * 0.470
    let height = size * 0.330
    let radius = size * 0.052
    let step = size * 0.062

    let centerX = size * 0.500
    let baseY = size * 0.285

    for (layer, fill) in variant.cards.enumerated() {
        // Back cards are inset and raised so only a sliver shows — enough to
        // read as a stack without stealing area from the front card.
        let inset = Double(variant.cards.count - 1 - layer) * (size * 0.040)
        let rect = CGRect(
            x: centerX - (width - inset) / 2,
            y: baseY + Double(variant.cards.count - 1 - layer) * step,
            width: width - inset,
            height: height
        )

        context.saveGState()
        if layer == variant.cards.count - 1 {
            context.setShadow(
                offset: CGSize(width: 0, height: -size * 0.016),
                blur: size * 0.05,
                color: CGColor(red: 0.04, green: 0.02, blue: 0.20, alpha: 0.34)
            )
        }
        let path = CGPath(
            roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil
        )
        context.addPath(path)
        context.setFillColor(CGColor(red: fill.0, green: fill.1, blue: fill.2, alpha: fill.3))
        context.fillPath()
        context.restoreGState()
    }

    // Front card content: two text lines plus a check, suggesting a record.
    let front = CGRect(
        x: centerX - width / 2, y: baseY, width: width, height: height
    )

    let lineHeight = size * 0.030
    let lineX = front.minX + size * 0.055
    let lineWidths = [width * 0.44, width * 0.30]

    for (row, lineWidth) in lineWidths.enumerated() {
        let y = front.maxY - size * 0.105 - Double(row) * (lineHeight + size * 0.030)
        let rect = CGRect(x: lineX, y: y, width: lineWidth, height: lineHeight)
        context.addPath(CGPath(
            roundedRect: rect, cornerWidth: lineHeight / 2, cornerHeight: lineHeight / 2,
            transform: nil
        ))
        context.setFillColor(CGColor(
            red: accent.r, green: accent.g, blue: accent.b,
            alpha: variant.showsCheck ? (row == 0 ? 0.85 : 0.45) : 0.55
        ))
        context.fillPath()
    }

    guard variant.showsCheck else { return }

    // Check badge on the front card's trailing edge.
    let badgeCenter = CGPoint(x: front.maxX - size * 0.088, y: front.minY + size * 0.098)
    let badgeRadius = size * 0.062

    context.saveGState()
    context.setLineWidth(size * 0.024)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.beginPath()
    context.move(to: CGPoint(x: badgeCenter.x - badgeRadius * 0.62, y: badgeCenter.y + badgeRadius * 0.05))
    context.addLine(to: CGPoint(x: badgeCenter.x - badgeRadius * 0.14, y: badgeCenter.y - badgeRadius * 0.42))
    context.addLine(to: CGPoint(x: badgeCenter.x + badgeRadius * 0.64, y: badgeCenter.y + badgeRadius * 0.48))
    context.replacePathWithStrokedPath()
    context.clip()

    let markColors = [
        CGColor(red: accent.r, green: accent.g, blue: accent.b, alpha: 1),
        CGColor(red: accentSecondary.r, green: accentSecondary.g, blue: accentSecondary.b, alpha: 1),
    ] as CFArray
    if let markGradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: markColors, locations: [0, 1]
    ) {
        context.drawLinearGradient(
            markGradient,
            start: CGPoint(x: badgeCenter.x - badgeRadius, y: badgeCenter.y + badgeRadius),
            end: CGPoint(x: badgeCenter.x + badgeRadius, y: badgeCenter.y - badgeRadius),
            options: []
        )
    }
    context.restoreGState()
}

func render(_ variant: Variant, size: Double) -> CGImage {
    let context = makeContext(size)
    drawBackground(context, variant, size)
    drawMark(context, variant, size)
    guard let image = context.makeImage() else { fatalError("Render failed") }
    return image
}

func write(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL, "public.png" as CFString, 1, nil
    ) else { fatalError("Could not create \(url.lastPathComponent)") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fatalError("Could not write \(url.lastPathComponent)")
    }
}

// MARK: - Run

let repoRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconSet = repoRoot.appendingPathComponent(
    "myDeviceRecords/Assets.xcassets/AppIcon.appiconset"
)

guard FileManager.default.fileExists(atPath: iconSet.path) else {
    fatalError("Run this from the repo root — \(iconSet.path) not found")
}

for (variant, name) in [(Variant.light, "AppIcon.png"),
                        (.dark, "AppIcon-Dark.png"),
                        (.tinted, "AppIcon-Tinted.png")] {
    write(render(variant, size: canvas), to: iconSet.appendingPathComponent(name))
    print("✓ \(name)  1024×1024")
}

// macOS needs the full ladder; the Finder and Dock pick per context.
for size in [16.0, 32, 64, 128, 256, 512, 1024] {
    let name = "AppIcon-mac-\(Int(size)).png"
    write(render(.light, size: size), to: iconSet.appendingPathComponent(name))
    print("✓ \(name)  \(Int(size))×\(Int(size))")
}

print("\nDone. Icons written to \(iconSet.path)")
