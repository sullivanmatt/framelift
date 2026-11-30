// SPDX-License-Identifier: AGPL-3.0-only
import AVFoundation
import CoreImage
import CoreVideo
import Foundation

enum FrameGenerationCheck {
    static let sourceRate = 30.0
    private static let frameLimit = 61

    struct Pair: @unchecked Sendable {
        let previous: CVPixelBuffer
        let current: CVPixelBuffer
        let generated: CVPixelBuffer
    }

    struct Report: Sendable {
        let sourceFrames: Int
        let generatedFrames: Int
        let missedFrames: Int
        let seconds: Double
        let interpolationP95: Double?
        let width: Int
        let height: Int
        let preview: Pair?
        var sourceFPS: Double { Double(sourceFrames) / seconds }
        var generatedFPS: Double { Double(generatedFrames) / seconds }
    }

    enum Failure: LocalizedError {
        case noFrames, unsupported, invalidCapture, noImage
        var errorDescription: String? {
            switch self {
            case .noFrames: "The recording has fewer than two playable frames."
            case .unsupported: "Apple frame generation could not start for this recording."
            case .invalidCapture: "Keep the source video and its stream.times.csv file in the same folder."
            case .noImage: "Couldn’t render the generated frame."
            }
        }
    }

    static func run(recording: URL? = nil) async throws -> Report {
        let frames: [CVPixelBuffer]
        if let recording {
            let securityScoped = recording.startAccessingSecurityScopedResource()
            defer { if securityScoped { recording.stopAccessingSecurityScopedResource() } }
            let ext = recording.pathExtension.lowercased()
            if ext == "h265" || ext == "h264" {
                frames = try readCapture(recording, codec: ext == "h264" ? .h264 : .hevc)
            } else {
                frames = try await readMovie(recording)
            }
        } else {
            frames = try makeTestFrames()
        }

        guard let first = frames.first, frames.count > 1 else { throw Failure.noFrames }
        let width = CVPixelBufferGetWidth(first), height = CVPixelBufferGetHeight(first)
        guard width <= 1920, height <= 1080, AppleLLFIInterpolator.isSupported else { throw Failure.unsupported }
        let generator = AppleLLFIInterpolator(keepWarm: false)
        generator.prepare(width: width, height: height)
        let clock = ContinuousClock()
        let loadDeadline = clock.now + .seconds(15)
        while !generator.isReady(for: first) {
            guard clock.now < loadDeadline else { throw Failure.unsupported }
            try await Task.sleep(for: .milliseconds(25))
        }

        let start = clock.now
        let interval = 1 / sourceRate
        var times: [Double] = []
        var onTime = 0
        var preview: Pair?
        for index in 1..<frames.count {
            let due = start + .seconds(Double(index - 1) * interval)
            try await clock.sleep(until: due)
            let previous = frames[index - 1], current = frames[index]
            let result = await withCheckedContinuation { continuation in
                generator.interpolate(previous: previous, current: current) { continuation.resume(returning: $0) }
            }
            if let generated = result.frames.first {
                times.append(result.wallMs)
                if clock.now <= due + .seconds(interval) { onTime += 1 }
                if preview == nil || index == (frames.count / 2) {
                    preview = Pair(previous: previous, current: current, generated: generated)
                }
            }
        }
        let sourceFrames = frames.count - 1
        try await clock.sleep(until: start + .seconds(Double(sourceFrames) * interval))
        let duration = start.duration(to: clock.now).components
        let seconds = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
        times.sort()
        let p95 = times.isEmpty ? nil : times[max(0, Int(ceil(Double(times.count) * 0.95)) - 1)]
        return Report(sourceFrames: sourceFrames, generatedFrames: onTime, missedFrames: sourceFrames - onTime,
                      seconds: seconds, interpolationP95: p95, width: width, height: height, preview: preview)
    }

    static func comparison(_ pair: Pair, automatic: Bool, regions: [HUDRegion]) async throws -> CGImage {
        let blender = try FrameBlender(context: RenderContext.shared())
        let manual = regions.compactMap(\.box)
        let text = automatic ? (try? SubtitleDetector.detect(in: pair.current)) ?? [] : []
        let hud = automatic ? HUDDetector.detect(previous: pair.previous, current: pair.current) : []
        let protected = await withCheckedContinuation { continuation in
            blender.keepSubtitles(previous: pair.previous, current: pair.current, generated: pair.generated,
                                  regions: text, hudRegions: manual + hud, protectCrosshair: automatic) {
                continuation.resume(returning: $0)
            }
        }
        guard let protected else { throw Failure.noImage }
        return try previewImage(protected)
    }

