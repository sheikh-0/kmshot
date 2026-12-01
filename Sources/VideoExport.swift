import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

enum VideoSettings {
    static func h264(width: Int, height: Int, fps: Double) -> [String: Any] {
        let bitrate = Double(width * height) * fps * Config.videoBitsPerPixel
        return [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(bitrate),
                AVVideoMaxKeyFrameIntervalKey: Config.keyFrameInterval,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]
    }
}

/// One GIF frame: the source frame shown at `time`, held for `delay` seconds.
struct GifFrame: Equatable {
    let sourceTime: Double
    let time: Double
    var delay: Double
}

enum GifPlanner {
    /// Samples [0, duration) at `fps`, picks the source frame on screen at each
    /// sample, and merges consecutive samples that would look identical (same
    /// source frame, same visible annotations) into one longer GIF frame.
    /// Screen recordings are mostly static, so this shrinks GIFs a lot.
    static func plan(frameTimes: [Double], duration: Double, fps: Double,
                     overlayKey: (Double) -> [Int]) -> [GifFrame] {
        guard let firstFrame = frameTimes.first, fps > 0 else { return [] }
        let step = 1 / fps
        let sampleCount = max(1, Int((duration / step).rounded(.up)))
        var frames: [GifFrame] = []
        var lastKey: [Int]?
        var index = 0
        for k in 0..<sampleCount {
            let t = Double(k) * step
            while index + 1 < frameTimes.count, frameTimes[index + 1] <= t + TimedAnnotation.tolerance {
                index += 1
            }
            let source = frameTimes[index] <= t + TimedAnnotation.tolerance ? frameTimes[index] : firstFrame
            let key = overlayKey(t)
            if let last = frames.last, last.sourceTime == source, key == lastKey {
                frames[frames.count - 1].delay += step
            } else {
                frames.append(GifFrame(sourceTime: source, time: t, delay: step))
                lastKey = key
            }
        }
        return frames
    }
}

enum ExportError: LocalizedError {
    case noVideoTrack
    case noFrames
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "The recording has no video."
        case .noFrames: return "The recording has no frames."
        case let .failed(detail): return detail
        }
    }
}

/// Burns timed annotations into a recording and saves it as GIF/MP4/MOV.
enum VideoExporter {
    typealias Progress = @Sendable (Double) -> Void

