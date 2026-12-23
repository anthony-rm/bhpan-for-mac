import AppKit
import CoreText

guard CommandLine.arguments.count >= 2 else {
    fputs("usage: swift make_icon.swift <output.png>\n", stderr)
    exit(1)
}

let size = 1024
let output = CommandLine.arguments[1]

guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                 pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0) else {
    fputs("could not allocate bitmap\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high

let tile = NSRect(x: 64, y: 64, width: 896, height: 896)
let shape = NSBezierPath(roundedRect: tile, xRadius: 200, yRadius: 200)
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.05, green: 0.34, blue: 0.74, alpha: 1),
    NSColor(calibratedRed: 0.20, green: 0.56, blue: 0.96, alpha: 1),
])!
gradient.draw(in: shape, angle: 90)

NSColor.white.withAlphaComponent(0.16).setStroke()
shape.lineWidth = 8
shape.stroke()

let font = NSFont(name: "PingFangSC-Semibold", size: 315) ?? NSFont.systemFont(ofSize: 315, weight: .semibold)
let attributed = NSAttributedString(string: "北航", attributes: [
    .font: font,
    .foregroundColor: NSColor.white,
])
let line = CTLineCreateWithAttributedString(attributed)
let bounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
let context = NSGraphicsContext.current!.cgContext
context.textMatrix = CGAffineTransform(translationX: (CGFloat(size) - bounds.width) / 2 - bounds.minX,
                                       y: (CGFloat(size) - bounds.height) / 2 - bounds.minY)
CTLineDraw(line, context)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("png encoding failed\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: output))
