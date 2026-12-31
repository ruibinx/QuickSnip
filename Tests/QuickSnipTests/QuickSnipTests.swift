import AppKit
import Testing
@testable import QuickSnip

@Test func selectionGeometry() {
    let box = CGRect(between: CGPoint(x: 45, y: 60), and: CGPoint(x: 4, y: 9))
    let screen = CGRect(x: 0, y: 0, width: 100, height: 100)
    #expect(box == CGRect(x: 4, y: 9, width: 41, height: 51))
    #expect(box.moving(dx: -25, dy: 80, in: screen) == CGRect(x: 0, y: 49, width: 41, height: 51))
    for handle in Handle.allCases {
        #expect(box.handle(at: handle.point(in: box)) == handle)
        for target in [CGPoint(x: -100, y: 130), CGPoint(x: 140, y: -30)] {
            let next = box.resizing(handle, to: target, in: screen)
            #expect(screen.contains(next))
            #expect(next.width >= 3 && next.height >= 3)
        }
    }
    let fractional = CGRect(x: 2.5, y: 0.5, width: 4.5, height: 7)
    #expect(fractional.pixelRect(view: screen.size, pixels: CGSize(width: 200, height: 200)) ==
            CGRect(x: 5, y: 1, width: 9, height: 14))
}

@MainActor
private func sample(width: Int = 160, height: Int = 120) -> CGImage {
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(red: 0.04, green: 0.32, blue: 0.68, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: width, height: height))
    c.setFillColor(red: 0.92, green: 0.83, blue: 0.59, alpha: 1)
    c.fill(CGRect(x: 0, y: height / 2, width: width, height: height / 2))
    return c.makeImage()!
}

@MainActor
@Test func cropAndExport() throws {
    _ = NSApplication.shared
    let canvas = Canvas(image: sample(), size: CGSize(width: 80, height: 60))
    let box = CGRect(x: 10, y: 20, width: 50, height: 30)
    let raw = try #require(canvas.render(selection: box, marks: []))
    #expect(raw.width == 100 && raw.height == 60)
    let rep = NSBitmapImageRep(cgImage: raw)
    #expect(rep.colorAt(x: 5, y: 1)!.redComponent > 0.8)
    #expect(rep.colorAt(x: 5, y: 21)!.blueComponent > 0.6)
    let stroke = Mark(tool: .pen, color: .red, points: [CGPoint(x: 15, y: 26), CGPoint(x: 45, y: 26)])
    let image = try #require(canvas.render(selection: box, marks: [stroke]))
    let marked = NSBitmapImageRep(cgImage: image)
    #expect(marked.colorAt(x: 30, y: 12)!.greenComponent < 0.1)
    #expect(marked.colorAt(x: 30, y: 1)!.greenComponent > 0.7)
    #expect(marked.colorAt(x: 30, y: 55)!.blueComponent > 0.6)
    let png = try #require(image.png())
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: file) }
    try png.write(to: file, options: .atomic)
    let saved = try #require(NSBitmapImageRep(data: Data(contentsOf: file)))
    #expect(saved.pixelsWide == 100 && saved.pixelsHigh == 60)
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    #expect(CaptureSession.copy(png, to: pasteboard))
    #expect(pasteboard.data(forType: .png) == png)
    #expect(pasteboard.data(forType: .tiff) != nil)
    #expect(NSImage(pasteboard: pasteboard) != nil)
}

@MainActor
@Test func interactions() throws {
    _ = NSApplication.shared
    let frame = CGRect(x: 0, y: 0, width: 800, height: 520)
    let window = OverlayPanel(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    let overlay = Overlay(canvas: Canvas(image: sample(width: 1600, height: 1040), size: frame.size))
    window.contentView = overlay
    window.makeFirstResponder(overlay)
    var result: Action?
    overlay.onAction = { result = $0 }
    func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, clicks: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: frame.height - y), modifierFlags: [],
                           timestamp: 0, windowNumber: window.windowNumber, context: nil,
                           eventNumber: 0, clickCount: clicks, pressure: 1)!
    }
    func drag(_ x: CGFloat, _ y: CGFloat, _ endX: CGFloat, _ endY: CGFloat) {
        overlay.mouseDown(with: event(.leftMouseDown, x, y))
        overlay.mouseDragged(with: event(.leftMouseDragged, endX, endY))
        overlay.mouseUp(with: event(.leftMouseUp, endX, endY))
    }
    drag(620, 370, 150, 120)
    #expect(overlay.selection == CGRect(x: 150, y: 120, width: 470, height: 250))
    drag(220, 170, 240, 190)
    drag(640, 390, 660, 400)
    let box = try #require(overlay.selection)
    #expect(box == CGRect(x: 170, y: 140, width: 490, height: 260))
    let toolbar = Toolbar(selection: box, bounds: frame)
    #expect(!box.intersects(toolbar.frame))
    func click(_ action: Action) throws {
        let rect = try #require(toolbar.items.first { $0.0 == action }?.1)
        overlay.mouseDown(with: event(.leftMouseDown, rect.midX, rect.midY))
        overlay.mouseUp(with: event(.leftMouseUp, rect.midX, rect.midY))
    }
    try click(.tool(.arrow))
    drag(215, 328, 440, 185)
    #expect(overlay.marks.count == 1)
    #expect(overlay.marks.first?.tool == .arrow)
    if let output = ProcessInfo.processInfo.environment["QUICKSNIP_TEST_IMAGE"] {
        let rep = try #require(overlay.bitmapImageRepForCachingDisplay(in: frame))
        overlay.cacheDisplay(in: frame, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
    }
    try click(.undo)
    #expect(overlay.marks.isEmpty)
    try click(.tool(.arrow))
    overlay.mouseDown(with: event(.leftMouseDown, 230, 240, clicks: 2))
    #expect(result == .copy)
    if #available(macOS 15, *) {
        try click(.record)
        #expect(result == .record)
    }
    try click(.save)
    #expect(result == .save)
    overlay.rightMouseDown(with: event(.rightMouseDown, 200, 250))
    #expect(result == .cancel)
}

@MainActor
@Test func keyboardAndPermissionPanel() throws {
    _ = NSApplication.shared
    func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text,
                         isARepeat: false, keyCode: code)!
    }
    #expect(Shortcut(event: key(0, "a", [.control, .command])) == .standard)
    #expect(Shortcut(event: key(0, "a", [])) == nil)
    #expect(Shortcut.standard.label == "⌃⌘A")
    let view = Overlay(canvas: Canvas(image: sample(), size: CGSize(width: 800, height: 600)))
    var action: Action?
    view.onAction = { action = $0 }
    view.keyDown(with: key(36, "\r", []))
    #expect(action == .copy)
    #expect(view.performKeyEquivalent(with: key(1, "s", [.command])))
    #expect(action == .save)
    #expect(view.performKeyEquivalent(with: key(8, "c", [.command])))
    #expect(action == .copy)
    view.keyDown(with: key(53, "", []))
    #expect(action == .cancel)
    if let output = ProcessInfo.processInfo.environment["QUICKSNIP_TEST_SETTINGS"] {
        let shortcut = GlobalShortcut()
        _ = shortcut.register(.standard)
        if let icon = NSImage(contentsOfFile: ".build/AppIcon.iconset/icon_128x128.png") {
            NSApp.applicationIconImage = icon
        }
        let preferences = Preferences(shortcut: shortcut)
        let root = try #require(preferences.window.contentView)
        let rep = try #require(root.bitmapImageRepForCachingDisplay(in: root.bounds))
        root.cacheDisplay(in: root.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
    }
}
