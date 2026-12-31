import AppKit
import ScreenCaptureKit
import Testing
@testable import QuickSnip

// Opt in only on a Mac with an active GUI. The filter includes just this test's
// solid-color window. No desktop or third-party window content is requested.
@Test(.enabled(if: ProcessInfo.processInfo.environment["QUICKSNIP_TEST_WINDOW"] == "1"))
@MainActor func windowCapture() async throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: CGRect(x: 120, y: 120, width: 120, height: 80),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.hasShadow = false
    window.backgroundColor = .systemRed
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    window.display()
    try await Task.sleep(for: .milliseconds(120))
    let available = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    let content = try #require(available.windows.first { $0.windowID == window.windowNumber })
    let filter = SCContentFilter(desktopIndependentWindow: content)
    let config = SCStreamConfiguration()
    config.ignoreShadowsSingleWindow = true
    config.showsCursor = false
    config.width = 240
    config.height = 160
    let shot = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    let canvas = Canvas(image: shot, size: window.frame.size)
    let cropped = try #require(canvas.render(selection: CGRect(x: 10, y: 10, width: 25, height: 25), marks: []))
    #expect(cropped.width == 50 && cropped.height == 50)
    let color = try #require(NSBitmapImageRep(cgImage: cropped).colorAt(x: 22, y: 22)?.usingColorSpace(.sRGB))
    #expect(color.redComponent > 0.75 && color.blueComponent < 0.5)
}
