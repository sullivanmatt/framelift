// SPDX-License-Identifier: AGPL-3.0-only
import CoreVideo
import Foundation
import Metal
import QuartzCore
import Testing
@testable import Framelift

struct FrameGenerationCheckTests {
    private struct VideoBuffer: @unchecked Sendable { let value: CVPixelBuffer? }
    @Test func manualHUDRegionsDecodeIndependentlyOfOtherSettings() throws {
        var settings = StreamSettings()
        let good = HUDRegion(x: 0.75, y: 0.05, width: 0.2, height: 0.2)
        settings.hudRegions = [.init(x: -1, y: 0, width: 0.2, height: 0.2)] + Array(repeating: good, count: 5)
        settings.upscaler = .appleML
        let decoded = try JSONDecoder().decode(StreamSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.hudRegions == Array(repeating: good, count: 4))
        #expect(decoded.upscaler == .appleML)
    }

    @Test func manualHUDPreservesOnlyStablePixelsInsideItsRegion() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else { return }
        let earlier = try makeFrame(width: 64, height: 64) { _, _ in 100 }
        let current = try makeFrame(width: 64, height: 64) { x, _ in x < 16 ? 100 : 150 }
        let generated = try makeFrame(width: 64, height: 64) { _, _ in 40 }
        let blender = try FrameBlender(context: RenderContext.shared())
        let output: VideoBuffer = await withCheckedContinuation { continuation in
            blender.keepSubtitles(previous: earlier, current: current, generated: generated, regions: [],
                                  hudRegions: [SIMD4(0, 0, 0.5, 0.5)], protectCrosshair: false) {
                continuation.resume(returning: VideoBuffer(value: $0))
            }
        }
        let frame = try #require(output.value)
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let luma = try #require(CVPixelBufferGetBaseAddressOfPlane(frame, 0)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(frame, 0)
        #expect(luma[stride * 8 + 8] == 100)
        #expect(luma[stride * 8 + 24] == 40)
        #expect(luma[stride * 40 + 8] == 40)
    }

    @Test func downsizingFiltersNearNyquistLuma() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { return }
        let context = try RenderContext.shared()
        let encoder = try PresentEncoder(context: context)
        let frame = try makeFrame(width: 96, height: 96) { x, _ in x.isMultiple(of: 2) ? 16 : 235 }
        let width = 64
        let description = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: PresentEncoder.outputFormat, width: width, height: width, mipmapped: false)
        description.usage = [.renderTarget, .shaderRead]
        description.storageMode = .shared
        let texture = try #require(context.device.makeTexture(descriptor: description))
        let command = try #require(context.queue.makeCommandBuffer())
        let output = try #require(encoder.encode(frame, into: texture, commandBuffer: command, hud: nil))
        command.commit()
        command.waitUntilCompleted()
        withExtendedLifetime(output.keep) {}
        #expect(command.status == .completed)
        #expect(output.method == .lanczos)
        var pixels = [UInt32](repeating: 0, count: width)
        texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, width / 2, width, 1), mipmapLevel: 0)
        let luma = pixels[4..<(width - 4)].map { $0 & 1023 }
        #expect(luma.allSatisfy { (440...585).contains($0) })
    }

    @Test(.enabled(if: AppleLLFIInterpolator.isSupported)) func setupCheckAndRecordedComparison() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let clip = env["FRAMELIFT_CHECK_CAPTURE"] else { return }
        for url in [URL?.none, URL(fileURLWithPath: clip)] {
            let report = try await FrameGenerationCheck.run(recording: url)
            #expect(report.width == 1920 && report.height == 1080)
            #expect(report.sourceFrames == 60)
            #expect(report.generatedFrames + report.missedFrames == report.sourceFrames)
            #expect(report.generatedFrames >= 54)
            #expect(try #require(report.interpolationP95) < 1000 / 30)
            let pair = try #require(report.preview)
            let raw = try FrameGenerationCheck.previewImage(pair.generated)
            let protected = try await FrameGenerationCheck.comparison(pair, automatic: true, regions: [
                .init(x: 0.78, y: 0.05, width: 0.2, height: 0.12),
            ])
            #expect(raw.width == protected.width && raw.height == protected.height)
            print("\(url == nil ? "Built-in" : "Recorded") 1080p check: \(report.generatedFrames)/\(report.sourceFrames) on time, p95 \(report.interpolationP95 ?? 0) ms")
        }
    }

    @Test func mlUpscalingRejectsFramesOutsideIts720pInputSize() throws {
        let source = try makeFrame(width: 64, height: 64) { _, _ in 100 }
        #expect(!AppleMLUpscaler().submit(source) { _ in Issue.record("Rejected input must not invoke the callback") })
    }

    // Hosted macOS can advertise the scale but lack the paravirtual scaler needed to process frames.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FRAMELIFT_CHECK_720P"] != nil, "Requires a recorded 720p clip on a physical Mac"))
    func videoToolboxUpscalesRecorded720pFrame() async throws {
        let clip = try #require(ProcessInfo.processInfo.environment["FRAMELIFT_CHECK_720P"])
        try #require(AppleMLUpscaler.isSupported)
        let source = try #require(OfflineFrameGenHarness.decode(clip: clip, from: 30, count: 1, w: 1280, h: 720).first)
        let upscaler = AppleMLUpscaler()
        let output: VideoBuffer = await withCheckedContinuation { continuation in
            if !upscaler.submit(source, completion: { continuation.resume(returning: VideoBuffer(value: $0)) }) {
                continuation.resume(returning: VideoBuffer(value: nil))
            }
        }
        let scaled = try #require(output.value)
        #expect(CVPixelBufferGetWidth(scaled) == 1920 && CVPixelBufferGetHeight(scaled) == 1080)
        #expect(CVPixelBufferGetIOSurface(scaled) != nil)

        if AppleLLFIInterpolator.isSupported {
            try await checkUpscalingAlongsideInterpolation(clip: clip, upscaler: upscaler)
        }
    }

    private enum Work: Sendable { case interpolation(Double?), upscale(Double?) }

    private func checkUpscalingAlongsideInterpolation(clip: String, upscaler: AppleMLUpscaler) async throws {
        let count = 20
        let frames = try OfflineFrameGenHarness.decode(clip: clip, from: 30, count: 2 * count + 1, w: 1280, h: 720)
        try #require(frames.count == 2 * count + 1)
        let generator = AppleLLFIInterpolator(keepWarm: false)
        generator.prepare(width: 1280, height: 720)
        let clock = ContinuousClock()
        let timeout = clock.now + .seconds(15)
        while !generator.isReady(for: frames[0]) && clock.now < timeout {
            try await Task.sleep(for: .milliseconds(25))
        }
        try #require(generator.isReady(for: frames[0]))

        var midpointTimes: [Double] = [], upscaleTimes: [Double] = []
        let start = clock.now
        for i in 0..<count {
            try await clock.sleep(until: start + .seconds(Double(i) / 30))
            let previous = VideoBuffer(value: frames[2 * i]), current = VideoBuffer(value: frames[2 * i + 2])
            await withTaskGroup(of: Work.self) { group in
                group.addTask {
                    await withCheckedContinuation { continuation in
                        generator.interpolate(previous: previous.value!, current: current.value!) { result in
                            continuation.resume(returning: .interpolation(result.frames.isEmpty ? nil : result.wallMs))
                        }
                    }
                }
                group.addTask {
                    await withCheckedContinuation { continuation in
                        let submitted = CACurrentMediaTime()
                        if !upscaler.submit(current.value!, completion: { output in
                            continuation.resume(returning: .upscale(output == nil ? nil : (CACurrentMediaTime() - submitted) * 1000))
                        }) { continuation.resume(returning: .upscale(nil)) }
                    }
                }
                for await work in group {
                    switch work {
                    case .interpolation(let ms): if let ms { midpointTimes.append(ms) }
                    case .upscale(let ms): if let ms { upscaleTimes.append(ms) }
                    }
                }
            }
        }
        #expect(midpointTimes.count == count)
        #expect(upscaleTimes.count == count)
        let ordered = midpointTimes.sorted()
        let p95 = try #require(ordered.dropLast().last)
        #expect(p95 < 1000 / 30)
        print("Recorded 720p, concurrent ML: \(midpointTimes.count)/\(count) midpoints and \(upscaleTimes.count)/\(count) upscales, interpolation p95 \(p95) ms")
    }

    private func makeFrame(width: Int, height: Int, luma: (Int, Int) -> UInt8) throws -> CVPixelBuffer {
        var bytes = Data(repeating: 128, count: width * height * 3 / 2)
        bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            for y in 0..<height { for x in 0..<width { raw[y * width + x] = luma(x, y) } }
        }
        return try #require(OfflineFrameGenHarness.makeBuffer(bytes, w: width, h: height))
    }
}
