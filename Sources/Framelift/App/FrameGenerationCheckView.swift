// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct FrameGenerationCheckView: View {
    @Binding var regions: [HUDRegion]
    let automatic: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var task: Task<Void, Never>?
    @State private var report: FrameGenerationCheck.Report?
    @State private var raw: CGImage?
    @State private var protected: CGImage?
    @State private var split = 0.5
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Run Built-in Check") { run(nil) }
                Button("Open Recording…", action: openRecording)
                Spacer()
                if task != nil { ProgressView().controlSize(.small).accessibilityLabel("Running frame generation check") }
            }
            .disabled(task != nil)

            if let report {
                HStack(spacing: 18) {
                    metric("Source", String(format: "%.1f fps", report.sourceFPS))
                    metric("Generated on time", String(format: "%.1f fps", report.generatedFPS))
                    metric("Missed frames", "\(report.missedFrames)")
                    metric("Interpolation p95", report.interpolationP95.map { String(format: "%.1f ms", $0) } ?? "Unavailable")
                }
                Text("\(report.width) × \(report.height) · 30 fps replay · No display timing measured")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if let raw {
                comparison(raw)
                HStack {
                    Text("Protected").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $split, in: 0...1).accessibilityLabel("Protected image share")
                    Text("Raw").font(.caption).foregroundStyle(.secondary)
                }
                .disabled(protected == nil)
            } else if task == nil, report == nil {
                Text("Check 1080p frame generation with the built-in clip, or open a Framelift source recording or movie.")
                    .foregroundStyle(.secondary)
            }

            if let message { Text(message).font(.callout).foregroundStyle(.secondary) }

            HStack {
                Text("HUD regions \(regions.count)/\(HUDRegion.limit)").font(.callout)
                Menu("Add Corner Region") {
                    Button("Top Left") { addCorner(x: 0, y: 0) }
                    Button("Top Right") { addCorner(x: 0.8, y: 0) }
                    Button("Bottom Left") { addCorner(x: 0, y: 0.8) }
                    Button("Bottom Right") { addCorner(x: 0.8, y: 0.8) }
                }
                .disabled(regions.count >= HUDRegion.limit)
                Menu("Remove Region") {
                    ForEach(regions.indices, id: \.self) { index in
                        Button("Region \(index + 1)") { regions.remove(at: index) }
                    }
                }
                .disabled(regions.isEmpty)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            if raw != nil {
                Text("Drag on the frame to add a region. Changes apply to generated frames in the next stream.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(width: 620)
        .onDisappear { task?.cancel() }
        .task(id: regions) {
            guard let pair = report?.preview else { return }
            await updateComparison(pair, regions: regions)
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func comparison(_ rawImage: CGImage) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .leading) {
                picture(rawImage, size: size)
                if let protected {
                    picture(protected, size: size)
                        .mask(alignment: .leading) { Rectangle().frame(width: size.width * split) }
                    Rectangle().fill(.white).frame(width: 1).offset(x: size.width * split)
                }
                ForEach(regions.indices, id: \.self) { index in
                    let region = regions[index]
                    Rectangle().strokeBorder(Color.accentColor, lineWidth: 2)
                        .frame(width: size.width * region.width, height: size.height * region.height)
                        .position(x: size.width * (region.x + region.width / 2), y: size.height * (region.y + region.height / 2))
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 6).onEnded { drag in
                guard regions.count < HUDRegion.limit else { return }
                let x1 = max(0, min(1, min(drag.startLocation.x, drag.location.x) / size.width))
                let x2 = max(0, min(1, max(drag.startLocation.x, drag.location.x) / size.width))
                let y1 = max(0, min(1, min(drag.startLocation.y, drag.location.y) / size.height))
                let y2 = max(0, min(1, max(drag.startLocation.y, drag.location.y) / size.height))
                let region = HUDRegion(x: x1, y: y1, width: x2 - x1, height: y2 - y1)
                if region.box != nil { regions.append(region) }
            })
        }
        .aspectRatio(CGFloat(rawImage.width) / CGFloat(rawImage.height), contentMode: .fit)
        .accessibilityLabel("Raw and protected generated frame comparison")
    }

    private func picture(_ image: CGImage, size: CGSize) -> some View {
        Image(decorative: image, scale: 1).resizable().frame(width: size.width, height: size.height)
    }

    private func addCorner(x: Double, y: Double) {
        guard regions.count < HUDRegion.limit else { return }
        let region = HUDRegion(x: x, y: y, width: 0.2, height: 0.2)
        if !regions.contains(region) { regions.append(region) }
    }

    private func openRecording() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Video Recording"
        panel.directoryURL = VideoRecording.root
        panel.allowedContentTypes = [.movie] + ["h265", "h264"].compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url { run(url) }
    }

    private func run(_ url: URL?) {
        report = nil
        raw = nil
        protected = nil
        message = nil
        task = Task {
            defer { task = nil }
            do {
                let result = try await FrameGenerationCheck.run(recording: url)
                try Task.checkCancellation()
                report = result
                if let pair = result.preview {
                    raw = try FrameGenerationCheck.previewImage(pair.generated)
                    await updateComparison(pair, regions: regions)
                } else {
                    message = "Apple frame generation returned no usable frames."
                }
            } catch is CancellationError {
                return
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func updateComparison(_ pair: FrameGenerationCheck.Pair, regions: [HUDRegion]) async {
        do {
            let image = try await FrameGenerationCheck.comparison(pair, automatic: automatic, regions: regions)
            if !Task.isCancelled, regions == self.regions { protected = image }
        } catch {
            if !Task.isCancelled { message = error.localizedDescription }
        }
    }
}
