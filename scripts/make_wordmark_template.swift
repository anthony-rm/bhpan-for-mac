import AppKit
import CoreText
import Foundation

// Builds an SF Symbols Template v.7.0 SVG from a short wordmark (text outlined
// with CoreText), for the Finder FileProvider sidebar symbol. No Xcode needed.
// Usage: swift make_wordmark_template.swift <out.svg> <symbol-name> <text>

guard CommandLine.arguments.count >= 4 else {
    fputs("usage: make_wordmark_template.swift <out.svg> <symbol-name> <text>\n", stderr)
    exit(1)
}
let outputPath = CommandLine.arguments[1]
let symbolName = CommandLine.arguments[2]
let text = CommandLine.arguments[3]

let capHeight: CGFloat = 70.459
let sideBearing: CGFloat = 12.0
let artworkScale: CGFloat = 0.82
let baseline: CGFloat = 696.0
let top: CGFloat = baseline - capHeight
let guideLeft: CGFloat = 263.0
let guideRight: CGFloat = 3036.0
let marginTop: CGFloat = 600.785
let marginBottom: CGFloat = 720.121
let columns: [(weight: String, x: CGFloat)] = [("Ultralight", 505.702), ("Regular", 1394.79), ("Black", 2877.35)]
let maximumWidth = capHeight * 2.5

let font = NSFont(name: "PingFangSC-Semibold", size: 100) ?? NSFont.systemFont(ofSize: 100, weight: .semibold)
let attributed = NSAttributedString(string: text, attributes: [.font: font])
let line = CTLineCreateWithAttributedString(attributed)
let combined = CGMutablePath()

for case let runObject as CTRun in (CTLineGetGlyphRuns(line) as NSArray) {
    let run = runObject
    let count = CTRunGetGlyphCount(run)
    var glyphs = [CGGlyph](repeating: 0, count: count)
    var positions = [CGPoint](repeating: .zero, count: count)
    CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
    CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
    let attributes = CTRunGetAttributes(run) as NSDictionary
    let runFont = attributes[kCTFontAttributeName] as! CTFont
    for index in 0..<count {
        guard let glyphPath = CTFontCreatePathForGlyph(runFont, glyphs[index], nil) else { continue }
        var transform = CGAffineTransform(translationX: positions[index].x, y: positions[index].y)
        if let placed = glyphPath.copy(using: &transform) {
            combined.addPath(placed)
        }
    }
}

let box = combined.boundingBoxOfPath
guard box.width > 0, box.height > 0 else {
    fputs("no glyph geometry for text\n", stderr)
    exit(1)
}
let scale = artworkScale * capHeight / box.height
let artHeight = box.height * scale
let artWidth = box.width * scale
if artWidth > maximumWidth {
    fputs("wordmark too wide for symbol template\n", stderr)
    exit(1)
}
let advance = artWidth + 2 * sideBearing

func format(_ value: CGFloat) -> String {
    var text = String(format: "%.3f", Double(value))
    while text.hasSuffix("0") { text.removeLast() }
    if text.hasSuffix(".") { text.removeLast() }
    return text
}

func point(_ p: CGPoint, _ t: CGAffineTransform) -> String {
    let q = p.applying(t)
    return "\(format(q.x)) \(format(q.y))"
}

func svgPath(_ path: CGPath, transform: CGAffineTransform) -> String {
    var parts: [String] = []
    path.applyWithBlock { elementPointer in
        let element = elementPointer.pointee
        switch element.type {
        case .moveToPoint:
            parts.append("M" + point(element.points[0], transform))
        case .addLineToPoint:
            parts.append("L" + point(element.points[0], transform))
        case .addQuadCurveToPoint:
            parts.append("Q" + point(element.points[0], transform) + " " + point(element.points[1], transform))
        case .addCurveToPoint:
            parts.append("C" + point(element.points[0], transform) + " " + point(element.points[1], transform) + " " + point(element.points[2], transform))
        case .closeSubpath:
            parts.append("Z")
        @unknown default:
            break
        }
    }
    return parts.joined(separator: " ")
}

var glyphGroups: [String] = []
for column in columns {
    let tx = column.x + sideBearing - box.minX * scale
    let ty = baseline - (capHeight - artHeight) / 2 + box.minY * scale
    let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: tx, ty: ty)
    glyphGroups.append("    <g id=\"\(column.weight)-S\"><path d=\"\(svgPath(combined, transform: transform))\"/></g>")
}

let baselines: [(String, CGFloat)] = [("S", 696), ("M", 1126), ("L", 1556)]
let caplines: [(String, CGFloat)] = [("S", 625.541), ("M", 1055.54), ("L", 1485.54)]
var guides: [String] = []
for (size, y) in baselines {
    guides.append("  <line id=\"Baseline-\(size)\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5;\" x1=\"\(format(guideLeft))\" y1=\"\(format(y))\" x2=\"\(format(guideRight))\" y2=\"\(format(y))\"/>")
}
for (size, y) in caplines {
    guides.append("  <line id=\"Capline-\(size)\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5;\" x1=\"\(format(guideLeft))\" y1=\"\(format(y))\" x2=\"\(format(guideRight))\" y2=\"\(format(y))\"/>")
}
for column in columns {
    let left = column.x
    let right = column.x + advance
    guides.append("  <line id=\"left-margin-\(column.weight)-S\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5;\" x1=\"\(format(left))\" y1=\"\(format(marginTop))\" x2=\"\(format(left))\" y2=\"\(format(marginBottom))\"/>")
    guides.append("  <line id=\"right-margin-\(column.weight)-S\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5;\" x1=\"\(format(right))\" y1=\"\(format(marginTop))\" x2=\"\(format(right))\" y2=\"\(format(marginBottom))\"/>")
}

let escapedName = symbolName
    .replacingOccurrences(of: "&", with: "&amp;")
    .replacingOccurrences(of: "<", with: "&lt;")
    .replacingOccurrences(of: ">", with: "&gt;")

let template = """
<?xml version="1.0" encoding="UTF-8"?>
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 3300 2200">
 <g id="Notes">
  <text id="template-version" style="stroke:none;fill:black;font-family:sans-serif;font-size:13;" transform="matrix(1 0 0 1 3036 1933)"><tspan x="0" y="0">Template v.7.0</tspan></text>
  <text id="descriptive-name" style="stroke:none;fill:black;font-family:sans-serif;font-size:13;" transform="matrix(1 0 0 1 3036 1969)"><tspan x="0" y="0">\(escapedName)</tspan></text>
 </g>
 <g id="Guides">
\(guides.joined(separator: "\n"))
 </g>
 <g id="Symbols">
\(glyphGroups.joined(separator: "\n"))
 </g>
</svg>

"""
try template.write(toFile: outputPath, atomically: true, encoding: .utf8)
print("wrote \(outputPath)")
