// SPDX-License-Identifier: AGPL-3.0-only
// Launch check for macOS 27. Info.plist still allows macOS 26 so that Framelift opens there and can
// explain the requirement, rather than the system refusing it with a generic message.
import AppKit

enum LaunchRequirements {
    static let minimumMacOSMajor = 27
    static let title = "Framelift needs macOS \(minimumMacOSMajor) or later"

    /// The explanation to show on `os`, or nil when Framelift can run there.
    static func refusal(on os: OperatingSystemVersion) -> String? {
        guard os.majorVersion < minimumMacOSMajor else { return nil }
        let found = os.patchVersion > 0 ? "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)" : "\(os.majorVersion).\(os.minorVersion)"
        return """
            This Mac is running macOS \(found). Framelift generates frames with Apple video features \
            that need macOS \(minimumMacOSMajor).

            To update, choose Apple menu > System Settings > General > Software Update.
            """
    }

    /// Call before the app starts: on an older macOS, explains the requirement in an alert (and on
    /// stderr) and exits.
    static func enforce(on os: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) {
        guard let message = refusal(on: os) else { return }
        FileHandle.standardError.write(Data("\(title)\n\(message)\n".utf8))
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.activate()
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "Quit")
        alert.runModal()
        exit(EXIT_FAILURE)
    }
}
