// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Testing
@testable import Framelift

struct LaunchRequirementsTests {
    private func macOS(_ major: Int, _ minor: Int = 0, _ patch: Int = 0) -> OperatingSystemVersion {
        OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
    }

    @Test func macOS27OrLaterRuns() {
        #expect(LaunchRequirements.refusal(on: macOS(27)) == nil)
        #expect(LaunchRequirements.refusal(on: macOS(27, 1, 2)) == nil)
        #expect(LaunchRequirements.refusal(on: macOS(28)) == nil)
    }

    @Test func olderMacOSIsRefusedWithItsVersion() throws {
        #expect(LaunchRequirements.title.contains("macOS 27"))
        let message = try #require(LaunchRequirements.refusal(on: macOS(26, 6, 2)))
        #expect(message.contains("macOS 26.6.2"))
        #expect(message.contains("Software Update"))
        let noPatch = try #require(LaunchRequirements.refusal(on: macOS(26, 4)))
        #expect(noPatch.contains("macOS 26.4."))
    }
}
