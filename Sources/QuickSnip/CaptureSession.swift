import AppKit
import ScreenCaptureKit

struct CaptureFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor
final class CaptureSession {
    private var windows: [OverlayPanel] = []
    private var views: [Overlay] = []
    private var selected: Overlay?
    private var savePanel: NSSavePanel?
    private var finished = false
    var onRecord: ((NSScreen, CGRect) -> Void)?
    var onFinish: (() -> Void)?

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screens = NSScreen.screens
        var captures: [(NSScreen, CGImage)] = []
        for screen in screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let display = content.displays.first(where: { $0.displayID == number.uint32Value })
            else { continue }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            config.width = Int((screen.frame.width * scale).rounded())
            config.height = Int((screen.frame.height * scale).rounded())
            config.showsCursor = false
            config.captureResolution = .best
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            captures.append((screen, image))
        }
        guard captures.count == screens.count, !captures.isEmpty else {
            throw CaptureFailure("显示器配置发生变化，请重新截图。")
        }
        if !finished { present(captures) }
    }

    func present(_ captures: [(NSScreen, CGImage)]) {
        for (screen, image) in captures {
            let panel = OverlayPanel(contentRect: screen.frame, styleMask: [.borderless],
                                     backing: .buffered, defer: false)
            panel.isFloatingPanel = true
            panel.level = .screenSaver
            panel.setFrame(screen.frame, display: false)
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.hasShadow = false
            panel.acceptsMouseMovedEvents = true
            panel.animationBehavior = .none
            let view = Overlay(canvas: Canvas(image: image, size: screen.frame.size))
            view.onSelect = { [weak self, weak view] in
                guard let self, let view else { return }
                self.selected = view
                for other in self.views {
                    if other !== view { other.clear() }
                    other.hasSelectionElsewhere = other !== view
                }
            }
            view.onAction = { [weak self] action in self?.handle(action) }
            panel.contentView = view
            panel.makeFirstResponder(view)
            windows.append(panel)
            views.append(view)
        }
        showWindows()
    }

    private func showWindows() {
        NSApp.activate(ignoringOtherApps: true)
        for window in windows { window.orderFrontRegardless() }
        let focused = selected?.window ?? windows.first { $0.frame.contains(NSEvent.mouseLocation) } ?? windows.first
        focused?.makeKeyAndOrderFront(nil)
    }

    func dismissOverlaysIfVisible() {
        if windows.contains(where: { $0.isVisible }) {
            // App switching should leave focus with the user's chosen application.
            finish()
        }
    }

    func finish() {
        guard !finished else { return }
        finished = true
        savePanel?.cancel(nil)
        for window in windows { window.orderOut(nil) }
        windows.removeAll()
        views.removeAll()
        selected = nil
        NSCursor.arrow.set()
        onFinish?()
    }

    private func handle(_ action: Action) {
        if action == .cancel { finish(); return }
        guard savePanel == nil, let view = selected, let box = view.selection else { return }
        view.finishText()
        if action == .record, let screen = view.window?.screen {
            guard box.width >= 32, box.height >= 32 else {
                showError("录制区域太小，请将宽和高都扩大到至少 32 点。")
                return
            }
            // Close the frozen screenshots before starting the live stream.
            finish()
            onRecord?(screen, box)
            return
        }
        guard let image = view.canvas.render(selection: box, marks: view.marks),
              let png = image.png() else {
            showError("无法生成图片，请调整选区后重试。")
            return
        }
        if action == .copy {
            if Self.copy(png, to: .general) { finish() }
            else { showError("写入剪贴板失败，请重试或保存为文件。") }
        } else if action == .save {
            save(png)
        }
    }

    static func copy(_ png: Data, to board: NSPasteboard) -> Bool {
        let item = NSPasteboardItem()
        guard item.setData(png, forType: .png) else { return false }
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        board.clearContents()
        return board.writeObjects([item])
    }

    private func save(_ png: Data) {
        windows.forEach { $0.orderOut(nil) }
        let panel = NSSavePanel()
        savePanel = panel
        panel.title = "保存截图"
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        let date = DateFormatter()
        date.dateFormat = "yyyy-MM-dd HH.mm.ss"
        panel.nameFieldStringValue = "截图 \(date.string(from: Date())).png"
        panel.begin { [weak self] response in
            guard let self, !self.finished else { return }
            let destination = self.savePanel?.url
            self.savePanel = nil
            guard response == .OK, let url = destination else { self.showWindows(); return }
            do {
                try png.write(to: url, options: .atomic)
                self.finish()
            } catch {
                self.showError("保存失败。\(error.localizedDescription)")
            }
        }
    }

    private func showError(_ message: String) {
        windows.forEach { $0.orderOut(nil) }
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "返回截图")
        alert.runModal()
        if !finished { showWindows() }
    }
}
