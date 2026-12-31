import Foundation

enum Handle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    var leftEdge: Bool { self == .topLeft || self == .bottomLeft || self == .left }
    var rightEdge: Bool { self == .topRight || self == .bottomRight || self == .right }
    var topEdge: Bool { self == .topLeft || self == .topRight || self == .top }
    var bottomEdge: Bool { self == .bottomLeft || self == .bottomRight || self == .bottom }

    func point(in rect: CGRect) -> CGPoint {
        CGPoint(x: leftEdge ? rect.minX : rightEdge ? rect.maxX : rect.midX,
                y: topEdge ? rect.minY : bottomEdge ? rect.maxY : rect.midY)
    }
}

extension CGPoint {
    func clamped(to box: CGRect) -> CGPoint {
        CGPoint(x: min(max(x, box.minX), box.maxX), y: min(max(y, box.minY), box.maxY))
    }

    func offset(dx: CGFloat, dy: CGFloat) -> CGPoint {
        CGPoint(x: x + dx, y: y + dy)
    }

    func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
}

// Both the overlay and CGImage crops use a top-left origin. Round edges independently
// so neighboring selections meet at exactly the same backing pixel.
extension CGRect {
    init(between a: CGPoint, and b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y),
                  width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    func pixelRect(view: CGSize, pixels: CGSize) -> CGRect {
        let sx = pixels.width / view.width
        let sy = pixels.height / view.height
        return CGRect(between: CGPoint(x: (minX * sx).rounded(), y: (minY * sy).rounded()),
                      and: CGPoint(x: (maxX * sx).rounded(), y: (maxY * sy).rounded()))
            .intersection(CGRect(origin: .zero, size: pixels))
    }

    func handle(at p: CGPoint) -> Handle? {
        let nearest = Handle.allCases.min { $0.point(in: self).distance(to: p) < $1.point(in: self).distance(to: p) }
        if let nearest, nearest.point(in: self).distance(to: p) <= 7 { return nearest }
        guard insetBy(dx: -4, dy: -4).contains(p) else { return nil }
        if abs(p.x - minX) < 4 { return .left }
        if abs(p.x - maxX) < 4 { return .right }
        if abs(p.y - minY) < 4 { return .top }
        if abs(p.y - maxY) < 4 { return .bottom }
        return nil
    }

    func moving(dx: CGFloat, dy: CGFloat, in box: CGRect) -> CGRect {
        offsetBy(dx: min(box.maxX - maxX, max(box.minX - minX, dx)),
                 dy: min(box.maxY - maxY, max(box.minY - minY, dy)))
    }

    func resizing(_ handle: Handle, to p: CGPoint, in box: CGRect) -> CGRect {
        let p = p.clamped(to: box)
        let w = min(3, width), h = min(3, height)
        return CGRect(between: CGPoint(x: handle.leftEdge ? min(p.x, maxX - w) : minX,
                                       y: handle.topEdge ? min(p.y, maxY - h) : minY),
                      and: CGPoint(x: handle.rightEdge ? max(p.x, minX + w) : maxX,
                                   y: handle.bottomEdge ? max(p.y, minY + h) : maxY))
    }
}
