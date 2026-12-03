#!/usr/bin/env swift
import AppKit
import Foundation

let fm = FileManager.default
let iconsetURL = URL(fileURLWithPath: "Assets/AppIcon.iconset")
try? fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(size: Int, outputURL: URL) {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    if let ctx = NSGraphicsContext.current?.cgContext {
        let rect = CGRect(x: 0, y: 0, width: s, height: s)
        let bgPath = CGPath(roundedRect: rect.insetBy(dx: s * 0.06, dy: s * 0.06), cornerWidth: s * 0.22, cornerHeight: s * 0.22, transform: nil)
        ctx.addPath(bgPath)
        ctx.setFillColor(NSColor(srgbRed: 0.07, green: 0.09, blue: 0.15, alpha: 1.0).cgColor)
        ctx.fillPath()

        ctx.addPath(bgPath)
        ctx.setStrokeColor(NSColor(srgbRed: 0.14, green: 0.39, blue: 0.92, alpha: 0.8).cgColor)
        ctx.setLineWidth(max(1.5, s * 0.02))
        ctx.strokePath()

        let center = CGPoint(x: s / 2, y: s / 2)
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: -32 * .pi / 180)
        ctx.setStrokeColor(NSColor(srgbRed: 0.22, green: 0.74, blue: 0.97, alpha: 1.0).cgColor)
        ctx.setLineWidth(max(2.0, s * 0.045))
        ctx.strokeEllipse(in: CGRect(x: -s * 0.38, y: -s * 0.14, width: s * 0.76, height: s * 0.28))
        ctx.restoreGState()

        let coreR = s * 0.22
        ctx.setFillColor(NSColor(srgbRed: 0.08, green: 0.10, blue: 0.16, alpha: 1.0).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - coreR, y: center.y - coreR, width: coreR * 2, height: coreR * 2))
        ctx.setStrokeColor(NSColor(srgbRed: 0.14, green: 0.39, blue: 0.92, alpha: 1.0).cgColor)
        ctx.setLineWidth(max(2.0, s * 0.05))
        ctx.strokeEllipse(in: CGRect(x: center.x - coreR, y: center.y - coreR, width: coreR * 2, height: coreR * 2))

        let dotColors: [NSColor] = [
            NSColor(srgbRed: 0.06, green: 0.78, blue: 0.50, alpha: 1.0),
            NSColor(srgbRed: 0.96, green: 0.62, blue: 0.07, alpha: 1.0),
            NSColor(srgbRed: 0.23, green: 0.51, blue: 0.96, alpha: 1.0),
        ]
        let dotR = max(2.0, s * 0.045)
        let spacing = s * 0.10
        for (i, c) in dotColors.enumerated() {
            let dx = CGFloat(i - 1) * spacing
            ctx.setFillColor(c.cgColor)
            ctx.fillEllipse(in: CGRect(x: center.x + dx - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    if let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: outputURL)
    }
}

let specs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for (px, filename) in specs {
    renderIcon(size: px, outputURL: iconsetURL.appendingPathComponent(filename))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetURL.path, "-o", "Assets/AppIcon.icns"]
try? proc.run()
proc.waitUntilExit()
