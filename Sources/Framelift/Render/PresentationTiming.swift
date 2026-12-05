// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

struct PresentationTiming {
    struct Snapshot {
        var p95Ms: Double?
        var maximumMs: Double?
        var lowFPS200ms: Double?
    }
    private var last: Double?
    private var intervals: [(end: Double, seconds: Double)] = []
    mutating func breakContinuity() { last = nil; intervals.removeAll() }
    mutating func observe(_ time: Double) {
        guard time.isFinite, time > 0 else { return }
        if let last, time > last { intervals.append((time, time - last)) }
        if last == nil || time > last! { last = time }
        intervals.removeAll { $0.end < time - 10 }
        if intervals.count > 4000 { intervals.removeFirst(intervals.count - 4000) }
    }
    func snapshot(now: Double) -> Snapshot {
        var values = intervals.filter { $0.end > now - 10 }.map(\.seconds)
        // Include an in-progress freeze; a hidden window breaks continuity explicitly.
        if let last, now - last > 0.2 { values.append(now - last) }
        guard !values.isEmpty else { return Snapshot() }
        let sorted = values.sorted()
        var windows: [Double] = [], sum = 0.0, first = 0
        let recent = intervals.filter { $0.end > now - 10 }
        for i in recent.indices {
            sum += recent[i].seconds
            while first < i, sum - recent[first].seconds >= 0.2 { sum -= recent[first].seconds; first += 1 }
            if sum >= 0.2 { windows.append(sum / Double(i - first + 1)) }
        }
        if let last, now - last > 0.2 { windows.append(now - last) }
        windows.sort(by: >)
        let n = max(1, Int(ceil(Double(windows.count) * 0.01)))
        let slow = windows.prefix(n)
        let low = slow.isEmpty ? nil : Double(slow.count) / slow.reduce(0, +)
        return Snapshot(
            p95Ms: sorted[min(sorted.count - 1, Int(ceil(Double(sorted.count) * 0.95)) - 1)] * 1000,
            maximumMs: sorted.last! * 1000, lowFPS200ms: low)
    }
}
