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

    /// Base image + annotations at the image's full pixel resolution.
    static func compose(base: CGImage, pointSize: CGSize, annotations: [Annotation]) -> CGImage? {
        guard pointSize.width > 0, pointSize.height > 0 else { return nil }
        let space = base.colorSpace.flatMap { $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: base.width, height: base.height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
        ctx.scaleBy(x: CGFloat(base.width) / pointSize.width, y: CGFloat(base.height) / pointSize.height)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        annotations.forEach(draw)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    // MARK: - Private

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
