import AppKit

guard CommandLine.arguments.count >= 2 else {
    fputs("usage: swift make_icon.swift <output.png> [logo.png]\n", stderr)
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

let logoPath = CommandLine.arguments.count >= 3 ? CommandLine.arguments[2] : nil
if let logoPath, let logo = NSImage(contentsOfFile: logoPath) {
    let blueGradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.03, green: 0.28, blue: 0.62, alpha: 1),
        NSColor(calibratedRed: 0.05, green: 0.42, blue: 0.80, alpha: 1),
    ])!
    blueGradient.draw(in: shape, angle: 90)

    NSColor.white.withAlphaComponent(0.16).setStroke()
    shape.lineWidth = 8
    shape.stroke()

    let disc = NSBezierPath(ovalIn: NSRect(x: 112, y: 112, width: 800, height: 800))
    NSColor.white.setFill()
    disc.fill()

    let logoRect = NSRect(x: 162, y: 162, width: 700, height: 700)
    logo.draw(in: logoRect, from: .zero, operation: .sourceOver, fraction: 1.0)
} else {
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.10, green: 0.34, blue: 0.78, alpha: 1),
        NSColor(calibratedRed: 0.29, green: 0.63, blue: 0.98, alpha: 1),
    ])!
    gradient.draw(in: shape, angle: 90)

    NSColor.white.withAlphaComponent(0.18).setStroke()
    shape.lineWidth = 8
    shape.stroke()

    let pointSize: CGFloat = 520
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor.white]))
    if let cloud = NSImage(systemSymbolName: "icloud.fill", accessibilityDescription: "bhpan")?
        .withSymbolConfiguration(symbolConfig) {
        let bounds = cloud.size
        let scale = min(640 / max(bounds.width, 1), 460 / max(bounds.height, 1), 1.6)
        let width = bounds.width * scale
        let height = bounds.height * scale
        let rect = NSRect(x: (CGFloat(size) - width) / 2, y: (CGFloat(size) - height) / 2 + 18, width: width, height: height)
        cloud.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }
}

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("png encoding failed\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: output))
