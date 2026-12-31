import AVFoundation
import ScreenCaptureKit

@available(macOS 15, *)
@MainActor
final class MovieWriter: NSObject, SCRecordingOutputDelegate, SCStreamDelegate {
    private let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("QuickSnip-\(UUID().uuidString).mp4")
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var starting = true
    private var stopRequested = false
    private var finished = false
    var onStart: (() -> Void)?
    var onResult: ((Result<URL, Error>) -> Void)?

    static func configuration(selection: CGRect, scale: CGFloat) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        // ScreenCaptureKit expects sourceRect in display-local points, with a top-left origin.
        config.sourceRect = selection
        let factor = min(scale, 4096 / selection.width, 2304 / selection.height)
        config.width = max(2, Int(selection.width * factor / 2) * 2)
        config.height = max(2, Int(selection.height * factor / 2) * 2)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.showsCursor = true
        config.capturesAudio = false
        config.captureMicrophone = false
        return config
    }

    func start(filter: SCContentFilter, selection: CGRect) async throws {
        let config = Self.configuration(selection: selection, scale: CGFloat(filter.pointPixelScale))
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        let file = SCRecordingOutputConfiguration()
        file.outputURL = url
        file.videoCodecType = .h264
        file.outputFileType = .mp4
        let output = SCRecordingOutput(configuration: file, delegate: self)
        self.stream = stream
        self.output = output
        do {
            try stream.addRecordingOutput(output)
            try await stream.startCapture()
            starting = false
            if stopRequested { stopStream() }
        } catch {
            self.stream = nil
            self.output = nil
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    func stop() {
        guard !stopRequested, !finished else { return }
        stopRequested = true
        if !starting { stopStream() }
    }

    private func stopStream() {
        guard let stream else { return }
        Task {
            do {
                try await stream.stopCapture()
                // The output delegate signals when the file is finalized, independently of stopCapture.
                try await Task.sleep(for: .seconds(15))
                if !finished { complete(CaptureFailure("等待视频写入超时。")) }
            } catch {
                complete(error)
            }
        }
    }

    private func complete(_ error: Error?) {
        guard !finished else { return }
        finished = true
        if !stopRequested { stream?.stopCapture(completionHandler: nil) }
        output = nil
        stream = nil
        if let error {
            try? FileManager.default.removeItem(at: url)
            onResult?(.failure(error))
        } else {
            onResult?(.success(url))
        }
    }

    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in if !finished && !stopRequested { onStart?() } }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in complete(nil) }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in complete(error) }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in complete(error) }
    }
}
