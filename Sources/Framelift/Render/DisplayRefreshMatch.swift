// SPDX-License-Identifier: AGPL-3.0-only
// While a stream is up, puts its display on a refresh rate that is a multiple of 60. Output is at
// most 60 fps, and on a 144 Hz panel the images alternate between 2 and 3 refreshes (judder), so
// such a mode is swapped for 120 Hz at the same resolution. The change is made for this app only:
// macOS puts the user's mode back when Framelift quits, even after a crash.
import AppKit
import CoreGraphics

/// What the choice of a display mode depends on.
struct DisplayModeTraits: Equatable {
    /// Points.
    var width: Int
    var height: Int
    var pixelWidth: Int
    var pixelHeight: Int
    /// 0 when the mode reports none (built-in panels).
    var refreshHz: Double
    /// Usable for the desktop and not interlaced.
    var usable: Bool
}

enum DisplayRefreshMatch {
    /// 60, 120, 180 ... Hz, including 59.94 and 119.88.
    static func isMultipleOf60(_ hz: Double) -> Bool {
        let n = (hz / 60).rounded()
        return n >= 1 && abs(n - hz / 60) < 0.02
    }

    /// Index in `modes` of the mode to use instead of `current`, or nil to keep `current`.
    /// Only modes at the same resolution count: the fastest multiple of 60 below the current rate
    /// (144 -> 120 Hz), else the slowest one above it (a 50 Hz TV -> 60 Hz).
    static func pick(current: DisplayModeTraits, from modes: [DisplayModeTraits]) -> Int? {
        guard current.refreshHz > 1, !isMultipleOf60(current.refreshHz) else { return nil }
        let candidates = modes.indices.filter { i in
            let m = modes[i]
            return m.usable && isMultipleOf60(m.refreshHz)
                && m.width == current.width && m.height == current.height
                && m.pixelWidth == current.pixelWidth && m.pixelHeight == current.pixelHeight
        }
        let slower = candidates.filter { modes[$0].refreshHz < current.refreshHz }
        if let best = slower.max(by: { modes[$0].refreshHz < modes[$1].refreshHz }) { return best }
        return candidates.min { modes[$0].refreshHz < modes[$1].refreshHz }
    }
}

/// Main thread. Switches the display the stream is on, one at a time, and puts it back on `restore()`.
@MainActor
final class DisplayRefreshMatcher {
    /// kDisplayModeInterlacedFlag (IOKit/graphics/IOGraphicsTypes.h).
    private static let interlacedFlag: UInt32 = 0x40
    private var switched: (display: CGDirectDisplayID, original: CGDisplayMode, name: String)?

    /// Matches the display `screen` is on. A display switched earlier for another screen goes back first.
    func match(_ screen: NSScreen) {
        guard let id = DisplayCatalog.displayID(of: screen), switched?.display != id else { return }
        restore()
        // Variable refresh (ProMotion, Adaptive-Sync) has no fixed rate to fix.
        guard !RefreshCapability.of(screen).isVariable, let current = CGDisplayCopyDisplayMode(id) else { return }
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
        guard let index = DisplayRefreshMatch.pick(current: Self.traits(current), from: modes.map(Self.traits)) else { return }
        let target = modes[index]
        let change = "\(screen.localizedName) \(DisplayInfo.hzText(current.refreshRate)) Hz -> \(DisplayInfo.hzText(target.refreshRate)) Hz"
        guard Self.apply(target, to: id) else {
            Diagnostics.shared.event("display: could not switch \(change)")
            return
        }
        switched = (id, current, screen.localizedName)
        Diagnostics.shared.event("display: switched \(change) for the stream")
    }

    /// Puts the switched display back on the mode it had before.
    func restore() {
        guard let switched else { return }
        self.switched = nil
        let outcome = Self.apply(switched.original, to: switched.display) ? "restored" : "could not restore"
        Diagnostics.shared.event("display: \(outcome) \(switched.name) to \(DisplayInfo.hzText(switched.original.refreshRate)) Hz")
    }

    /// App-only: the system also reverts it when Framelift quits.
    private static func apply(_ mode: CGDisplayMode, to display: CGDirectDisplayID) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        guard CGConfigureDisplayWithDisplayMode(config, display, mode, nil) == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        // Completing, even unsuccessfully, ends the configuration: no cancel after it.
        return CGCompleteDisplayConfiguration(config, .forAppOnly) == .success
    }

    private static func traits(_ m: CGDisplayMode) -> DisplayModeTraits {
        DisplayModeTraits(
            width: m.width, height: m.height, pixelWidth: m.pixelWidth, pixelHeight: m.pixelHeight,
            refreshHz: m.refreshRate, usable: m.isUsableForDesktopGUI() && m.ioFlags & interlacedFlag == 0)
    }
}
