import AppKit
import AVFoundation
import Carbon.HIToolbox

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

// MARK: Shortcut / Settings / file names
check(Shortcut.symbols(for: UInt32(cmdKey | shiftKey | optionKey | controlKey)) == "⌃⌥⇧⌘", "modifier order is ⌃⌥⇧⌘")
check(Config.defaultScreenshotShortcut.display == "⇧⌘2", "screenshot default ⇧⌘2")
check(Config.defaultRecordingShortcut.display == "⇧⌘1", "recording default ⇧⌘1")
check(Config.defaultScreenshotShortcut != Config.defaultRecordingShortcut, "defaults differ")
check(!Shortcut(keyCode: 18, modifiers: UInt32(shiftKey), key: "1").isUsableGlobally, "shift-only shortcut rejected")
check(Shortcut.carbonModifiers([.command, .option]) == UInt32(cmdKey | optionKey), "NSEvent flags -> Carbon")
check(Shortcut.keyName(keyCode: kVK_F5, characters: nil) == "F5", "function keys are named")
check(Shortcut.keyName(keyCode: kVK_ANSI_R, characters: "r") == "R", "letters uppercased")
check(Shortcut.keyName(keyCode: 999, characters: "\u{1b}") == nil, "control characters rejected")
check(Settings.clampDelay(-3) == 0 && Settings.clampDelay(99) == Config.maxCaptureDelay && Settings.clampDelay(7) == 7,
      "delay clamped to 0...max")
var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
let date = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 9, minute: 5, second: 3))!
check(RecordingFiles.baseName(for: date) == "KMshot 2026-12-01 at 09.05.03", "Screenshot.app-style name")
let folder = URL(fileURLWithPath: "/tmp/x", isDirectory: true)
let taken: Set<String> = ["/tmp/x/a.gif", "/tmp/x/a (2).gif"]
check(RecordingFiles.uniqueURL(in: folder, baseName: "a", fileExtension: "gif", exists: { taken.contains($0.path) }).path
      == "/tmp/x/a (3).gif", "picks the first free name")

// MARK: Geometry (video / timeline)
check(Geometry.evenPixelSize(points: CGSize(width: 100.5, height: 51), scale: 2, maxDimension: 4000)
      == CGSize(width: 200, height: 102), "even pixel size")
check(Geometry.evenPixelSize(points: CGSize(width: 3000, height: 1000), scale: 2, maxDimension: 3000)
      == CGSize(width: 3000, height: 1000), "capped to max dimension, aspect kept")
let track = CGRect(x: 10, y: 0, width: 100, height: 10)
check(Geometry.timelineTime(x: 60, track: track, duration: 8) == 4, "x -> time")
check(Geometry.timelineTime(x: -50, track: track, duration: 8) == 0, "x clamped left")
check(Geometry.timelineX(time: 2, track: track, duration: 8) == 35, "time -> x")
let span = Geometry.clampSpan(start: 4.95, end: 4.96, duration: 5, minLength: 0.1)
check(approx(span.start, 4.9) && approx(span.end, 5), "span kept inside duration with min length, got \(span)")
check(Geometry.clampSpan(start: -1, end: 2, duration: 5, minLength: 0.1) == (0, 2), "negative start clamped")

// MARK: TimedAnnotation / GifPlanner
let timed = [TimedAnnotation(annotation: .text("a", origin: .zero), start: 1, end: 2),
             TimedAnnotation(annotation: .text("b", origin: .zero), start: 1.5, end: 3)]
check(TimedAnnotation.visibleIndices(timed, at: 0.5) == [], "none visible before start")
check(TimedAnnotation.visibleIndices(timed, at: 1.75) == [0, 1], "overlapping spans")
check(TimedAnnotation.visibleIndices(timed, at: 2.5) == [1], "first ended")
let plan = GifPlanner.plan(frameTimes: [0, 0.5], duration: 1, fps: 4) { $0 >= 0.75 ? [0] : [] }
check(plan.count == 3, "static frames merge, annotation change splits, got \(plan)")
if plan.count == 3 {
    check(plan[0].sourceTime == 0 && approx(plan[0].delay, 0.5), "first frame held 0.5 s")
    check(plan[1].sourceTime == 0.5 && approx(plan[1].delay, 0.25), "second frame until annotation")
    check(plan[2].sourceTime == 0.5 && plan[2].time == 0.75, "annotated tail")
}
check(GifPlanner.plan(frameTimes: [], duration: 1, fps: 12) { _ in [] }.isEmpty, "no frames -> empty plan")
check(approx(GifPlanner.plan(frameTimes: [0.2], duration: 1, fps: 10) { _ in [] }.map(\.delay).reduce(0, +), 1),
      "delays add up to the duration")

