import AppKit

// Minimal assert-based tests (Command Line Tools ship no XCTest).
// Run via ./test.sh; optional arg = path for the rendered sample PNG.

var failures = 0
func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition { failures += 1; print("FAIL (line \(line)): \(message)") }
}
func approx(_ a: CGFloat, _ b: CGFloat, _ eps: CGFloat = 0.001) -> Bool { abs(a - b) < eps }

// MARK: Geometry.rect
let r = Geometry.rect(from: CGPoint(x: 50, y: 10), to: CGPoint(x: 10, y: 40))
check(r == CGRect(x: 10, y: 10, width: 40, height: 30), "rect normalises any drag direction")

// MARK: Geometry.displayLocalTopLeft
let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
check(Geometry.displayLocalTopLeft(CGRect(x: 100, y: 800, width: 200, height: 100), screenFrame: main)
      == CGRect(x: 100, y: 82, width: 200, height: 100), "flips y on the main display")
let left = CGRect(x: -1920, y: -200, width: 1920, height: 1080)   // secondary display left/below
check(Geometry.displayLocalTopLeft(CGRect(x: -1820, y: 780, width: 100, height: 50), screenFrame: left)
      == CGRect(x: 100, y: 50, width: 100, height: 50), "handles negative-origin secondary displays")

// MARK: Geometry.fitZoom
check(Geometry.fitZoom(content: CGSize(width: 100, height: 100), into: CGSize(width: 500, height: 500)) == 1,
      "never upscales")
check(approx(Geometry.fitZoom(content: CGSize(width: 2000, height: 500), into: CGSize(width: 1000, height: 1000)), 0.5),
      "fits the limiting dimension")
check(Geometry.fitZoom(content: .zero, into: CGSize(width: 10, height: 10)) == 1, "zero content is safe")

// MARK: Geometry.arrowPolygon
check(Geometry.arrowPolygon(from: .zero, to: CGPoint(x: 0.5, y: 0), shaftWidth: 10, headLength: 30, headWidth: 30) == nil,
      "degenerate arrow -> nil")
if let arrow = Geometry.arrowPolygon(from: .zero, to: CGPoint(x: 100, y: 0), shaftWidth: 10, headLength: 30, headWidth: 30) {
    check(arrow.count == 7, "arrow has 7 vertices")
    check(arrow[3] == CGPoint(x: 100, y: 0), "tip is the end point")
    check(approx(arrow[2].x, 70) && approx(arrow[2].y, 15), "full-size head on long arrow")
    check(approx(arrow[1].y, 5) && approx(arrow[0].y, 1.75), "shaft tapers toward the tail")
} else { check(false, "long arrow produced nil") }
if let short = Geometry.arrowPolygon(from: .zero, to: CGPoint(x: 20, y: 0), shaftWidth: 10, headLength: 30, headWidth: 30) {
    check(approx(short[2].x, 8), "short arrow head scales to 60% of length")
} else { check(false, "short arrow produced nil") }

// MARK: Annotation.isMeaningful
check(!Annotation.arrow(from: .zero, to: CGPoint(x: 2, y: 2)).isMeaningful, "tiny arrow discarded")
check(Annotation.arrow(from: .zero, to: CGPoint(x: 20, y: 0)).isMeaningful, "real arrow kept")
check(!Annotation.stroke([.zero]).isMeaningful, "single-point stroke discarded")
check(!Annotation.text("   ", origin: .zero).isMeaningful, "blank text discarded")
check(Annotation.text("hi", origin: .zero).isMeaningful, "text kept")

// MARK: AnnotationRenderer.compose (2x Retina render)
func makeBase(width: Int, height: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let colors = [CGColor(srgbRed: 0.93, green: 0.94, blue: 0.96, alpha: 1),
                  CGColor(srgbRed: 0.80, green: 0.84, blue: 0.90, alpha: 1)]
    let gradient = CGGradient(colorsSpace: ctx.colorSpace, colors: colors as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
    return ctx.makeImage()!
}

func pixel(_ image: CGImage, x: Int, yFromBottom: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
    var data = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: -x, y: -yFromBottom, width: image.width, height: image.height))
    return (data[0], data[1], data[2])
}

let pointSize = CGSize(width: 400, height: 250)
let base = makeBase(width: 800, height: 500)
let annotations: [Annotation] = [
    .arrow(from: CGPoint(x: 40, y: 40), to: CGPoint(x: 220, y: 160)),
    .arrow(from: CGPoint(x: 370, y: 40), to: CGPoint(x: 340, y: 60)),       // short arrow
    .stroke((0...40).map { i in CGPoint(x: 250 + CGFloat(i) * 3, y: 180 + 25 * sin(CGFloat(i) / 5)) }),
    .text("Look here!", origin: CGPoint(x: 30, y: 200)),
]
if let out = AnnotationRenderer.compose(base: base, pointSize: pointSize, annotations: annotations) {
    check(out.width == 800 && out.height == 500, "render keeps full pixel resolution")
    // A point on the arrow shaft, in pixels (2x): (130,100)pt -> (260,200)px
    let shaft = pixel(out, x: 260, yFromBottom: 200)
    check(shaft.r > 200 && shaft.g < 80 && shaft.b < 80, "arrow shaft is red, got \(shaft)")
    let untouched = pixel(out, x: 700, yFromBottom: 40)
    check(untouched.r > 150 && untouched.g > 150, "background untouched, got \(untouched)")

    if CommandLine.arguments.count > 1 {
        let rep = NSBitmapImageRep(cgImage: out)
        rep.size = pointSize
        try rep.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        print("Wrote sample render to \(CommandLine.arguments[1])")
    }
} else { check(false, "compose returned nil") }
check(AnnotationRenderer.compose(base: base, pointSize: .zero, annotations: []) == nil, "zero point size rejected")

print(failures == 0 ? "All tests passed" : "\(failures) test(s) FAILED")
exit(failures == 0 ? 0 : 1)
