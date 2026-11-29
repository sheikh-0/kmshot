import AppKit

// Renders KMshot's app icon (original artwork in the macOS app-icon idiom):
// dark rounded tile, viewfinder corners, dashed selection, fat red arrow.
// Usage: swiftc scripts/make-icon/main.swift Sources/Geometry.swift -o build/make-icon
//        build/make-icon <output.iconset dir>

let canvas: CGFloat = 1024

func drawIcon(in ctx: CGContext) {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Tile with drop shadow and graphite gradient.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.18, blue: 0.22, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let gradient = CGGradient(colorsSpace: space, colors: [
        CGColor(srgbRed: 0.33, green: 0.36, blue: 0.42, alpha: 1),
        CGColor(srgbRed: 0.13, green: 0.15, blue: 0.19, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    ctx.restoreGState()

    // Viewfinder corner brackets.
    let finder = tile.insetBy(dx: 120, dy: 120)
    let arm: CGFloat = 130
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.92))
    ctx.setLineWidth(34)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    for (corner, dx, dy) in [(CGPoint(x: finder.minX, y: finder.maxY), 1.0, -1.0),
                             (CGPoint(x: finder.maxX, y: finder.maxY), -1.0, -1.0),
                             (CGPoint(x: finder.minX, y: finder.minY), 1.0, 1.0),
                             (CGPoint(x: finder.maxX, y: finder.minY), -1.0, 1.0)] {
        ctx.move(to: CGPoint(x: corner.x, y: corner.y + dy * arm))
        ctx.addLine(to: corner)
        ctx.addLine(to: CGPoint(x: corner.x + dx * arm, y: corner.y))
    }
    ctx.strokePath()

    // Dashed selection rectangle.
    let selection = CGRect(x: 395, y: 470, width: 330, height: 245)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.85))
    ctx.setLineWidth(16)
    ctx.setLineCap(.butt)
    ctx.setLineDash(phase: 0, lengths: [38, 22])
    ctx.stroke(selection)
    ctx.setLineDash(phase: 0, lengths: [])

    // Fat red arrow pointing into the selection.
    guard let points = Geometry.arrowPolygon(from: CGPoint(x: 270, y: 280), to: CGPoint(x: 520, y: 540),
                                             shaftWidth: 82, headLength: 190, headWidth: 205) else { return }
    let arrow = CGMutablePath()
    arrow.addLines(between: points)
    arrow.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: CGColor(gray: 0, alpha: 0.45))
    ctx.addPath(arrow)
    ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.15, blue: 0.12, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(arrow)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
    ctx.setLineWidth(12)
    ctx.strokePath()
}

func renderPNG(pixels: Int, to url: URL) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw NSError(domain: "make-icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "context failed"])
    }
    ctx.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    drawIcon(in: ctx)
    guard let image = ctx.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw NSError(domain: "make-icon", code: 2, userInfo: [NSLocalizedDescriptionKey: "encode failed"])
    }
    try png.write(to: url)
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write("usage: make-icon <output.iconset>\n".data(using: .utf8)!)
    exit(2)
}
let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try renderPNG(pixels: base, to: outDir.appendingPathComponent("icon_\(base)x\(base).png"))
    try renderPNG(pixels: base * 2, to: outDir.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
print("Wrote iconset to \(outDir.path)")
