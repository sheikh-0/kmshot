import AppKit

/// One annotation, in image point coordinates (bottom-left origin).
enum Annotation: Equatable {
    case arrow(from: CGPoint, to: CGPoint)
    case stroke([CGPoint])
    case text(String, origin: CGPoint)

    var isMeaningful: Bool {
        switch self {
        case let .arrow(from, to):
            return hypot(to.x - from.x, to.y - from.y) >= Config.minArrowLength
        case let .stroke(points):
            return points.count >= 2
        case let .text(string, _):
            return !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

/// An annotation shown during [start, end] seconds of a recording. Screenshot
/// annotations use 0...infinity.
struct TimedAnnotation: Equatable {
    var annotation: Annotation
    var start: Double
    var end: Double

    /// Small tolerance so an annotation drawn on a frame shows on that frame
    /// despite float rounding between player and file timestamps.
    static let tolerance = 0.002

    func isVisible(at time: Double) -> Bool {
        time >= start - Self.tolerance && time <= end + Self.tolerance
    }

    static func visibleIndices(_ items: [TimedAnnotation], at time: Double) -> [Int] {
        items.indices.filter { items[$0].isVisible(at: time) }
    }
}

enum AnnotationRenderer {
    static let font = NSFont.systemFont(ofSize: Config.fontSize, weight: .heavy)

    static var textAttributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: Config.annotationColor]
    }

    /// Stroke-only pass drawn underneath the fill, so overlapping glyph
    /// contours don't leave seams inside letters.
    private static var textOutlineAttributes: [NSAttributedString.Key: Any] {
        [.font: font, .strokeColor: Config.outlineColor, .strokeWidth: Config.textOutlineWidth]
    }

    /// Draws into the current NSGraphicsContext.
    static func draw(_ annotation: Annotation) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        dropShadow.set()
        switch annotation {
        case let .arrow(from, to): drawArrow(from: from, to: to)
        case let .stroke(points): drawStroke(points)
        case let .text(string, origin):
            NSAttributedString(string: string, attributes: textOutlineAttributes).draw(at: origin)
            NSShadow().set()
            NSAttributedString(string: string, attributes: textAttributes).draw(at: origin)
        }
    }

    /// Approximate area an annotation covers, in image points.
    static func bounds(of annotation: Annotation) -> CGRect {
        switch annotation {
        case let .arrow(from, to):
            let points = Geometry.arrowPolygon(from: from, to: to, shaftWidth: Config.arrowShaftWidth,
                                               headLength: Config.arrowHeadLength,
                                               headWidth: Config.arrowHeadWidth) ?? [from, to]
            return Geometry.boundingBox(points)
        case let .stroke(points):
            return Geometry.boundingBox(points).insetBy(dx: -Config.penWidth, dy: -Config.penWidth)
        case let .text(string, origin):
            return CGRect(origin: origin, size: NSAttributedString(string: string, attributes: textAttributes).size())
        }
    }

    /// Base image + annotations at the image's full pixel resolution.
    static func compose(base: CGImage, pointSize: CGSize, annotations: [Annotation]) -> CGImage? {
        let space = base.colorSpace.flatMap { $0.supportsOutput ? $0 : nil }
        return render(width: base.width, height: base.height, pointSize: pointSize, space: space,
                      background: base, annotations: annotations)
    }

    /// Annotations alone on a transparent canvas of `pixelSize`, for drawing over video frames.
    static func overlay(pixelSize: CGSize, pointSize: CGSize, annotations: [Annotation]) -> CGImage? {
        render(width: Int(pixelSize.width), height: Int(pixelSize.height), pointSize: pointSize,
               space: nil, background: nil, annotations: annotations)
    }

    // MARK: - Private

    private static func render(width: Int, height: Int, pointSize: CGSize, space: CGColorSpace?,
                               background: CGImage?, annotations: [Annotation]) -> CGImage? {
        guard pointSize.width > 0, pointSize.height > 0, width > 0, height > 0 else { return nil }
        let space = space ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if let background { ctx.draw(background, in: CGRect(x: 0, y: 0, width: width, height: height)) }
        ctx.scaleBy(x: CGFloat(width) / pointSize.width, y: CGFloat(height) / pointSize.height)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        annotations.forEach(draw)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    private static var dropShadow: NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 3
        return shadow
    }

    private static func drawArrow(from: CGPoint, to: CGPoint) {
        guard let points = Geometry.arrowPolygon(from: from, to: to,
                                                 shaftWidth: Config.arrowShaftWidth,
                                                 headLength: Config.arrowHeadLength,
                                                 headWidth: Config.arrowHeadWidth) else { return }
        let path = NSBezierPath()
        path.move(to: points[0])
        points.dropFirst().forEach { path.line(to: $0) }
        path.close()
        path.lineJoinStyle = .round
        path.lineWidth = Config.outlineWidth
        Config.annotationColor.setFill()
        path.fill()
        NSShadow().set()                                  // no shadow on the outline
        Config.outlineColor.setStroke()
        path.stroke()
    }

    private static func drawStroke(_ points: [CGPoint]) {
        guard let first = points.first else { return }
        let path = NSBezierPath()
        path.move(to: first)
        points.dropFirst().forEach { path.line(to: $0) }
        path.lineWidth = Config.penWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        Config.annotationColor.setStroke()
        path.stroke()
    }
}
