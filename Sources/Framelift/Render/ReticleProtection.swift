// SPDX-License-Identifier: AGPL-3.0-only
// Input removal and residual composition follow PushFPS/Veyra's overlay hold.
import CoreVideo
import Foundation
import Metal

final class ReticleProtection: @unchecked Sendable {
    struct Pair: @unchecked Sendable {
        let previous: CVPixelBuffer
        let current: CVPixelBuffer
        let filledPrevious: CVPixelBuffer
        let filledCurrent: CVPixelBuffer
        let boxes: [SIMD4<Float>]
    }
    private let ctx: RenderContext
    private let fill: MTLComputePipelineState
    private let compose: MTLComputePipelineState
    private let lock = NSLock()
    private var pool: CVPixelBufferPool?
    private var size: (Int, Int, OSType)?

    init(context: RenderContext) throws {
        ctx = context
        fill = try context.compute("fill_reticle")
        compose = try context.compute("compose_reticle")
    }

    func prepare(previous: CVPixelBuffer, current: CVPixelBuffer, completion: @escaping (Pair?) -> Void) {
        let boxes = CrosshairDetector.regions(previous: previous, current: current)
        guard !boxes.isEmpty else { completion(nil); return }
        guard let fa = output(like: previous), let fb = output(like: current),
            let a = ctx.yuvTextures(previous), let b = ctx.yuvTextures(current),
            let ta = writable(fa), let tb = writable(fb), let cb = ctx.queue.makeCommandBuffer()
        else { completion(nil); return }
        for (source, target) in [(a, ta), (b, tb)] {
            guard let e = cb.makeComputeCommandEncoder() else { completion(nil); return }
            e.setComputePipelineState(fill)
            for (i, t) in [source.y, source.c, target.0, target.1].enumerated() { e.setTexture(t, index: i) }
            constants(boxes, frame: current, encoder: e)
            dispatch(e, pipeline: fill, chroma: target.1)
        }
        CVBufferPropagateAttachments(previous, fa); CVBufferPropagateAttachments(current, fb)
        let pair = Pair(previous: previous, current: current, filledPrevious: fa, filledCurrent: fb, boxes: boxes)
        cb.addCompletedHandler { cb in
            withExtendedLifetime((a.keep, b.keep, ta, tb)) {}
            completion(cb.status == .completed ? pair : nil)
        }
        cb.commit()
    }

    func restore(_ pair: Pair, generated: CVPixelBuffer, completion: @escaping (CVPixelBuffer?) -> Void) {
        guard let out = output(like: generated), let target = writable(out),
            let a = ctx.yuvTextures(pair.previous), let b = ctx.yuvTextures(pair.current),
            let fa = ctx.yuvTextures(pair.filledPrevious), let fb = ctx.yuvTextures(pair.filledCurrent),
            let g = ctx.yuvTextures(generated), let cb = ctx.queue.makeCommandBuffer(),
            let e = cb.makeComputeCommandEncoder()
        else { completion(nil); return }
        e.setComputePipelineState(compose)
        for (i, t) in [a.y, b.y, fa.y, fb.y, g.y, a.c, b.c, fa.c, fb.c, g.c, target.0, target.1].enumerated() { e.setTexture(t, index: i) }
        constants(pair.boxes, frame: generated, encoder: e)
        dispatch(e, pipeline: compose, chroma: target.1)
        CVBufferPropagateAttachments(generated, out)
        cb.addCompletedHandler { cb in
            withExtendedLifetime((pair, generated, a.keep, b.keep, fa.keep, fb.keep, g.keep, target)) {}
            completion(cb.status == .completed ? out : nil)
        }
        cb.commit()
    }

    private func output(like frame: CVPixelBuffer) -> CVPixelBuffer? {
        let w = CVPixelBufferGetWidth(frame), h = CVPixelBufferGetHeight(frame), f = CVPixelBufferGetPixelFormatType(frame)
        return lock.withLock {
            if size.map({ $0 != (w, h, f) }) ?? true {
                size = (w, h, f); pool = PixelFormats.makePool(width: w, height: h, minimum: 6, format: f)
            }
            var out: CVPixelBuffer?
            if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) }
            return out
        }
    }
    private func writable(_ frame: CVPixelBuffer) -> (MTLTexture, MTLTexture)? {
        let deep = PixelFormats.is10Bit420(frame)
        guard let y = ctx.writablePlaneTexture(frame, plane: 0, format: deep ? .r16Unorm : .r8Unorm),
            let c = ctx.writablePlaneTexture(frame, plane: 1, format: deep ? .rg16Unorm : .rg8Unorm)
        else { return nil }
        return (y, c)
    }
    private func constants(_ regions: [SIMD4<Float>], frame: CVPixelBuffer, encoder: MTLComputeCommandEncoder) {
        let w = Float(CVPixelBufferGetWidth(frame)), h = Float(CVPixelBufferGetHeight(frame))
        var boxes = regions.prefix(3).map { $0 * SIMD4(w, h, w, h) }
        var count = UInt32(boxes.count)
        encoder.setBytes(&count, length: 4, index: 0)
        boxes += Array(repeating: .zero, count: 3 - boxes.count)
        encoder.setBytes(&boxes, length: MemoryLayout<SIMD4<Float>>.stride * 3, index: 1)
    }
    private func dispatch(_ encoder: MTLComputeCommandEncoder, pipeline: MTLComputePipelineState, chroma: MTLTexture) {
        let w = pipeline.threadExecutionWidth
        encoder.dispatchThreads(
            MTLSize(width: chroma.width, height: chroma.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: w, height: min(8, pipeline.maxTotalThreadsPerThreadgroup / w), depth: 1))
        encoder.endEncoding()
    }
}