    static func export(source: URL, to destination: URL, format: VideoFormat, pointSize: CGSize,
                       items: [TimedAnnotation], progress: @escaping Progress) async throws {
        try? FileManager.default.removeItem(at: destination)
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.noVideoTrack
        }
        let duration = try await asset.load(.duration).seconds
        do {
            switch format {
            case .gif:
                try await exportGIF(asset: asset, track: track, duration: duration, to: destination,
                                    pointSize: pointSize, items: items, progress: progress)
            case .mp4, .mov:
                try await exportMovie(asset: asset, track: track, duration: duration, to: destination,
                                      fileType: format == .mp4 ? .mp4 : .mov,
                                      pointSize: pointSize, items: items, progress: progress)
            }
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    // MARK: - MP4 / MOV

    private static func exportMovie(asset: AVAsset, track: AVAssetTrack, duration: Double, to destination: URL,
                                    fileType: AVFileType, pointSize: CGSize, items: [TimedAnnotation],
                                    progress: Progress) async throws {
        let size = try await track.load(.naturalSize)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: bgra)
        reader.add(output)

        let writer = try AVAssetWriter(outputURL: destination, fileType: fileType)
        let input = AVAssetWriterInput(mediaType: .video,
                                       outputSettings: VideoSettings.h264(width: Int(size.width), height: Int(size.height),
                                                                          fps: Double(Config.recordingFPS)))
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        writer.add(input)
        guard reader.startReading() else { throw failure("read", reader.error) }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw failure("write", writer.error)
        }
        do {
            try await writeFrames(reader: reader, output: output, writer: writer, input: input, adaptor: adaptor,
                                  duration: duration, size: size, pointSize: pointSize, items: items,
                                  progress: progress)
        } catch {
            reader.cancelReading()
            if writer.status == .writing { writer.cancelWriting() }
            throw error
        }
    }

    // swiftlint:disable:next function_parameter_count
    private static func writeFrames(reader: AVAssetReader, output: AVAssetReaderTrackOutput, writer: AVAssetWriter,
                                    input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor,
                                    duration: Double, size: CGSize, pointSize: CGSize, items: [TimedAnnotation],
                                    progress: Progress) async throws {
        let overlays = OverlayCache(items: items, pixelSize: size, pointSize: pointSize)
        func append(_ source: CVPixelBuffer, at seconds: Double) async throws {
            guard let pool = adaptor.pixelBufferPool else { throw failure("encode", writer.error) }
            var target: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &target)
            guard let target, copyPixels(from: source, to: target) else { throw failure("copy", nil) }
            if let overlay = overlays.overlay(at: seconds) { draw(overlay, onto: target) }
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw failure("encode", writer.error) }
                try await Task.sleep(for: .milliseconds(2))
            }
            guard adaptor.append(target, withPresentationTime: CMTime(seconds: seconds, preferredTimescale: 6000)) else {
                throw failure("encode", writer.error)
            }
        }

        // Frames only exist where the screen changed; where an annotation
        // appears or disappears mid-way through a still stretch, repeat the
        // previous frame so the change shows up.
        let changes = annotationChangeTimes(items, duration: duration)
        var nextChange = 0
        var previous: (buffer: CVPixelBuffer, time: Double)?
        func flushChanges(before time: Double) async throws {
            while nextChange < changes.count, changes[nextChange] < time - TimedAnnotation.tolerance {
                if let previous, changes[nextChange] > previous.time + TimedAnnotation.tolerance {
                    try await append(previous.buffer, at: changes[nextChange])
                }
                nextChange += 1
            }
        }

        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            let time = sample.presentationTimeStamp.seconds
            if previous == nil { writer.startSession(atSourceTime: sample.presentationTimeStamp) }
            try await flushChanges(before: time)
            try await append(pixels, at: time)
            previous = (pixels, time)
            progress(duration > 0 ? time / duration : 0)
        }
        guard reader.status == .completed else { throw failure("read", reader.error) }
        guard previous != nil else { throw ExportError.noFrames }
        try await flushChanges(before: duration)
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: duration, preferredTimescale: 6000))
        await writer.finishWriting()
        guard writer.status == .completed else { throw failure("finish", writer.error) }
        progress(1)
    }

    /// Times inside (0, duration) where the set of visible annotations changes.
    static func annotationChangeTimes(_ items: [TimedAnnotation], duration: Double) -> [Double] {
        let hideOffset = 3 * TimedAnnotation.tolerance            // first moment an ended item is hidden
        let times = items.flatMap { [$0.start, $0.end + hideOffset] }
        return Set(times.filter { $0 > 0 && $0 < duration }).sorted()
    }

    // MARK: - GIF

    private static func exportGIF(asset: AVAsset, track: AVAssetTrack, duration: Double, to destination: URL,
                                  pointSize: CGSize, items: [TimedAnnotation], progress: Progress) async throws {
        let frameTimes = try frameTimestamps(asset: asset, track: track)
        let plan = GifPlanner.plan(frameTimes: frameTimes, duration: duration, fps: Config.gifFPS) {
            TimedAnnotation.visibleIndices(items, at: $0)
        }
        guard !plan.isEmpty else { throw ExportError.noFrames }

        let size = Geometry.evenPixelSize(points: pointSize, scale: 1, maxDimension: Config.gifMaxDimension)
        guard let gif = CGImageDestinationCreateWithURL(destination as CFURL, UTType.gif.identifier as CFString,
                                                        plan.count, nil),
              let canvas = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                     bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ExportError.failed("Couldn't create the GIF file.")
        }
        canvas.interpolationQuality = .high
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
                                        as CFDictionary)

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: bgra)
        reader.add(output)
        guard reader.startReading() else { throw failure("read", reader.error) }

        let overlays = OverlayCache(items: items, pixelSize: size, pointSize: pointSize)
        let rect = CGRect(origin: .zero, size: size)
        var next = 0
        var lastImage: CGImage?
        var lastEmitted: CGImage?
        // Must add exactly plan.count images; if rendering fails, repeat the previous one.
        func emit(_ frame: CGImage, _ planned: GifFrame) throws {
            canvas.clear(rect)
            canvas.draw(frame, in: rect)
            if let overlay = overlays.overlay(at: planned.time) { canvas.draw(overlay, in: rect) }
            guard let image = canvas.makeImage() ?? lastEmitted else {
                throw ExportError.failed("Couldn't render a GIF frame.")
            }
            lastEmitted = image
            let gifProps: [CFString: Any] = [kCGImagePropertyGIFDelayTime: planned.delay,
                                             kCGImagePropertyGIFUnclampedDelayTime: planned.delay]
            CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: gifProps] as CFDictionary)
        }

        while next < plan.count, let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            let time = sample.presentationTimeStamp.seconds
            guard plan[next].sourceTime <= time + TimedAnnotation.tolerance else { continue }
            guard let frame = cgImage(pixels) else { continue }
            lastImage = frame
            while next < plan.count, plan[next].sourceTime <= time + TimedAnnotation.tolerance {
                try emit(frame, plan[next])
                next += 1
            }
            progress(Double(next) / Double(plan.count))
        }
        reader.cancelReading()
        // The declared frame count must be met; pad with the last frame if decoding fell short.
        guard let lastImage else { throw ExportError.noFrames }
        while next < plan.count {
            try emit(lastImage, plan[next])
            next += 1
        }
        guard CGImageDestinationFinalize(gif) else { throw ExportError.failed("Couldn't finish the GIF file.") }
        progress(1)
    }

    /// Presentation times of every frame, read without decoding.
    private static func frameTimestamps(asset: AVAsset, track: AVAssetTrack) throws -> [Double] {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(output)
        guard reader.startReading() else { throw failure("read", reader.error) }
        var times: [Double] = []
        while let sample = output.copyNextSampleBuffer() {
            if CMSampleBufferGetNumSamples(sample) > 0 { times.append(sample.presentationTimeStamp.seconds) }
        }
        guard reader.status == .completed else { throw failure("read", reader.error) }
        return times.sorted()
    }

    // MARK: - Helpers

    private static let bgra: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]

    private static func draw(_ overlay: CGImage, onto buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                      | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        ctx.draw(overlay, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    private static func copyPixels(from source: CVPixelBuffer, to target: CVPixelBuffer) -> Bool {
        guard CVPixelBufferGetWidth(source) == CVPixelBufferGetWidth(target),
              CVPixelBufferGetHeight(source) == CVPixelBufferGetHeight(target) else { return false }
        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(target, [])
        defer {
            CVPixelBufferUnlockBaseAddress(target, [])
            CVPixelBufferUnlockBaseAddress(source, .readOnly)
        }
        guard let from = CVPixelBufferGetBaseAddress(source), let to = CVPixelBufferGetBaseAddress(target) else {
            return false
        }
        let fromStride = CVPixelBufferGetBytesPerRow(source), toStride = CVPixelBufferGetBytesPerRow(target)
        let rowBytes = min(fromStride, toStride, CVPixelBufferGetWidth(source) * 4)
        for row in 0..<CVPixelBufferGetHeight(source) {
            memcpy(to + row * toStride, from + row * fromStride, rowBytes)
        }
        return true
    }

    private static func cgImage(_ buffer: CVPixelBuffer) -> CGImage? {
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
        return image
    }

    private static func failure(_ stage: String, _ error: Error?) -> ExportError {
        .failed("Export failed (\(stage)): \(error?.localizedDescription ?? "unknown error")")
    }
}

/// Renders each distinct set of visible annotations once.
private final class OverlayCache {
    private let items: [TimedAnnotation]
    private let pixelSize: CGSize
    private let pointSize: CGSize
    private var cache: [[Int]: CGImage] = [:]

    init(items: [TimedAnnotation], pixelSize: CGSize, pointSize: CGSize) {
        self.items = items
        self.pixelSize = pixelSize
        self.pointSize = pointSize
    }

    func overlay(at time: Double) -> CGImage? {
        let key = TimedAnnotation.visibleIndices(items, at: time)
        guard !key.isEmpty else { return nil }
        if let cached = cache[key] { return cached }
        let image = AnnotationRenderer.overlay(pixelSize: pixelSize, pointSize: pointSize,
                                               annotations: key.map { items[$0].annotation })
        cache[key] = image
        return image
    }
}
