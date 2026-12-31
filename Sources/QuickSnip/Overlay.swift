import AppKit

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class Overlay: NSView, NSTextFieldDelegate {
    private enum Drag {
        case select(CGPoint), move(CGPoint, CGRect), resize(Handle, CGRect), draw
    }

    let canvas: Canvas
    var onSelect: (() -> Void)?
    var onAction: ((Action) -> Void)?
    var hasSelectionElsewhere = false { didSet { needsDisplay = true } }
    private(set) var selection: CGRect?
    private(set) var marks: [Mark] = []
    private var pointer: CGPoint?
    private var drag: Drag?
    private var tool: Tool?
    private var editor: NSTextField?
    private var textOrigin: CGPoint = .zero
    private let palette: [NSColor] = [
        NSColor(srgbRed: 1, green: 0.24, blue: 0.22, alpha: 1),
        .systemOrange, .systemYellow, mint, .systemBlue, .white, .black
    ]
    private var colorIndex = 0
    private var color: NSColor { palette[colorIndex] }
    private var toolbar: Toolbar? {
        guard drag == nil, let selection else { return nil }
        return Toolbar(selection: selection, bounds: bounds)
    }

    init(canvas: Canvas) {
        self.canvas = canvas
        super.init(frame: canvas.bounds)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseMoved,
            .mouseEnteredAndExited, .cursorUpdate, .enabledDuringMouseDrag], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isOpaque: Bool { true }

    func clear() {
        editor?.removeFromSuperview()
        editor = nil
        drag = nil
        tool = nil
        marks.removeAll()
        selection = nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        canvas.background.draw(in: bounds, from: .zero, operation: .copy, fraction: 1,
                               respectFlipped: true, hints: nil)
        let mask = NSBezierPath(rect: bounds)
        if let selection { mask.appendRect(selection) }
        mask.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.42).setFill()
        mask.fill()
        guard let box = selection else {
            if !hasSelectionElsewhere {
                let help = CGRect(x: bounds.midX - 119, y: bounds.maxY - 86, width: 238, height: 36)
                pill(help, radius: 18, shadow: true)
                label("拖动鼠标框选区域     ·     Esc 取消", in: help, font: .systemFont(ofSize: 13, weight: .medium))
            }
            if let pointer { loupe(at: pointer) }
            return
        }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: box).addClip()
        for mark in marks { mark.draw(on: canvas) }
        NSGraphicsContext.restoreGraphicsState()

        mint.setStroke()
        let outline = NSBezierPath(rect: box.insetBy(dx: -0.5, dy: -0.5))
        outline.lineWidth = 1.5
        outline.stroke()
        if drag == nil {
            for handle in Handle.allCases {
                let p = handle.point(in: box)
                let knob = NSBezierPath(ovalIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7))
                mint.setFill(); knob.fill()
                NSColor.white.setStroke(); knob.stroke()
            }
        }
        let pixels = canvas.crop(for: box)
        let text = "\(Int(pixels.width)) × \(Int(pixels.height))"
        let w = CGFloat(8 * text.count + 20)
        var tag = CGRect(x: min(max(5, box.minX), bounds.width - w - 5),
                         y: box.minY >= 35 ? box.minY - 32 : box.minY + 9, width: w, height: 24)
        if let toolbar, tag.intersects(toolbar.frame) {
            tag.origin.y = toolbar.frame.minY >= 32 ? toolbar.frame.minY - 30 : box.minY + 9
        }
        pill(tag, radius: 5)
        label(text, in: tag, font: .monospacedDigitSystemFont(ofSize: 12, weight: .medium))
        if let toolbar {
            toolbar.draw(hover: pointer.flatMap { toolbar.action(at: $0) }, tool: tool,
                         color: color, canUndo: !marks.isEmpty || editor != nil, bounds: bounds)
        } else if let pointer {
            switch drag {
            case .select, .resize: loupe(at: pointer)
            default: break
            }
        }
    }

    private func loupe(at point: CGPoint) {
        let x = point.x + 130 > bounds.width ? point.x - 124 : point.x + 22
        let y = point.y + 112 > bounds.height ? point.y - 106 : point.y + 22
        let box = CGRect(x: x, y: y, width: 102, height: 84)
        pill(box, radius: 9, shadow: true)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: box.insetBy(dx: 2, dy: 2), xRadius: 7, yRadius: 7).addClip()
        // NSImage source coordinates start at the lower left.
        let source = CGRect(x: point.x - 8.5, y: bounds.height - point.y - 7, width: 17, height: 14)
        canvas.background.draw(in: box, from: source, operation: .copy, fraction: 1, respectFlipped: true,
                               hints: [.interpolation: NSImageInterpolation.none.rawValue])
        mint.withAlphaComponent(0.9).setFill()
        CGRect(x: box.midX - 0.5, y: box.minY, width: 1, height: box.height).fill()
        CGRect(x: box.minX, y: box.midY - 0.5, width: box.width, height: 1).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func updatePointer(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil).clamped(to: bounds)
        let previous = pointer
        pointer = p
        if selection == nil || drag != nil {
            if let previous { setNeedsDisplay(CGRect(x: previous.x - 132, y: previous.y - 115, width: 264, height: 230)) }
            setNeedsDisplay(CGRect(x: p.x - 132, y: p.y - 115, width: 264, height: 230))
        } else if let toolbar, previous.flatMap({ toolbar.action(at: $0) }) != toolbar.action(at: p) {
            setNeedsDisplay(toolbar.frame.insetBy(dx: -90, dy: -36))
        }
        cursor(at: p).set()
        return p
    }

    private func cursor(at p: CGPoint) -> NSCursor {
        if toolbar?.frame.contains(p) == true { return .pointingHand }
        if let box = selection {
            if let handle = box.handle(at: p) {
                switch handle {
                case .left, .right: return .resizeLeftRight
                case .top, .bottom: return .resizeUpDown
                default: return .crosshair
                }
            }
            if box.contains(p) {
                if tool == .text { return .iBeam }
                if tool == nil { return drag == nil ? .openHand : .closedHand }
            }
        }
        return .crosshair
    }

    override func cursorUpdate(with event: NSEvent) { _ = updatePointer(event) }
    override func mouseEntered(with event: NSEvent) { _ = updatePointer(event) }
    override func mouseMoved(with event: NSEvent) { _ = updatePointer(event) }
    override func mouseExited(with event: NSEvent) { pointer = nil; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        let p = updatePointer(event)
        window?.makeKey()
        finishText()
        window?.makeFirstResponder(self)
        defer { needsDisplay = true }
        if let toolbar, toolbar.frame.contains(p) {
            if let action = toolbar.action(at: p) { perform(action) }
            return
        }
        if let box = selection {
            if let handle = box.handle(at: p) { drag = .resize(handle, box); return }
            if box.contains(p) {
                if let tool {
                    if tool == .text { startText(at: p, in: box); return }
                    marks.append(Mark(tool: tool, color: color, points: [p]))
                    drag = .draw
                } else if event.clickCount >= 2 {
                    perform(.copy)
                } else {
                    drag = .move(p, box)
                }
                return
            }
        }
        clear()
        onSelect?()
        drag = .select(p)
    }

    override func mouseDragged(with event: NSEvent) {
        let p = updatePointer(event)
        switch drag {
        case .select(let start): selection = CGRect(between: start, and: p)
        case .move(let start, let original):
            selection = original.moving(dx: p.x - start.x, dy: p.y - start.y, in: bounds)
        case .resize(let handle, let original):
            selection = original.resizing(handle, to: p, in: bounds)
        case .draw:
            guard let selection, !marks.isEmpty else { return }
            let i = marks.count - 1
            let point = p.clamped(to: selection)
            if marks[i].tool == .pen || marks[i].tool == .mosaic || marks[i].points.count == 1 {
                marks[i].points.append(point)
            } else {
                marks[i].points[1] = point
            }
        case nil: return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard drag != nil else { return }
        mouseDragged(with: event)
        if case .select = drag, let box = selection, box.width < 3 || box.height < 3 {
            clear()
        }
        if case .draw = drag, let mark = marks.last, mark.tool != .pen, mark.tool != .mosaic,
           let first = mark.points.first, let last = mark.points.last, first.distance(to: last) < 1 {
            marks.removeLast()
        }
        drag = nil
        _ = updatePointer(event)
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) { perform(.cancel) }

    func perform(_ action: Action) {
        finishText()
        switch action {
        case .tool(let next): tool = tool == next ? nil : next
        case .color: colorIndex = (colorIndex + 1) % palette.count
        case .undo: _ = marks.popLast()
        case .cancel, .save, .copy, .record: onAction?(action)
        }
        needsDisplay = true
    }

    private func startText(at p: CGPoint, in box: CGRect) {
        let origin = CGPoint(x: max(box.minX, min(p.x, box.maxX - 45)), y: max(box.minY, min(p.y, box.maxY - 27)))
        textOrigin = origin
        let field = NSTextField(frame: CGRect(x: origin.x - 2, y: origin.y, width: box.maxX - origin.x + 2, height: 27))
        field.isBordered = false
        field.backgroundColor = .black.withAlphaComponent(0.22)
        field.focusRingType = .none
        field.font = Canvas.textFont
        field.textColor = color
        field.usesSingleLineMode = true
        field.delegate = self
        addSubview(field)
        editor = field
        window?.makeFirstResponder(field)
    }

    func finishText(cancel: Bool = false) {
        guard let field = editor else { return }
        editor = nil
        let value = field.currentEditor()?.string ?? field.stringValue
        field.delegate = nil
        field.removeFromSuperview()
        if !cancel && !value.isEmpty {
            marks.append(Mark(tool: .text, color: color, points: [textOrigin], text: value))
        }
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) { finishText(cancel: true); return true }
        if selector == #selector(NSResponder.insertNewline(_:)) { finishText(); return true }
        return false
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "r" where editor == nil:
                if #available(macOS 15, *), drag == nil, selection != nil { perform(.record) }
                return true
            case "s": perform(.save); return true
            case "c" where editor == nil: perform(.copy); return true
            case "z" where editor == nil: perform(.undo); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if performKeyEquivalent(with: event) { return }
        switch event.keyCode {
        case 53: perform(.cancel)
        case 36, 76: perform(.copy)
        case 51, 117: perform(.undo)
        case 123...126:
            guard let box = selection, drag == nil else { return }
            let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            let dx: CGFloat = event.keyCode == 123 ? -step : event.keyCode == 124 ? step : 0
            let dy: CGFloat = event.keyCode == 126 ? -step : event.keyCode == 125 ? step : 0
            selection = box.moving(dx: dx, dy: dy, in: bounds)
            needsDisplay = true
        default: break
        }
    }
}
