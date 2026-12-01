import CoreGraphics
import Foundation

/// Pure geometry helpers (unit-tested in Tests/main.swift).
enum Geometry {
    static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// AppKit global rect (bottom-left origin) -> display-local rect with a
    /// top-left origin, which is what ScreenCaptureKit's `sourceRect` expects.
    static func displayLocalTopLeft(_ global: CGRect, screenFrame: CGRect) -> CGRect {
        CGRect(x: global.minX - screenFrame.minX,
               y: screenFrame.maxY - global.maxY,
               width: global.width,
               height: global.height)
    }

    /// Zoom (<= 1) that fits `content` inside `bounds`.
    static func fitZoom(content: CGSize, into bounds: CGSize) -> CGFloat {
        guard content.width > 0, content.height > 0, bounds.width > 0, bounds.height > 0 else { return 1 }
        return min(1, bounds.width / content.width, bounds.height / content.height)
    }

    /// Outline of a fat, tapered arrow from `from` to `to`. Short arrows get a
    /// proportionally smaller head. Returns nil for degenerate arrows.
    static func arrowPolygon(from: CGPoint, to: CGPoint,
                             shaftWidth: CGFloat, headLength: CGFloat, headWidth: CGFloat) -> [CGPoint]? {
        let dx = to.x - from.x, dy = to.y - from.y
        let length = hypot(dx, dy)
        guard length >= 1, headLength > 0 else { return nil }
        let ux = dx / length, uy = dy / length          // unit direction
        let nx = -uy, ny = ux                           // unit normal

        let k = min(1, length * 0.6 / headLength)
        let hl = headLength * k
        let hw = headWidth * k
        let sw = shaftWidth * max(k, 0.5)
        let tw = sw * 0.35                              // tapered tail

        let base = CGPoint(x: to.x - ux * hl, y: to.y - uy * hl)
        func offset(_ p: CGPoint, _ w: CGFloat) -> CGPoint {
            CGPoint(x: p.x + nx * w / 2, y: p.y + ny * w / 2)
        }
        return [offset(from, tw), offset(base, sw), offset(base, hw), to,
                offset(base, -hw), offset(base, -sw), offset(from, -tw)]
    }
}

extension Geometry {
    static func boundingBox(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
            $0.union(CGRect(origin: $1, size: .zero))
        }
    }

    /// Pixel size for a video of `points` at `scale`: scaled down to fit
    /// `maxDimension` on the longest side, then rounded down to even numbers
    /// (H.264 needs even dimensions).
    static func evenPixelSize(points: CGSize, scale: CGFloat, maxDimension: CGFloat) -> CGSize {
        let width = points.width * scale, height = points.height * scale
        guard width > 0, height > 0 else { return CGSize(width: 2, height: 2) }
        let k = min(1, maxDimension / max(width, height))
        func even(_ v: CGFloat) -> CGFloat { max(2, (v * k / 2).rounded(.down) * 2) }
        return CGSize(width: even(width), height: even(height))
    }

    /// Timeline mapping between a track rect's x and a time in [0, duration].
    static func timelineTime(x: CGFloat, track: CGRect, duration: Double) -> Double {
        guard track.width > 0, duration > 0 else { return 0 }
        let fraction = min(max((x - track.minX) / track.width, 0), 1)
        return Double(fraction) * duration
    }

    static func timelineX(time: Double, track: CGRect, duration: Double) -> CGFloat {
        guard duration > 0 else { return track.minX }
        return track.minX + track.width * CGFloat(min(max(time / duration, 0), 1))
    }

    /// Keeps a span inside [0, duration] and at least `minLength` long.
    static func clampSpan(start: Double, end: Double, duration: Double, minLength: Double) -> (start: Double, end: Double) {
        let length = min(minLength, duration)
        let s = min(max(start, 0), max(duration - length, 0))
        let e = min(max(end, s + length), duration)
        return (s, e)
    }
}
