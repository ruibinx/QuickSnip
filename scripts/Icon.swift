import AppKit

func render(_ pixelSize: Int, to url: URL) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixelSize, pixelsHigh: pixelSize,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    let scale = CGFloat(pixelSize) / 1024
    g.cgContext.scaleBy(x: scale, y: scale)
    let base = NSBezierPath(roundedRect: CGRect(x: 94, y: 94, width: 836, height: 836),
                            xRadius: 188, yRadius: 188)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 30
    shadow.shadowOffset = CGSize(width: 0, height: -14)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.33)
    shadow.set()
    NSColor.black.setFill()
    base.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(srgbRed: 0.12, green: 0.85, blue: 0.62, alpha: 1),
               ending: NSColor(srgbRed: 0.01, green: 0.46, blue: 0.43, alpha: 1))!.draw(in: base, angle: -65)
    NSColor.white.setStroke()
    let corners = NSBezierPath()
    for (x, y, dx, dy) in [(265, 751, 1, -1), (265, 273, 1, 1), (759, 751, -1, -1)] {
        corners.move(to: CGPoint(x: x, y: y + dy * 146))
        corners.line(to: CGPoint(x: x, y: y + dy * 57))
        corners.curve(to: CGPoint(x: x + dx * 57, y: y), controlPoint1: CGPoint(x: x, y: y + dy * 21),
                      controlPoint2: CGPoint(x: x + dx * 21, y: y))
        corners.line(to: CGPoint(x: x + dx * 146, y: y))
    }
    corners.lineWidth = 63
    corners.lineCapStyle = .round
    corners.stroke()
    let pointer = NSBezierPath()
    pointer.move(to: CGPoint(x: 479, y: 544))
    for p in [(797, 425), (668, 382), (779, 262), (719, 210), (610, 330), (551, 207)] {
        pointer.line(to: CGPoint(x: p.0, y: p.1))
    }
    pointer.close()
    pointer.lineJoinStyle = .round
    pointer.lineWidth = 16
    NSColor.white.set()
    pointer.fill()
    pointer.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try render(size * scale, to: folder.appendingPathComponent(name))
    }
}
