// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI

struct ControllerMappingView: View {
    @State private var mapping = ControllerMapping.stored()

    var body: some View {
        DisclosureGroup("Button mapping") {
            Toggle("Remap controller buttons", isOn: $mapping.enabled)
            Text("The PS button, sticks, touch positions and motion stay unchanged.")
                .font(.callout).foregroundStyle(.secondary)
            Group {
                HStack {
                    Button("Swap Cross and Circle") {
                        let cross = mapping[.cross]
                        mapping[.cross] = mapping[.circle]
                        mapping[.circle] = cross
                    }
                    Spacer()
                    Button("Reset Mapping") { mapping = ControllerMapping() }
                }
                ForEach(ControllerMapping.sources) { source in
                    Picker(source.title, selection: Binding(get: { mapping[source] }, set: { mapping[source] = $0 })) {
                        ForEach(ControllerMapping.Control.allCases) { Text($0.title).tag($0) }
                    }
                    .accessibilityLabel("Map \(source.title) to")
                }
            }
            .disabled(!mapping.enabled)
        }
        .onChange(of: mapping) { mapping.save() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            let saved = ControllerMapping.stored()
            if saved != mapping { mapping = saved }
        }
    }
}
