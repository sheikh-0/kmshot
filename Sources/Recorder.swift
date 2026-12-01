import AVFoundation
import ScreenCaptureKit

/// A finished raw recording (H.264 .mov in the temporary directory).
struct Recording {
    let url: URL
    let pointSize: CGSize
}

enum RecordingError: LocalizedError {
    case noFrames
    case writer(String)

    var errorDescription: String? {
        switch self {
        case .noFrames: return "Nothing was recorded."
        case let .writer(detail): return "Couldn't write the recording: \(detail)"
        }
    }
}

/// Streams the selected area with ScreenCaptureKit into an AVAssetWriter.
/// All writer access happens on `queue`, except the final flush after the
/// stream has stopped.
final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let url: URL
    /// Called (on a background queue) if macOS stops the stream, e.g. when permission is revoked.
    private let onUnexpectedStop: @Sendable (Error) -> Void

    private let queue = DispatchQueue(label: "io.github.sheikh-0.kmshot.recorder")
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let pointSize: CGSize
    private var stream: SCStream?
    private var firstTime: CMTime?
    private var lastTime = CMTime.invalid
    private var stopped = false

    private init(url: URL, writer: AVAssetWriter, input: AVAssetWriterInput, pointSize: CGSize,
                 onUnexpectedStop: @escaping @Sendable (Error) -> Void) {
        self.onUnexpectedStop = onUnexpectedStop
        self.url = url
        self.writer = writer
        self.input = input
        self.pointSize = pointSize
    }

    static func start(_ request: CaptureRequest,
                      onUnexpectedStop: @escaping @Sendable (Error) -> Void) async throws -> ScreenRecorder {
        let (filter, local) = try await ScreenCapturer.contentFilter(for: request)
        let size = Geometry.evenPixelSize(points: local.size, scale: CGFloat(filter.pointPixelScale),
                                          maxDimension: Config.maxVideoDimension)
        let config = SCStreamConfiguration()
        config.sourceRect = local
        config.width = Int(size.width)
        config.height = Int(size.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: Config.recordingFPS)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.showsCursor = true
        config.queueDepth = 6

        let url = RecordingFiles.temporaryRecordingURL()
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video,
                                       outputSettings: VideoSettings.h264(width: config.width, height: config.height,
                                                                          fps: Double(Config.recordingFPS)))
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { throw RecordingError.writer("unsupported video settings") }
        writer.add(input)
        guard writer.startWriting() else {
            throw RecordingError.writer(writer.error?.localizedDescription ?? "unknown error")
        }

        let recorder = ScreenRecorder(url: url, writer: writer, input: input, pointSize: local.size,
                                      onUnexpectedStop: onUnexpectedStop)
        let stream = SCStream(filter: filter, configuration: config, delegate: recorder)
        do {
            try stream.addStreamOutput(recorder, type: .screen, sampleHandlerQueue: recorder.queue)
            try await stream.startCapture()
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        recorder.stream = stream
        return recorder
    }

    func stop() async throws -> Recording {
        let stopTime = CMClockGetTime(CMClockGetHostTimeClock())
        try? await stream?.stopCapture()
        stream = nil
        let (appended, end) = await withCheckedContinuation { continuation in
            queue.async {
                self.stopped = true
                let appended = self.firstTime != nil && self.lastTime.isValid
                continuation.resume(returning: (appended, self.sessionEnd(stopTime: stopTime)))
            }
        }
        guard appended else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw RecordingError.noFrames
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: end)
        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: url)
            throw RecordingError.writer(writer.error?.localizedDescription ?? "status \(writer.status.rawValue)")
        }
        return Recording(url: url, pointSize: pointSize)
    }

    /// ScreenCaptureKit only delivers frames when the screen changes, so hold
    /// the last frame until the moment Stop was pressed.
    private func sessionEnd(stopTime: CMTime) -> CMTime {
        let minimum = lastTime + CMTime(value: 1, timescale: Config.recordingFPS)
        let gap = (stopTime - lastTime).seconds
        return stopTime > minimum && gap < Config.maxRecordingSeconds ? stopTime : minimum
    }

    // MARK: - SCStreamOutput / SCStreamDelegate

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !stopped, sample.isValid, Self.isCompleteFrame(sample) else { return }
        let time = sample.presentationTimeStamp
        if firstTime == nil {
            writer.startSession(atSourceTime: time)
            firstTime = time
        }
        guard input.isReadyForMoreMediaData else { return }      // drop rather than block capture
        if input.append(sample) { lastTime = time }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("KMshot: recording stream stopped: \(error)")
        onUnexpectedStop(error)
    }

    private static func isCompleteFrame(_ sample: CMSampleBuffer) -> Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: raw) else { return false }
        return status == .complete
    }
}
