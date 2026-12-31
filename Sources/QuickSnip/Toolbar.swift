import AppKit

let mint = NSColor(srgbRed: 0.20, green: 0.91, blue: 0.66, alpha: 1)
let ink = NSColor(srgbRed: 0.10, green: 0.12, blue: 0.15, alpha: 0.97)

func pill(_ rect: CGRect, color: NSColor = ink, radius: CGFloat = 8, shadow: Bool = false) {
    NSGraphicsContext.saveGraphicsState()
    if shadow {
        let shade = NSShadow()
        shade.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shade.shadowOffset = CGSize(width: 0, height: -2)
        shade.shadowBlurRadius = 9
        shade.set()
    }
    color.setFill()
    let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
}

func label(_ text: String, in rect: CGRect, font: NSFont = .systemFont(ofSize: 12, weight: .medium),
           color: NSColor = .white) {
    let attrs: [NSAttributedString.Key:Any] = [.font: font, .foregroundColor: color]
    let size = (text as NSString).size(withAttributes: attrs)
    (text as NSString).draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                            withAttributes: attrs)
}

enum Action: Equatable {
    case tool(Tool), color, undo, record, save, cancel, copy

    var info: (String, String) {
        switch self {
        case .tool(let tool): return (tool.symbol, tool.rawValue)
        case .color: return ("", "切换颜色")
        case .undo: return ("arrow.uturn.backward", "撤销  ⌘Z")
        case .record: return ("video.fill", "录制选区  ⌘R")
        case .save: return ("square.and.arrow.down", "保存  ⌘S")
        case .cancel: return ("xmark", "取消  Esc")
        case .copy: return ("checkmark", "复制到剪贴板  ↩")
        }
    }
}

struct Toolbar {
    let frame: CGRect
    let items: [(Action, CGRect)]
    let lines: [CGFloat]

    init(selection: CGRect, bounds: CGRect) {
        var controls: [Action] = [.undo, .save]
        if #available(macOS 15, *) { controls.insert(.record, at: 1) }
        let groups: [[Action]] = [Tool.allCases.map { .tool($0) } + [.color], controls, [.cancel, .copy]]
        let count = CGFloat(groups.flatMap { $0 }.count - 1)
        let step = min(34, floor((bounds.width - 114) / count))
        let width = step * count + 66 + 36
        let height: CGFloat = 42
        let x = max(6, min(bounds.width - width - 6, selection.maxX - width))
        var y = selection.maxY + 10
        if y + height > bounds.height - 6 {
            y = selection.minY - height - 10
            if y < 6 { y = min(bounds.height - height - 6, max(6, selection.maxY - height - 12)) }
        }
        frame = CGRect(x: x, y: y, width: width, height: height)
        var buttons: [(Action, CGRect)] = [], dividers: [CGFloat] = []
        var cursor = x + 6
        for (index, group) in groups.enumerated() {
            if index > 0 { dividers.append(cursor + 6); cursor += 12 }
            for action in group {
                let w: CGFloat = action == .copy ? 66 : step
                buttons.append((action, CGRect(x: cursor, y: y + 5, width: w, height: 32)))
                cursor += w
            }
        }
        items = buttons
        lines = dividers
    }

    func action(at p: CGPoint) -> Action? { items.first { $0.1.contains(p) }?.0 }

    func draw(hover: Action?, tool: Tool?, color: NSColor, canUndo: Bool, bounds: CGRect) {
        pill(frame, radius: 10, shadow: true)
        NSColor.white.withAlphaComponent(0.17).setFill()
        for x in lines { CGRect(x: x, y: frame.minY + 12, width: 1, height: 18).fill() }
        for (action, box) in items {
            let selected = tool.map { Action.tool($0) == action } ?? false
            let enabled = action != .undo || canUndo
            let hot = hover == action && enabled
            if action == .copy {
                pill(box, color: hot ? mint.blended(withFraction: 0.2, of: .white)! : mint, radius: 6)
                label("复制", in: box.offsetBy(dx: 9, dy: 0), font: .systemFont(ofSize: 13, weight: .semibold), color: ink)
            } else if selected || hot {
                pill(box.insetBy(dx: 1, dy: 0), color: selected ? mint.withAlphaComponent(0.18) : .white.withAlphaComponent(0.14), radius: 6)
            }
            if action == .color {
                let dot = NSBezierPath(ovalIn: CGRect(x: box.midX - 7, y: box.midY - 7, width: 14, height: 14))
                color.setFill(); dot.fill()
                NSColor.white.setStroke(); dot.stroke()
            } else {
                let tint: NSColor = action == .copy ? ink : selected ? mint : .white.withAlphaComponent(enabled ? 0.96 : 0.3)
                let config = NSImage.SymbolConfiguration(pointSize: action == .copy ? 13 : 15, weight: .medium)
                    .applying(.init(paletteColors: [tint]))
                if let icon = NSImage(systemSymbolName: action.info.0, accessibilityDescription: action.info.1)?
                    .withSymbolConfiguration(config) {
                    let center = action == .copy ? box.minX + 15 : box.midX
                    icon.draw(in: CGRect(x: center - icon.size.width / 2, y: box.midY - icon.size.height / 2,
                                         width: icon.size.width, height: icon.size.height),
                              from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
            }
            if hot {
                let text = action.info.1
                let width = CGFloat(text.count * 12 + 20)
                let x = min(bounds.width - width - 5, max(5, box.midX - width / 2))
                let y = frame.maxY + 34 <= bounds.height ? frame.maxY + 5 : frame.minY - 31
                let tip = CGRect(x: x, y: y, width: width, height: 26)
                pill(tip, radius: 6)
                label(text, in: tip)
            }
        }
    }
}
