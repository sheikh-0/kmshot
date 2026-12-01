import AppKit
import AVFoundation

/// Filmstrip + playhead (click or drag to seek) above one bar per
/// annotation. Drag a bar's edges to change when it shows; drag its middle
/// to move it. Clicking a bar selects that annotation.
final class TimelineView: NSView {
    var playhead: Double = 0 { didSet { if playhead != oldValue { needsDisplay = true } } }
    var spans: [(start: Double, end: Double)] = [] {
        didSet {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }
    var selected: Int? { didSet { needsDisplay = true } }
    var onSeek: ((Double) -> Void)?
    var onSelect: ((Int?) -> Void)?
    var onSpanChange: ((Int, Double, Double) -> Void)?

    private let duration: Double
    private var thumbnails: [CGImage?] = []
    private var generator: AVAssetImageGenerator?
    private var drag: Drag?

    private enum Drag {
        case scrub
        case start(Int)
        case end(Int)
        case move(Int, grab: Double, length: Double)

        var index: Int? {
            switch self {
            case .scrub: return nil
            case let .start(i), let .end(i), let .move(i, _, _): return i
            }
        }
    }

    private enum Part { case start, end, body }

    private static let edgeGrab: CGFloat = 5
    private static let barGap: CGFloat = 2
    private static let minBarHeight: CGFloat = 3
    private static let maxBarHeight: CGFloat = 8

    init(frame: CGRect, duration: Double) {
        self.duration = duration
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var track: CGRect {
        CGRect(x: Config.timelineInset, y: Config.timelineGap,
               width: bounds.width - 2 * Config.timelineInset, height: Config.filmstripHeight)
    }

    private var lanes: CGRect {
        CGRect(x: track.minX, y: track.maxY + Config.timelineGap, width: track.width, height: Config.laneAreaHeight)
    }

    // MARK: - Thumbnails

    func loadThumbnails(asset: AVAsset, aspect: CGFloat) {
        let tileWidth = max(Config.filmstripHeight * aspect, 8)
        let count = max(1, Int((track.width / tileWidth).rounded(.up)))
        thumbnails = Array(repeating: nil, count: count)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: tileWidth * 2, height: Config.filmstripHeight * 2)
        let duration = self.duration
        let times = (0..<count).map {
            NSValue(time: CMTime(seconds: duration * (Double($0) + 0.5) / Double(count), preferredTimescale: 600))
        }
        generator.generateCGImagesAsynchronously(forTimes: times) { [weak self] requested, image, _, _, _ in
            guard let image, duration > 0 else { return }
            let index = min(count - 1, Int(requested.seconds / duration * Double(count)))
            Task { @MainActor in
                guard let self, self.thumbnails.indices.contains(index) else { return }
                self.thumbnails[index] = image
                self.needsDisplay = true
            }
        }
        self.generator = generator
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        drawFilmstrip()
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: lanes, xRadius: 4, yRadius: 4).fill()
        for index in spans.indices { drawBar(index) }
        drawPlayhead()
    }

    private func drawFilmstrip() {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: track, xRadius: 4, yRadius: 4).addClip()
        NSColor.black.setFill()
        track.fill()
        let tileWidth = track.width / CGFloat(max(thumbnails.count, 1))
        for (i, image) in thumbnails.enumerated() {
            guard let image else { continue }
            let tile = CGRect(x: track.minX + CGFloat(i) * tileWidth, y: track.minY, width: tileWidth, height: track.height)
            NSImage(cgImage: image, size: .zero).draw(in: tile, from: .zero, operation: .sourceOver,
                                                      fraction: 1, respectFlipped: true, hints: nil)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawBar(_ index: Int) {
        let rect = barRect(index)
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        (index == selected ? Config.annotationColor : Config.annotationColor.withAlphaComponent(0.6)).setFill()
        path.fill()
        if index == selected {
            NSColor.labelColor.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }
    }

    private func drawPlayhead() {
        let x = Geometry.timelineX(time: playhead, track: track, duration: duration).rounded() + 0.5
        let line = NSBezierPath()
        line.move(to: CGPoint(x: x, y: track.minY - 3))
        line.line(to: CGPoint(x: x, y: lanes.maxY + 2))
        line.lineWidth = 3
        NSColor.black.withAlphaComponent(0.5).setStroke()
        line.stroke()
        line.lineWidth = 1.5
        NSColor.white.setStroke()
        line.stroke()
        let knob = CGRect(x: x - 5, y: track.minY - 5, width: 10, height: 6)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: knob, xRadius: 2, yRadius: 2).fill()
    }

