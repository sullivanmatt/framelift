// SPDX-License-Identifier: AGPL-3.0-only
import AVFoundation
import Testing

@testable import Framelift

struct SessionMicrophoneTests {
    @Test(arguments: [44_100.0, 48_000.0], [0.1, 0.4])
    func drainsSystemSizedTapBuffers(rate: Double, duration: Double) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let converter = try #require(MicrophonePCMConverter(input: format))
        let frames = AVAudioFrameCount(rate * duration)
        let sample = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        sample.frameLength = frames
        let channel = try #require(sample.floatChannelData?[0])
        for i in 0..<Int(frames) { channel[i] = 0.4 }
        var packets = 0
        for _ in 0..<10 { converter.append(sample) { _ in packets += 1 } }
        let expected = Int(duration * 1000)
        #expect((expected - 1...expected).contains(packets))
    }
    @Test func downmixesAndResamplesMicIntoTenMillisecondStereoPackets() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let converter = try #require(MicrophonePCMConverter(input: format))
        let sample = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 200))
        sample.frameLength = 200
        let channel = try #require(sample.floatChannelData?[0])
        for i in 0..<200 { channel[i] = 0.4 }

        var packets: [[Int16]] = []
        for _ in 0..<10 { converter.append(sample) { packets.append(Array($0)) } }
        #expect((4...5).contains(packets.count))
        for packet in packets {
            #expect(packet.count == 960)
            #expect(stride(from: 0, to: packet.count, by: 2).allSatisfy { abs(Int(packet[$0]) - Int(packet[$0 + 1])) <= 1 })
            #expect(packet.contains { $0 > 8_000 })
        }
    }
}
