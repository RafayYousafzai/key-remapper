#!/usr/bin/env swift
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: args[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> NSImage {
    let size = NSSize(width: pixelSize, height: pixelSize)
    let image = NSImage(size: size)
    image.lockFocus()

    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    let s = CGFloat(pixelSize)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // Standard macOS Dock squircle proportions
    let inset = s * 0.095
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Subtle elevation shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(cardPath)
    ctx.setFillColor(NSColor(calibratedWhite: 0.08, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle: matte dark charcoal matching native macOS 27 dark Dock icons
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(calibratedRed: 0.145, green: 0.148, blue: 0.165, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.068, green: 0.070, blue: 0.080, alpha: 1.0).cgColor
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: cardRect.midX, y: cardRect.maxY),
            end: CGPoint(x: cardRect.midX, y: cardRect.minY),
            options: []
        )
    }

    // Subtle hairline top/edge rim
    ctx.addPath(cardPath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.11).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.strokePath()

    // Minimal, crisp Apple-blue Command (⌘) glyph centered cleanly
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: cardRect.width * 0.46, weight: .semibold)
    if let glyph = NSImage(systemSymbolName: "command", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig) {
        let glyphSize = glyph.size
        let drawRect = NSRect(
            x: cardRect.midX - glyphSize.width / 2,
            y: cardRect.midY - glyphSize.height / 2,
            width: glyphSize.width,
            height: glyphSize.height
        )

        // Render gradient-filled glyph cleanly using sourceAtop
        let tinted = NSImage(size: glyphSize)
        tinted.lockFocus()
        let r = NSRect(origin: .zero, size: glyphSize)
        glyph.draw(in: r)
        if let tCtx = NSGraphicsContext.current?.cgContext {
            tCtx.setBlendMode(.sourceAtop)
            let glyphColors = [
                NSColor(calibratedRed: 0.28, green: 0.72, blue: 1.0, alpha: 1.0).cgColor,  // Crisp Sky Blue
                NSColor(calibratedRed: 0.04, green: 0.52, blue: 1.0, alpha: 1.0).cgColor   // Apple System Blue
            ] as CFArray
            if let gGrad = CGGradient(colorsSpace: colorSpace, colors: glyphColors, locations: [0.0, 1.0]) {
                tCtx.drawLinearGradient(
                    gGrad,
                    start: CGPoint(x: r.midX, y: r.maxY),
                    end: CGPoint(x: r.midX, y: r.minY),
                    options: []
                )
            }
        }
        tinted.unlockFocus()

        tinted.draw(in: drawRect)
    }

    ctx.restoreGState()
    image.unlockFocus()
    return image
}

let specs: [(name: String, size: Int)] = [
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

for spec in specs {
    let img = renderIcon(pixelSize: spec.size)
    guard let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to render \(spec.name)\n", stderr)
        exit(1)
    }
    try png.write(to: iconsetURL.appendingPathComponent(spec.name))
}

print("Generated minimal dark-mode iconset at \(iconsetURL.path)")