    private func barRect(_ index: Int) -> CGRect {
        let rows = max(1, min(spans.count, Int((lanes.height + Self.barGap) / (Self.minBarHeight + Self.barGap))))
        let height = min(Self.maxBarHeight, (lanes.height - CGFloat(rows - 1) * Self.barGap) / CGFloat(rows))
        let x0 = Geometry.timelineX(time: spans[index].start, track: track, duration: duration)
        let x1 = Geometry.timelineX(time: spans[index].end, track: track, duration: duration)
        let row = CGFloat(index % rows)
        return CGRect(x: x0, y: lanes.minY + 3 + row * (height + Self.barGap), width: max(x1 - x0, 4), height: height)
    }

    override func resetCursorRects() {
        for index in spans.indices {
            let bar = barRect(index).insetBy(dx: 0, dy: -2)
            for x in [bar.minX, bar.maxX] {
                addCursorRect(CGRect(x: x - Self.edgeGrab, y: bar.minY, width: 2 * Self.edgeGrab, height: bar.height),
                              cursor: .resizeLeftRight)
            }
        }
    }

    // MARK: - Mouse

    private func time(at point: CGPoint) -> Double {
        Geometry.timelineTime(x: point.x, track: track, duration: duration)
    }

    private func hitBar(_ point: CGPoint) -> (Int, Part)? {
        for index in spans.indices.reversed() {
            let bar = barRect(index).insetBy(dx: -Self.edgeGrab, dy: -2)
            guard bar.contains(point) else { continue }
            if abs(point.x - (bar.minX + Self.edgeGrab)) <= Self.edgeGrab { return (index, .start) }
            if abs(point.x - (bar.maxX - Self.edgeGrab)) <= Self.edgeGrab { return (index, .end) }
            return (index, .body)
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let (index, part) = hitBar(p) else {
            if lanes.contains(p) {
                selected = nil
                onSelect?(nil)
            }
            drag = .scrub
            onSeek?(time(at: p))
            return
        }
        selected = index
        onSelect?(index)
        let span = spans[index]
        switch part {
        case .start: drag = .start(index); onSeek?(span.start)
        case .end: drag = .end(index); onSeek?(span.end)
        case .body:
            drag = .move(index, grab: time(at: p) - span.start, length: span.end - span.start)
            if playhead < span.start || playhead > span.end { onSeek?(span.start) }   // show it on the canvas
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let t = time(at: convert(event.locationInWindow, from: nil))
        let minimum = Config.minAnnotationSpan
        if let index = drag?.index, !spans.indices.contains(index) {
            drag = nil                                       // item deleted mid-drag
            return
        }
        switch drag {
        case .scrub:
            onSeek?(t)
        case let .start(i):
            let span = Geometry.clampSpan(start: min(t, spans[i].end - minimum), end: spans[i].end,
                                          duration: duration, minLength: minimum)
            onSpanChange?(i, span.start, span.end)
            onSeek?(span.start)
        case let .end(i):
            let span = Geometry.clampSpan(start: spans[i].start, end: max(t, spans[i].start + minimum),
                                          duration: duration, minLength: minimum)
            onSpanChange?(i, span.start, span.end)
            onSeek?(span.end)
        case let .move(i, grab, length):
            let start = min(max(t - grab, 0), max(duration - length, 0))
            onSpanChange?(i, start, start + length)
            onSeek?(start)
        case nil:
            break
        }
    }

    override func mouseUp(with event: NSEvent) { drag = nil }
}