check(VideoExporter.annotationChangeTimes(timed, duration: 2.5).count == 3, "change times inside duration only")
check(VideoExporter.annotationChangeTimes(timed, duration: 2.5).first == 1, "first change at first start")

// MARK: VideoExporter (synthetic recording -> MP4 + GIF)
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("kmshot-tests-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmp) }

/// Like a real recording: session starts at a large host-clock time, and frames arrive only on change.
func makeRecording(_ url: URL, width: Int, height: Int, frames: [(time: Double, gray: UInt8)], end: Double) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: VideoSettings.h264(width: width, height: height, fps: 30))
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
    writer.add(input)
    writer.startWriting()
    let origin = 5000.0
    writer.startSession(atSourceTime: CMTime(seconds: origin, preferredTimescale: 600))
    for frame in frames {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        memset(CVPixelBufferGetBaseAddress(buffer!), Int32(frame.gray), CVPixelBufferGetDataSize(buffer!))
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        adaptor.append(buffer!, withPresentationTime: CMTime(seconds: origin + frame.time, preferredTimescale: 600))
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(seconds: origin + end, preferredTimescale: 600))
    await writer.finishWriting()
}

func frame(_ url: URL, at seconds: Double) async throws -> CGImage {
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    return try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
}

func isRed(_ p: (r: UInt8, g: UInt8, b: UInt8)) -> Bool { p.r > 150 && p.g < 100 && p.b < 100 }

let source = tmp.appendingPathComponent("raw.mov")
try await makeRecording(source, width: 128, height: 96, frames: [(0, 200), (0.5, 120)], end: 1.0)
let arrowItems = [TimedAnnotation(annotation: .arrow(from: CGPoint(x: 5, y: 24), to: CGPoint(x: 55, y: 24)),
                                  start: 0.75, end: 1.0)]
let videoPoints = CGSize(width: 64, height: 48)                      // recorded at 2x

let mp4 = tmp.appendingPathComponent("out.mp4")
try await VideoExporter.export(source: source, to: mp4, format: .mp4, pointSize: videoPoints, items: arrowItems) { _ in }
let mp4Asset = AVURLAsset(url: mp4)
let mp4Duration = try await mp4Asset.load(.duration).seconds
check(abs(mp4Duration - 1.0) < 0.05, "MP4 keeps the recording's length, got \(mp4Duration)")
let mp4Size = try await mp4Asset.loadTracks(withMediaType: .video).first!.load(.naturalSize)
check(mp4Size == CGSize(width: 128, height: 96), "MP4 keeps full pixel size, got \(mp4Size)")
check(!isRed(pixel(try await frame(mp4, at: 0.6), x: 40, yFromBottom: 48)), "MP4: no arrow before its start")
check(isRed(pixel(try await frame(mp4, at: 0.9), x: 40, yFromBottom: 48)), "MP4: arrow burnt in after its start")

let gifURL = tmp.appendingPathComponent("out.gif")
try await VideoExporter.export(source: source, to: gifURL, format: .gif, pointSize: videoPoints, items: arrowItems) { _ in }
if let gifSource = CGImageSourceCreateWithURL(gifURL as CFURL, nil) {
    let count = CGImageSourceGetCount(gifSource)
    check(count == 3, "GIF merges static frames: expected 3, got \(count)")
    if count == 3, let first = CGImageSourceCreateImageAtIndex(gifSource, 0, nil),
       let last = CGImageSourceCreateImageAtIndex(gifSource, 2, nil) {
        check(first.width == 64 && first.height == 48, "GIF saved at 1x, got \(first.width)x\(first.height)")
        check(!isRed(pixel(first, x: 20, yFromBottom: 24)), "GIF: first frame unannotated")
        check(isRed(pixel(last, x: 20, yFromBottom: 24)), "GIF: last frame has the arrow")
        let props = CGImageSourceCopyPropertiesAtIndex(gifSource, 0, nil) as? [CFString: Any]
        let gifDict = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let delay = gifDict?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? 0
        check(abs(delay - 0.5) < 0.02, "GIF: first frame held ~0.5 s, got \(delay)")
    }
} else { check(false, "GIF not readable") }

let mov = tmp.appendingPathComponent("out.mov")
try await VideoExporter.export(source: source, to: mov, format: .mov, pointSize: videoPoints, items: []) { _ in }
check(FileManager.default.fileExists(atPath: mov.path), "MOV written")

print(failures == 0 ? "All tests passed" : "\(failures) test(s) FAILED")
exit(failures == 0 ? 0 : 1)
