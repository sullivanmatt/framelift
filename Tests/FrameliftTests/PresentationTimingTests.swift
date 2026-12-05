// SPDX-License-Identifier: AGPL-3.0-only
import Testing
@testable import Framelift

struct PresentationTimingTests {
    @Test func preservesHitchesAndReportsAnOngoingFreeze() throws {
        var timing = PresentationTiming()
        for i in 0...120 { timing.observe(1 + Double(i) / 60) }
        let steady = timing.snapshot(now: 3)
        #expect(abs(try #require(steady.lowFPS200ms) - 60) < 0.01)
        let frozen = timing.snapshot(now: 3.4)
        #expect(try #require(frozen.maximumMs) >= 399)
        #expect(try #require(frozen.lowFPS200ms) < 6)
        timing.observe(3.4)
        #expect(try #require(timing.snapshot(now: 3.41).maximumMs) >= 399)
        timing.breakContinuity(); timing.observe(10)
        #expect(timing.snapshot(now: 10).maximumMs == nil)
    }
    @Test func ignoresDuplicateAndOutOfOrderCompletions() throws {
        var timing = PresentationTiming()
        timing.observe(1); timing.observe(1); timing.observe(0.9); timing.observe(.nan); timing.observe(1.02)
        #expect(abs(try #require(timing.snapshot(now: 1.02).p95Ms) - 20) < 0.001)
    }
}
