// Generates AppIcon.icns from the ClaudeControl logo (arc + terminal symbol).
// Run from the project root: swift Scripts/make_icon.swift
// Output: AppIcon.icns in the current directory.

import AppKit
import CoreGraphics
import Foundation

// MARK: - Render one icon size

private func render(size: Int) -> Data {
    let s = CGFloat(size)
    guard let ctx = CGContext(
        data: nil, width: size, height: size,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fatalError("CGContext init failed") }

    // Dark rounded-rect background (standard macOS icon corner = ~22%)
    let cornerR = s * 0.22
    let bgPath = CGPath(
        roundedRect: CGRect(x: 0, y: 0, width: s, height: s),
        cornerWidth: cornerR, cornerHeight: cornerR, transform: nil
    )
    ctx.setFillColor(CGColor(red: 0.059, green: 0.059, blue: 0.071, alpha: 1.0))
    ctx.addPath(bgPath); ctx.fillPath()
    ctx.addPath(bgPath); ctx.clip()

    let orange = CGColor(red: 0.89, green: 0.50, blue: 0.18, alpha: 1.0)
    let center = CGPoint(x: s / 2, y: s / 2)

    // Claude orbital arc — 270°, gap on right side
    ctx.setStrokeColor(orange)
    ctx.setLineWidth(s * 0.048)
    ctx.setLineCap(.round)
    ctx.addArc(center: center, radius: s * 0.355,
               startAngle: .pi / 4,
               endAngle: -.pi / 4,
               clockwise: false)
    ctx.strokePath()

    // Terminal ">_" symbol centred inside the arc
    let fontSize = s * 0.26
    let font = CTFontCreateWithName("Menlo-Bold" as CFString, fontSize, nil)
    let attrs: [CFString: Any] = [
        kCTFontAttributeName: font,
        kCTForegroundColorAttributeName: orange
    ]
    let str = NSAttributedString(string: ">_", attributes: attrs as [NSAttributedString.Key: Any])
    let line = CTLineCreateWithAttributedString(str)
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    ctx.textPosition = CGPoint(
        x: center.x - bounds.width / 2 - bounds.minX,
        y: center.y - bounds.height / 2 - bounds.minY
    )
    CTLineDraw(line, ctx)

    guard let img = ctx.makeImage() else { fatalError("makeImage failed") }
    let rep = NSBitmapImageRep(cgImage: img)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("PNG conversion failed")
    }
    return png
}

// MARK: - Build iconset and convert to .icns

let fm = FileManager.default
let iconset = URL(fileURLWithPath: "AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)

let sizes: [(pt: Int, scale: Int)] = [
    (16,1),(16,2),(32,1),(32,2),
    (128,1),(128,2),(256,1),(256,2),
    (512,1),(512,2)
]
for (pt, scale) in sizes {
    let name = scale > 1 ? "icon_\(pt)x\(pt)@2x.png" : "icon_\(pt)x\(pt).png"
    let data = render(size: pt * scale)
    try! data.write(to: iconset.appendingPathComponent(name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["--convert", "icns", "--output", "AppIcon.icns", "AppIcon.iconset"]
try! proc.run()
proc.waitUntilExit()
try? fm.removeItem(at: iconset)

print("✓ AppIcon.icns")
