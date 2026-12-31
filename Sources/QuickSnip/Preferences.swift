import AppKit

@MainActor
final class Preferences: NSObject, NSWindowDelegate {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 424, height: 378),
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    private let shortcutButton = NSButton()
    private let mainButton = NSButton()
    private let hint = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let statusIcon = NSImageView()
    private let shortcut: GlobalShortcut
    private var monitor: Any?
    var onCapture: (() -> Void)?
    var isRecording: Bool { monitor != nil }

    init(shortcut: GlobalShortcut) {
        self.shortcut = shortcut
        super.init()
        window.delegate = self
        window.center()
        window.isReleasedWhenClosed = false
        window.title = "轻截"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        guard let root = window.contentView else { return }
        func add(_ view: NSView, _ x: CGFloat, _ top: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            view.frame = CGRect(x: x, y: 378 - top - h, width: w, height: h)
            root.addSubview(view)
        }
        func line(_ title: String, _ x: CGFloat, _ top: CGFloat, _ size: CGFloat, bold: Bool = false) {
            let text = NSTextField(labelWithString: title)
            text.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
            text.textColor = bold ? .labelColor : .secondaryLabelColor
            add(text, x, top, 400 - x, size + 7)
        }
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        add(icon, 21, 33, 68, 68)
        line("轻截", 100, 42, 23, bold: true)
        line("从菜单栏或用快捷键开始截图", 100, 75, 13)
        let divider = NSBox()
        divider.boxType = .separator
        add(divider, 30, 117, 364, 1)
        line("截图快捷键", 30, 141, 14, bold: true)
        shortcutButton.target = self
        shortcutButton.action = #selector(record)
        shortcutButton.bezelStyle = .rounded
        shortcutButton.controlSize = .large
        shortcutButton.font = .systemFont(ofSize: 15, weight: .medium)
        add(shortcutButton, 235, 130, 165, 40)
        hint.font = .systemFont(ofSize: 12)
        add(hint, 30, 173, 370, 20)
        if #available(macOS 15, *) {
            line("拖动框选，⌘R 录制选区，再按截图快捷键停止", 30, 209, 13)
        } else {
            line("拖动框选，拖动边框调整范围", 30, 209, 13)
        }
        line("双击或回车复制，⌘S 保存，Esc 取消", 30, 231, 13)
        let rule = NSBox()
        rule.boxType = .separator
        add(rule, 30, 268, 364, 1)
        add(statusIcon, 30, 288, 17, 17)
        status.font = .systemFont(ofSize: 13, weight: .medium)
        add(status, 53, 287, 340, 20)
        mainButton.bezelStyle = .rounded
        mainButton.controlSize = .large
        mainButton.keyEquivalent = "\r"
        mainButton.target = self
        mainButton.action = #selector(primary)
        add(mainButton, 24, 315, 376, 43)
        refresh()
    }

    func show(note: String? = nil) {
        NSApp.activate(ignoringOtherApps: true)
        refresh()
        if let note { message(note, warning: true) }
        window.makeKeyAndOrderFront(nil)
    }

    private func message(_ text: String, warning: Bool = false) {
        hint.stringValue = text
        hint.textColor = warning ? .systemOrange : .secondaryLabelColor
    }

    func refresh() {
        let allowed = CGPreflightScreenCaptureAccess()
        status.stringValue = allowed ? "已允许屏幕录制，仅在截图或录制时读取屏幕" : "首次截图需要允许「屏幕与系统音频录制」"
        statusIcon.image = NSImage(systemSymbolName: allowed ? "checkmark.circle.fill" : "lock.circle.fill",
                                   accessibilityDescription: nil)
        statusIcon.contentTintColor = allowed ? .systemGreen : .systemOrange
        mainButton.title = allowed ? "开始截图" : "开启屏幕录制权限…"
        if !isRecording {
            shortcutButton.title = shortcut.current?.label ?? "设置快捷键"
            message("点击快捷键即可修改，关闭窗口后仍可使用。")
        }
    }

    @objc private func primary() {
        stopRecording()
        if CGPreflightScreenCaptureAccess() {
            onCapture?()
        } else {
            _ = CGRequestScreenCaptureAccess()
            refresh()
            if !CGPreflightScreenCaptureAccess() {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
                message("请在系统设置中允许「轻截」，按系统提示重新打开。")
            }
        }
    }

    @objc private func record() {
        if isRecording { stopRecording(); return }
        shortcutButton.title = "请按组合键…"
        message("用 ⌘、⌥ 或 ⌃ 搭配字母或数字，按 Esc 取消。")
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { self.stopRecording(); return nil }
            guard let value = Shortcut(event: event) else {
                self.message("请使用 ⌘、⌥ 或 ⌃ 搭配字母或数字。", warning: true)
                return nil
            }
            if self.shortcut.register(value) {
                UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: "shortcut")
                self.stopRecording()
            } else {
                self.message("这个组合键已被占用，请换一个，或按 Esc 取消。", warning: true)
            }
            return nil
        }
    }

    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        refresh()
    }

    func windowWillClose(_ notification: Notification) { stopRecording() }
    func windowDidResignKey(_ notification: Notification) { if isRecording { stopRecording() } }
}
