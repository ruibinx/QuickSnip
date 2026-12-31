import AppKit
import ImageIO
import UniformTypeIdentifiers

enum Tool: String, CaseIterable {
    case rectangle = "矩形", ellipse = "椭圆", arrow = "箭头", pen = "画笔", mosaic = "马赛克", text = "文字"

    var symbol: String {
        switch self {
        case .rectangle: return "rectangle"
        case .ellipse: return "oval"
        case .arrow: return "arrow.up.right"
        case .pen: return "pencil.tip"
        case .mosaic: return "square.grid.3x3.fill"
        case .text: return "textformat"
        }
    }
}

struct Mark {
    let tool: Tool
    let color: NSColor
    var points: [CGPoint]
    var text = ""

    func draw(on canvas: Canvas) {
        guard let a = points.first, let b = points.last else { return }
        let box = CGRect(between: a, and: b)
        color.set()
        let path: NSBezierPath
        switch tool {
        case .rectangle:
            path = NSBezierPath(rect: box)
        case .ellipse:
            path = NSBezierPath(ovalIn: box)
        case .arrow:
            let angle = atan2(b.y - a.y, b.x - a.x)
            let length = min(14, a.distance(to: b) * 0.45)
            path = NSBezierPath()
            path.move(to: a)
            path.line(to: b)
            for t in [angle - 0.48, angle + 0.48] {
                path.move(to: b)
                path.line(to: b.offset(dx: -length * cos(t), dy: -length * sin(t)))
            }
        case .pen, .mosaic:
            path = NSBezierPath()
            path.move(to: a)
            if points.count == 1 { path.line(to: a.offset(dx: 0.1, dy: 0)) }
            for p in points.dropFirst() { path.line(to: p) }
            if tool == .mosaic, let context = NSGraphicsContext.current?.cgContext {
                context.saveGState()
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.setLineWidth(24)
                context.addPath(path.cgPath)
                context.replacePathWithStrokedPath()
                context.clip()
                canvas.drawMosaic()
                context.restoreGState()
                return
            }
        case .text:
            (text as NSString).draw(at: a, withAttributes: [.font: Canvas.textFont, .foregroundColor: color])
            return
        }
        path.lineWidth = 3
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }
}

final class Canvas {
    static let textFont = NSFont.systemFont(ofSize: 20, weight: .medium)
    let image: CGImage
    let size: CGSize
    let background: NSImage
    var bounds: CGRect { CGRect(origin: .zero, size: size) }

    init(image: CGImage, size: CGSize) {
        self.image = image
        self.size = size
        background = NSImage(cgImage: image, size: size)
    }

    func crop(for selection: CGRect) -> CGRect {
        selection.pixelRect(view: size, pixels: CGSize(width: image.width, height: image.height))
    }

    private lazy var mosaic: NSImage? = {
        let w = max(1, Int(size.width / 9)), h = max(1, Int(size.height / 9))
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let pixels = context.makeImage() else { return nil }
        return NSImage(cgImage: pixels, size: size)
    }()

    func drawMosaic() {
        mosaic?.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true,
                     hints: [.interpolation: NSImageInterpolation.none.rawValue])
    }

    func render(selection: CGRect, marks: [Mark]) -> CGImage? {
        let crop = crop(for: selection)
        guard !crop.isEmpty, let raw = image.cropping(to: crop) else { return nil }
        if marks.isEmpty { return raw }
        guard let bitmap = CGContext(data: nil, width: raw.width, height: raw.height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        bitmap.draw(raw, in: CGRect(origin: .zero, size: crop.size))
        bitmap.translateBy(x: -crop.minX, y: crop.maxY)
        bitmap.scaleBy(x: CGFloat(image.width) / size.width, y: -CGFloat(image.height) / size.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap, flipped: true)
        for mark in marks { mark.draw(on: self) }
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.makeImage()
    }
}

extension CGImage {
    func png() -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, self, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
