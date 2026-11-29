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
