// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Testing
@testable import Framelift

struct ControllerMappingTests {
    @Test func mapsTriggersAndSharedDestinationsWithoutChangingMotion() {
        var map = ControllerMapping(); map.enabled = true
        map[.cross] = .l2; map[.circle] = .l2; map[.l2] = .r2; map[.r2] = .unassigned
        var raw = ControllerSnapshot()
        raw.buttons = [.cross, .circle, .ps]; raw.l2 = 90; raw.r2 = 255
        raw.rightX = 1234; raw.motionValid = true; raw.gyro = SIMD3(1, 2, 3); raw.touches[0] = .init(id: 3, x: 400, y: 500)
        var output = map.apply(raw)
        #expect(output.buttons == [.ps]); #expect(output.l2 == 255); #expect(output.r2 == 90)
        #expect(output.rightX == raw.rightX && output.gyro == raw.gyro && output.touches == raw.touches)
        raw.buttons.remove(.cross); output = map.apply(raw)
        #expect(output.l2 == 255)
        raw.buttons.remove(.circle); #expect(map.apply(raw).l2 == 0)
        #expect(map.apply(ControllerSnapshot()) == ControllerSnapshot())
    }
    @Test func triggerButtonThresholdAndDisabledIdentity() {
        var map = ControllerMapping(); map[.l2] = .touchpad
        var input = ControllerSnapshot(); input.l2 = 47
        #expect(map.apply(input) == input)
        map.enabled = true
        #expect(!map.apply(input).buttons.contains(.touchpad))
        input.l2 = 48; #expect(map.apply(input).buttons.contains(.touchpad))
        input.l2 = 0; #expect(!map.apply(input).buttons.contains(.touchpad))
    }
    @Test func persistsMappingAndFallsBackOnCorruptData() {
        let suite = testDefaultsSuite(), defaults = UserDefaults(suiteName: suite)!
        defer { removeTestDefaults(suite) }
        var map = ControllerMapping(); map.enabled = true; map[.options] = .touchpad
        map.save(defaults); #expect(ControllerMapping.stored(defaults) == map)
        defaults.set(Data("bad".utf8), forKey: ControllerMapping.key)
        #expect(ControllerMapping.stored(defaults) == ControllerMapping())
    }
}
