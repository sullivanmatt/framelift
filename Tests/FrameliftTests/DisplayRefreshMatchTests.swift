// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Testing
@testable import Framelift

struct DisplayRefreshMatchTests {
    private func mode(_ hz: Double, _ width: Int = 2560, _ height: Int = 1440, scale: Int = 1, usable: Bool = true) -> DisplayModeTraits {
        DisplayModeTraits(width: width, height: height, pixelWidth: width * scale, pixelHeight: height * scale, refreshHz: hz, usable: usable)
    }

    private func picked(_ current: DisplayModeTraits, _ modes: [DisplayModeTraits]) -> Double? {
        DisplayRefreshMatch.pick(current: current, from: modes).map { modes[$0].refreshHz }
    }

    @Test func multiplesOf60() {
        for hz in [60.0, 59.94, 120, 119.88, 180, 240] { #expect(DisplayRefreshMatch.isMultipleOf60(hz), "\(hz)") }
        for hz in [0.0, 30, 50, 75, 100, 144, 165] { #expect(!DisplayRefreshMatch.isMultipleOf60(hz), "\(hz)") }
    }

    @Test func fastestMultipleBelowTheCurrentRate() {
        let modes = [mode(60), mode(100), mode(119.88), mode(120), mode(144)]
        #expect(picked(mode(144), modes) == 120)
        #expect(picked(mode(165), modes + [mode(165)]) == 120)
        #expect(picked(mode(75), [mode(60), mode(75)]) == 60)
        #expect(picked(mode(200), [mode(120), mode(180), mode(200)]) == 180)
    }

    @Test func slowerPanelsGoUpToTheNextMultiple() {
        #expect(picked(mode(50, 1920, 1080), [mode(50, 1920, 1080), mode(60, 1920, 1080), mode(120, 1920, 1080)]) == 60)
    }

    @Test func multiplesOf60AndUnknownRatesStay() {
        let modes = [mode(60), mode(120), mode(144)]
        for hz in [60.0, 59.94, 120, 240, 0] { #expect(picked(mode(hz), modes) == nil, "\(hz)") }
    }

    @Test func onlyUsableModesAtTheSameResolution() {
        let current = mode(144, scale: 2)
        // Other point size, other pixel size (not HiDPI), interlaced or not for the desktop: none qualify.
        let others = [mode(120, 1920, 1080, scale: 2), mode(120), mode(120, scale: 2, usable: false)]
        #expect(picked(current, others) == nil)
        #expect(picked(current, others + [mode(60, scale: 2)]) == 60)
    }
}
