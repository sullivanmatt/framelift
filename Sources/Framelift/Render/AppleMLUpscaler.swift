// SPDX-License-Identifier: AGPL-3.0-only
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

final class AppleMLUpscaler: @unchecked Sendable {
    static let inputWidth = 1280
    static let inputHeight = 720
    static let isSupported = VTLowLatencySuperResolutionScalerConfiguration.isSupported
        && VTLowLatencySuperResolutionScalerConfiguration
            .supportedScaleFactors(frameWidth: inputWidth, frameHeight: inputHeight).contains(1.5)

    private let queue = DispatchQueue(label: "framelift.vt-upscale", qos: .userInitiated)
    private let lock = NSLock()
    private var busy = false
    private var attemptedSetup = false
    private var processor: VTFrameProcessor?
    private var pool: CVPixelBufferPool?
    private var nextPTS: Int64 = 0

    deinit {
        if let processor { queue.async { processor.endSession() } }
    }

    /// There is one frame in flight and no queue. Presentation can use the original at any time.
    @discardableResult
    func submit(_ source: CVPixelBuffer, completion: @escaping (CVPixelBuffer?) -> Void) -> Bool {
        guard Self.isSupported, CVPixelBufferGetWidth(source) == Self.inputWidth,
              CVPixelBufferGetHeight(source) == Self.inputHeight,
              CVPixelBufferGetPixelFormatType(source) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
              lock.withLock({
                  guard !busy else { return false }
                  busy = true
                  return true
              }) else { return false }
        queue.async { self.process(source, completion: completion) }
        return true
    }

    private func process(_ source: CVPixelBuffer, completion: @escaping (CVPixelBuffer?) -> Void) {
        if !attemptedSetup {
            attemptedSetup = true
            let config = VTLowLatencySuperResolutionScalerConfiguration(
                frameWidth: Self.inputWidth, frameHeight: Self.inputHeight, scaleFactor: 1.5)
            let p = VTFrameProcessor()
            if CVPixelBufferPoolCreate(nil, nil, config.destinationPixelBufferAttributes as CFDictionary, &pool) == kCVReturnSuccess {
                do {
                    try p.startSession(configuration: config)
                    processor = p
                } catch {
                    Diagnostics.shared.event("render: Apple ML upscaling unavailable: \(error)")
                }
            }
        }
        var destination: CVPixelBuffer?
        let pts = CMTime(value: nextPTS, timescale: 60)
        nextPTS += 1
        guard let processor, let pool,
              CVPixelBufferPoolCreatePixelBuffer(nil, pool, &destination) == kCVReturnSuccess,
              let destination,
              let input = VTFrameProcessorFrame(buffer: source, presentationTimeStamp: pts),
              let output = VTFrameProcessorFrame(buffer: destination, presentationTimeStamp: pts)
        else { finish(nil, completion: completion); return }

        let parameters = VTLowLatencySuperResolutionScalerParameters(sourceFrame: input, destinationFrame: output)
        processor.process(parameters: parameters) { [self] _, error in
            if error == nil { CVBufferPropagateAttachments(source, destination) }
            finish(error == nil ? destination : nil, completion: completion)
        }
    }

    private func finish(_ buffer: CVPixelBuffer?, completion: (CVPixelBuffer?) -> Void) {
        lock.withLock { busy = false }
        completion(buffer)
    }
}
