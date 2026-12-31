import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let shortcuts = GlobalShortcut()
    private lazy var settings = Preferences(shortcut: shortcuts)
    private var statusItem: NSStatusItem!
    private var session: CaptureSession?
    private var recording: RecordingSession?
    private var quitAfterSave = false
    private var previousApp: NSRunningApplication?
    private var capturing = false
    private let captureItem = NSMenuItem(title: "开始截图", action: #selector(captureFromMenu), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "登录时启动", action: #selector(toggleLogin), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let desired = Shortcut.preferred
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(retryPreferredShortcut),
            name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        let success = shortcuts.register(desired)
        if !success { _ = Shortcut.alternatives.first(where: shortcuts.register) }
        shortcuts.onPress = { [weak self] in
            guard let self else { return }
            if self.settings.isRecording { self.settings.stopRecording() }
            else { self.capture() }
        }
        settings.onCapture = { [weak self] in self?.capture() }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "轻截")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = "轻截"
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(captureItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出轻截", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where !item.isSeparatorItem {
            item.target = item.action == #selector(NSApplication.terminate(_:)) ? NSApp : self
        }
        statusItem.menu = menu
        if CommandLine.arguments.contains("--enable-login"), SMAppService.mainApp.status != .enabled {
            toggleLogin()
        }
        if !success {
            settings.show(note: "\(desired.label) 已被占用，请确认或修改上方快捷键。")
        } else if !UserDefaults.standard.bool(forKey: "presented") || CommandLine.arguments.contains("--show-settings") {
            settings.show()
        }
        UserDefaults.standard.set(true, forKey: "presented")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        captureItem.title = (recording == nil ? "开始截图" : "停止录制") + (shortcuts.current.map { "     \($0.label)" } ?? "")
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func retryPreferredShortcut() {
        let desired = Shortcut.preferred
        guard shortcuts.current != desired, shortcuts.register(desired) else { return }
        if settings.window.isVisible { settings.refresh() }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            settings.show(note: "请在「系统设置 → 通用 → 登录项」中允许轻截启动。")
        }
    }

    @objc private func showSettings() {
        if !capturing && recording == nil { settings.show() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if settings.window.isVisible { settings.refresh() }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        session?.finish()
        recording?.stop()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recording else { return .terminateNow }
        quitAfterSave = true
        recording.stop()
        return .terminateLater
    }

    func applicationDidResignActive(_ notification: Notification) {
        session?.dismissOverlaysIfVisible()
    }

    @objc private func captureFromMenu() { capture(fromMenu: true) }

    private func capture(fromMenu: Bool = false) {
        if let recording { recording.stop(); return }
        guard !capturing else { return }
        guard CGPreflightScreenCaptureAccess() else { settings.show(); return }
        capturing = true
        previousApp = NSWorkspace.shared.frontmostApplication
        if previousApp?.processIdentifier == ProcessInfo.processInfo.processIdentifier { previousApp = nil }
        let hadSettings = settings.window.isVisible
        settings.window.orderOut(nil)
        let next = CaptureSession()
        next.onFinish = { [weak self] in
            guard let self else { return }
            self.capturing = false
            self.session = nil
            if NSApp.isActive { self.previousApp?.activate(options: []) }
            self.previousApp = nil
        }
        if #available(macOS 15, *) {
            next.onRecord = { [weak self] screen, rect in
                guard let self else { return }
                let controller = AreaRecording()
                self.recording = controller
                self.statusItem.button?.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "停止录制")
                self.statusItem.button?.contentTintColor = .systemRed
                controller.onFinish = { [weak self] in
                    guard let self else { return }
                    self.statusItem.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "轻截")
                    self.statusItem.button?.contentTintColor = nil
                    self.recording = nil
                    if self.quitAfterSave { NSApp.reply(toApplicationShouldTerminate: true) }
                }
                controller.start(screen: screen, selection: rect)
            }
        }
        session = next
        Task {
            // Let the status menu or preferences finish disappearing before the snapshot.
            if hadSettings || fromMenu { try? await Task.sleep(nanoseconds: 150_000_000) }
            guard session === next else { return }
            do {
                try await next.start()
            } catch {
                guard session === next else { return }
                next.finish()
                settings.show()
                let alert = NSAlert()
                alert.messageText = "无法截取屏幕"
                alert.informativeText = "\(error.localizedDescription)\n请检查屏幕录制权限。如果刚刚授权，请退出并重新打开轻截。"
                alert.addButton(withTitle: "好")
                _ = await alert.beginSheetModal(for: settings.window)
            }
        }
    }
}

@main
enum QuickSnipApp {
    @MainActor static func main() {
        let application = NSApplication.shared
        let appDelegate = AppDelegate()
        application.setActivationPolicy(.accessory)
        application.delegate = appDelegate
        withExtendedLifetime(appDelegate) { application.run() }
    }
}
