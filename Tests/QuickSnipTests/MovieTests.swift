import AppKit
import AVFoundation
import ScreenCaptureKit
import Testing
@testable import QuickSnip

@available(macOS 15, *)
@MainActor @Test func recordingGeometry() throws {
    for area in [CGRect(x: 25, y: 27, width: 83.5, height: 70.5),
                 CGRect(x: 0, y: 15, width: 3420, height: 2900)] {
        let config = MovieWriter.configuration(selection: area, scale: 2)
        #expect(config.sourceRect == area)
        #expect(config.width % 2 == 0 && config.height % 2 == 0)
        #expect(config.width <= 4096 && config.height <= 2304)
        #expect(!config.capturesAudio && !config.captureMicrophone)
    }
}

// Include only the synthetic window. Decode the movie to verify display-relative
// coordinates, temporal changes, video dimensions, and absence of audio tracks.
@available(macOS 15, *)
@Test(.enabled(if: ProcessInfo.processInfo.environment["QUICKSNIP_TEST_WINDOW"] == "1"))
@MainActor func recordRegion() async throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.screens.first)
    let rect = CGRect(x: screen.frame.minX + 150, y: screen.frame.maxY - 340, width: 320, height: 220)
    let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
    window.hasShadow = false
    window.backgroundColor = .black
    let tile = NSView(frame: CGRect(x: 20, y: 110, width: 160, height: 90))
    tile.wantsLayer = true
    tile.layer?.backgroundColor = NSColor.systemRed.cgColor
    window.contentView?.addSubview(tile)
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    window.display()
    try await Task.sleep(for: .milliseconds(180))
    let available = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    let content = try #require(available.windows.first { $0.windowID == window.windowNumber })
    let number = try #require(screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
    let display = try #require(available.displays.first { $0.displayID == number.uint32Value })
    let filter = SCContentFilter(display: display, including: [content])
    let selection = CGRect(x: 170, y: 140, width: 160, height: 90)
    let writer = MovieWriter()
    var result: Result<URL, Error>?
    var started = false
    writer.onStart = { started = true }
    writer.onResult = { result = $0 }
    try await writer.start(filter: filter, selection: selection)
    for _ in 0..<60 where !started && result == nil { try await Task.sleep(for: .milliseconds(50)) }
    try await Task.sleep(for: .milliseconds(500))
    tile.layer?.backgroundColor = NSColor.systemBlue.cgColor
    window.display()
    try await Task.sleep(for: .milliseconds(650))
    tile.layer?.backgroundColor = NSColor.systemGreen.cgColor
    window.display()
    try await Task.sleep(for: .milliseconds(230))
    writer.stop()
    for _ in 0..<100 where result == nil { try await Task.sleep(for: .milliseconds(50)) }
    let temp = try #require(result).get()
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
    defer {
        try? FileManager.default.removeItem(at: temp)
        try? FileManager.default.removeItem(at: url)
    }
    try Data("old".utf8).write(to: url)
    try AreaRecording.saveMovie(temp, to: url)
    let asset = AVURLAsset(url: url)
    let length = try await asset.load(.duration).seconds
    #expect(started && length >= 1.0)
    let audio = try await asset.loadTracks(withMediaType: .audio)
    #expect(audio.isEmpty)
    let frames = AVAssetImageGenerator(asset: asset)
    frames.requestedTimeToleranceBefore = .zero
    frames.requestedTimeToleranceAfter = .zero
    let scale = CGFloat(filter.pointPixelScale)
    for second in [0.20, 0.95] {
        let (frame, _) = try await frames.image(at: CMTime(seconds: second, preferredTimescale: 600))
        #expect(frame.width == Int(160 * scale) && frame.height == Int(90 * scale))
        let rep = NSBitmapImageRep(cgImage: frame)
        for (x,y) in [(10,10), (frame.width - 10, frame.height - 10)] {
            let color = try #require(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            if second < 0.5 { #expect(color.redComponent > 0.7) }
            else { #expect(color.blueComponent > 0.7) }
        }
    }
}
