// SPDX-License-Identifier: AGPL-3.0-only
import AVFoundation
import Foundation
import FrameliftCore

final class MicrophonePCMConverter {
    private let converter: AVAudioConverter
    private let output: AVAudioPCMBuffer
    private var packet = [Int16](repeating: 0, count: Int(VR_MICROPHONE_SAMPLES))
    private var count = 0

    init?(input: AVAudioFormat) {
        guard input.sampleRate > 0, input.channelCount > 0,
            let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000, channels: 2, interleaved: true),
            let converter = AVAudioConverter(from: input, to: format),
            let output = AVAudioPCMBuffer(
                pcmFormat: format, frameCapacity: AVAudioFrameCount(VR_MICROPHONE_SAMPLES / 2))
        else { return nil }
        if input.channelCount == 1 { converter.channelMap = [0, 0] }
        self.converter = converter
        self.output = output
    }

    func append(_ buffer: AVAudioPCMBuffer, send: (UnsafeBufferPointer<Int16>) -> Void) {
        var supplied = false
        while true {
            output.frameLength = 0
            let status = converter.convert(to: output, error: nil) { _, status in
                guard !supplied else {
                    status.pointee = .noDataNow
                    return nil
                }
                supplied = true
                status.pointee = .haveData
                return buffer
            }
            guard status != .error, let samples = output.int16ChannelData?[0] else { return }

            let total = Int(output.frameLength) * 2
            var offset = 0
            while offset < total {
                let copied = min(packet.count - count, total - offset)
                packet.withUnsafeMutableBufferPointer { $0.baseAddress!.advanced(by: count).update(from: samples + offset, count: copied) }
                count += copied
                offset += copied
                if count == packet.count {
                    packet.withUnsafeBufferPointer(send)
                    count = 0
                }
            }
            guard status == .haveData, total > 0 else { return }
        }
    }
}

final class SessionMicrophone {
    private let engine = AVAudioEngine()
    private var configObserver: NSObjectProtocol?
    private var installed = false

    func start(send: @escaping (UnsafeBufferPointer<Int16>) -> Void, stopped: @escaping () -> Void) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard let converter = MicrophonePCMConverter(input: format) else {
            throw CocoaError(.featureUnsupported)
        }
        let frames = AVAudioFrameCount(format.sampleRate * 0.1)
        input.installTap(onBus: 0, bufferSize: frames, format: format) { buffer, _ in converter.append(buffer, send: send) }
        installed = true
        do { try engine.start() } catch {
            stop()
            throw error
        }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { _ in stopped() }
    }

    func stop() {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
            self.configObserver = nil
        }
        if installed {
            installed = false
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    deinit { stop() }
}