    static func previewImage(_ buffer: CVPixelBuffer) throws -> CGImage {
        let image = CIImage(cvPixelBuffer: buffer)
        guard let rendered = CIContext().createCGImage(image, from: image.extent) else { throw Failure.noImage }
        return rendered
    }

    private static func readCapture(_ url: URL, codec: VideoCodecKind) throws -> [CVPixelBuffer] {
        let timesURL = url.deletingLastPathComponent().appendingPathComponent("stream.times.csv")
        guard let times = try? FileHandle(forReadingFrom: timesURL) else { throw Failure.invalidCapture }
        defer { try? times.close() }
        let entries = String(decoding: try times.read(upToCount: 64 * 1024) ?? Data(), as: UTF8.self)
        let video = try FileHandle(forReadingFrom: url)
        defer { try? video.close() }
        let sink = ReplaySink()
        let decoder = VideoDecoder(sink: sink, onNeedKeyframe: {}, onFirstFrame: {})
        let origin = HostClock.now()
        for line in entries.split(whereSeparator: \.isNewline).dropFirst().prefix(frameLimit * 3) {
            try Task.checkCancellation()
            let values = line.split(separator: ",")
            guard values.count == 2, let length = Int(values[1]), (1...8_388_608).contains(length),
                  let data = try video.read(upToCount: length), data.count == length else { break }
            decoder.decode(.init(data: data, codec: codec, framesLost: 0, recovered: false, arrivalHostTime: origin))
            if sink.isFull { break }
        }
        decoder.drain()
        return sink.frames
    }

    private static func readMovie(_ url: URL) async throws -> [CVPixelBuffer] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noFrames }
        let size = try await track.load(.naturalSize)
        guard size.width <= 1920, size.height <= 1080 else { throw Failure.unsupported }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: PixelFormats.videoRange420,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ])
        guard reader.canAdd(output) else { throw Failure.noFrames }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? Failure.noFrames }
        defer { reader.cancelReading() }
        let rate = try await track.load(.nominalFrameRate)
        let stride = rate >= 50 ? 2 : 1
        var frames: [CVPixelBuffer] = []
        var index = 0
        while frames.count < frameLimit, let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            if index % stride == 0, let buffer = CMSampleBufferGetImageBuffer(sample) { frames.append(buffer) }
            index += 1
        }
        return frames
    }

    private static func makeTestFrames() throws -> [CVPixelBuffer] {
        let width = 1920, height = 1080
        guard let pool = PixelFormats.makePool(width: width, height: height, minimum: 2) else { throw Failure.noFrames }
        return try (0..<frameLimit).map { frame in
            try Task.checkCancellation()
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw Failure.noFrames }
            CVPixelBufferLockBaseAddress(buffer, [])
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            guard let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
                  let chroma = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else { throw Failure.noFrames }
            let lumaStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
            let colourStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
            memset(luma, 54, lumaStride * height)
            memset(chroma, 128, colourStride * (height / 2))
            for y in stride(from: 80, to: height - 80, by: 120) {
                memset(luma + y * lumaStride, 78, lumaStride * 2)
            }
            for y in 450..<620 { memset(luma + y * lumaStride + 100 + frame * 16, 192, 180) }
            for y in 55..<85 { memset(luma + y * lumaStride + 1500, 224, 300) }
            return buffer
        }
    }

    private final class ReplaySink: FrameSink {
        private let lock = NSLock()
        private var buffers: [CVPixelBuffer] = []
        var isFull: Bool { lock.withLock { buffers.count >= frameLimit } }
        var frames: [CVPixelBuffer] { lock.withLock { buffers } }
        func submit(_ frame: DecodedFrame) {
            lock.withLock { if buffers.count < frameLimit { buffers.append(frame.pixelBuffer) } }
        }
        func reset() { lock.withLock { buffers.removeAll() } }
    }
}
