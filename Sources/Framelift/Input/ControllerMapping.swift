// SPDX-License-Identifier: GPL-3.0-or-later
// Adapted from PushFPS a11d8803 include/veyra/remoteplay/PushPadRemap.h.
// Copyright (C) 2026 DosukaSOL and the PushFPS contributors.
import Foundation

struct ControllerMapping: Codable, Equatable {
    enum Control: String, Codable, CaseIterable, Identifiable {
        case cross, circle, square, triangle, up, down, left, right
        case l1, r1, l2, r2, l3, r3, options, create, touchpad, unassigned
        var id: String { rawValue }
        var title: String {
            switch self {
            case .l1, .r1, .l2, .r2, .l3, .r3: rawValue.uppercased()
            case .unassigned: "None"
            default: rawValue.capitalized
            }
        }
        var bit: ControllerSnapshot.Buttons {
            switch self {
            case .cross: .cross
            case .circle: .circle
            case .square: .square
            case .triangle: .triangle
            case .up: .up
            case .down: .down
            case .left: .left
            case .right: .right
            case .l1: .l1
            case .r1: .r1
            case .l3: .l3
            case .r3: .r3
            case .options: .options
            case .create: .share
            case .touchpad: .touchpad
            default: []
            }
        }
        var isTrigger: Bool { self == .l2 || self == .r2 }
    }
    static let sources = Control.allCases.filter { $0 != .unassigned }
    static let key = "framelift.controllerMapping.v1"
    var enabled = false
    private var targets: [String: Control] = [:]

    subscript(_ source: Control) -> Control {
        get { targets[source.rawValue] ?? source }
        set { targets[source.rawValue] = newValue == source ? nil : newValue }
    }

    func apply(_ input: ControllerSnapshot) -> ControllerSnapshot {
        guard enabled, !targets.isEmpty else { return input }
        var out = input
        for control in Self.sources { out.buttons.remove(control.bit) }
        out.l2 = 0; out.r2 = 0
        for source in Self.sources {
            let level: UInt8 = source == .l2 ? input.l2 : source == .r2 ? input.r2 : input.buttons.contains(source.bit) ? 255 : 0
            let target = self[source]
            switch target {
            case .l2: out.l2 = max(out.l2, level)
            case .r2: out.r2 = max(out.r2, level)
            case .unassigned: break
            default: if level >= (source.isTrigger ? 48 : 1) { out.buttons.insert(target.bit) }
            }
        }
        return out
    }

    static func stored(_ defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: key), let map = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return map
    }
    func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
