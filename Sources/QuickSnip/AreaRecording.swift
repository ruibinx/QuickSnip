import AppKit
import ScreenCaptureKit

@MainActor protocol RecordingSession: AnyObject {
    func stop()
}

@available(macOS 15, *)
@MainActor
final class AreaRecording: NSObject, RecordingSession {
    private let movie = MovieWriter()
    private var controls: RecordingControls?
    private var stopping = false
    private var completed = false
    var onFinish: (() -> Void)?

    func start(screen: NSScreen, selection: CGRect) {
        let controls = RecordingControls(screen: screen, selection: selection)
        self.controls = controls
        controls.onStop = { [weak self] in self?.stop() }
        movie.onStart = { [weak self] in self?.controls?.beginTimer() }
        movie.onResult = { [weak self] in self?.complete($0) }
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                      let display = content.displays.first(where: { $0.displayID == number.uint32Value }) else {
                    throw CaptureFailure("找不到要录制的显示器。")
                }
                let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                guard !ownApps.isEmpty else { throw CaptureFailure("无法隐藏录制工具栏，请重新录制。") }
                let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
                if stopping { complete(nil); return }
                try await movie.start(filter: filter, selection: selection)
            } catch {
                complete(.failure(error))
            }
        }
    }

    func stop() {
        guard !stopping, !completed else { return }
        stopping = true
        controls?.finishing()
        movie.stop()
    }

    private func complete(_ result: Result<URL, Error>?) {
        guard !completed else { return }
        completed = true
        controls?.close()
        controls = nil
        defer { onFinish?() }
        guard let result else { return }
        NSApp.activate(ignoringOtherApps: true)
        switch result {
        case .success(let file): save(file)
        case .failure(let error):
            let alert = NSAlert()
            alert.messageText = "录制未完成"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func save(_ file: URL) {
        let panel = NSSavePanel()
        panel.title = "保存选区录像"
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.canCreateDirectories = true
        let date = DateFormatter()
        date.dateFormat = "yyyy-MM-dd HH.mm.ss"
        panel.nameFieldStringValue = "录屏 \(date.string(from: Date())).mp4"
        while true {
            guard panel.runModal() == .OK, let target = panel.url else {
                let alert = NSAlert()
                alert.messageText = "要丢弃这段录像吗？"
                alert.addButton(withTitle: "继续保存")
                alert.addButton(withTitle: "丢弃录像")
                if alert.runModal() == .alertFirstButtonReturn { continue }
                try? FileManager.default.removeItem(at: file)
                return
            }
            do {
                try Self.saveMovie(file, to: target)
                return
            } catch {
                let alert = NSAlert()
                alert.messageText = "无法保存，请选择其他位置"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    static func saveMovie(_ file: URL, to target: URL) throws {
        let files = FileManager.default
        if !files.fileExists(atPath: target.path) {
            try files.moveItem(at: file, to: target)
        } else {
            // Stage on the destination volume before replacing an existing movie.
            let staged = target.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mp4")
            defer { try? files.removeItem(at: staged) }
            try files.copyItem(at: file, to: staged)
            _ = try files.replaceItemAt(target, withItemAt: staged)
            try? files.removeItem(at: file)
        }
    }
}

@MainActor
private final class RecordingControls: NSObject {
    private let border: NSPanel
    private let panel: NSPanel
    private let button = NSButton()
    private var timer: Timer?
    var onStop: (() -> Void)?

    init(screen: NSScreen, selection: CGRect) {
        let region = CGRect(x: screen.frame.minX + selection.minX, y: screen.frame.maxY - selection.maxY,
                            width: selection.width, height: selection.height)
        let visible = screen.visibleFrame
        let x = min(visible.maxX - 156, max(visible.minX + 6, region.maxX - 150))
        let below = region.minY - 46
        let y = below >= visible.minY ? below : min(visible.maxY - 42, region.maxY + 10)
        func makePanel(_ rect: CGRect) -> NSPanel {
            let window = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.hidesOnDeactivate = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.animationBehavior = .none
            return window
        }
        border = makePanel(region.insetBy(dx: -2, dy: -2))
        panel = makePanel(CGRect(x: x, y: y, width: 150, height: 36))
        super.init()
        border.ignoresMouseEvents = true
        border.contentView?.wantsLayer = true
        border.contentView?.layer?.borderColor = NSColor.systemRed.cgColor
        border.contentView?.layer?.borderWidth = 2
        border.orderFrontRegardless()
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.backgroundColor = ink.cgColor
        panel.contentView?.layer?.cornerRadius = 10
        button.frame = CGRect(x: 0, y: 0, width: 150, height: 36)
        button.isBordered = false
        button.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "停止录制")
        button.imagePosition = .imageLeading
        button.contentTintColor = .systemRed
        button.target = self
        button.action = #selector(stop)
        setTitle("准备录制…")
        panel.contentView?.addSubview(button)
        panel.orderFrontRegardless()
    }

    private func setTitle(_ title: String) {
        button.attributedTitle = NSAttributedString(string: "  " + title, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white
        ])
    }

    func beginTimer() {
        setTitle("00:00   停止")
        let start = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            let t = Int(ProcessInfo.processInfo.systemUptime - start)
            MainActor.assumeIsolated { self?.setTitle(String(format: "%02d:%02d   停止", t / 60, t % 60)) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func stop() { onStop?() }

    func finishing() {
        timer?.invalidate()
        setTitle("正在保存…")
    }

    func close() {
        timer?.invalidate()
        border.orderOut(nil)
        panel.orderOut(nil)
    }
}
