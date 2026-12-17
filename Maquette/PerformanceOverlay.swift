import Darwin
#if os(iOS)
import os
#endif
import SceneSprockets
import SwiftUI

@Observable final class FrameMeter {
    private var lastUpdate: ContinuousClock.Instant?
    private(set) var fps: Double?
    private(set) var gpuMilliseconds: Double?
    private(set) var bytes: UInt64?
    #if os(iOS)
    private(set) var headroom: Int?
    #endif
    private(set) var triangles: Int?

    func sample(fps: Double, gpuTime: Double?, graph: SceneGraph) {
        let now = ContinuousClock.now
        if let lastUpdate, now - lastUpdate < .milliseconds(500) { return }
        lastUpdate = now
        self.fps = fps.isFinite && fps > 0 ? fps : nil
        gpuMilliseconds = gpuTime.flatMap { $0.isFinite && $0 > 0 ? $0 * 1000 : nil }
        bytes = Self.footprint()
        #if os(iOS)
        headroom = os_proc_available_memory()
        #endif
        triangles = graph.statistics.triangleCount
    }

    // The kernel writes at most the supplied count of integer_t words into this
    // stack value. The rebound pointer is valid only for the synchronous call.
    static func footprint(peak: Bool = false) -> UInt64? {
        var info = task_vm_info_data_t()
        let words = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.stride
        var count = mach_msg_type_number_t(words)
        let code = withUnsafeMutablePointer(to: &info) { pointer in
            unsafe pointer.withMemoryRebound(to: integer_t.self, capacity: words) { buffer in
                unsafe task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), buffer, &count)
            }
        }
        return code == KERN_SUCCESS ? (peak ? UInt64(clamping: info.ledger_phys_footprint_peak) : info.phys_footprint) : nil
    }
}

struct PerformanceOverlay: View {
    let meter: FrameMeter
    let session: ModelSession

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
            row("FPS", meter.fps?.formatted(.number.precision(.fractionLength(0))))
            row("GPU (ms)", meter.gpuMilliseconds?.formatted(.number.precision(.fractionLength(1))))
            row("App memory", meter.bytes.map { Int64($0).formatted(.byteCount(style: .memory, allowedUnits: .mb)) })
            #if os(iOS)
            row("Headroom", meter.headroom.map { Int64($0).formatted(.byteCount(style: .memory, allowedUnits: .mb)) })
            #endif
            row("Triangles", meter.triangles?.formatted())
            if let time = session.groundTime { row("Terrain ready", seconds(time)) }
            if let time = session.totalTime { row("Model ready", seconds(time)) }
        }
        .font(.caption)
        .monospacedDigit()
        .padding(10)
        .background(.regularMaterial, in: .rect(cornerRadius: 12))
        .padding()
        .allowsHitTesting(false)
    }

    private func seconds(_ time: Duration) -> String {
        time.formatted(.units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: 2)))
    }

    private func row(_ label: LocalizedStringKey, _ value: String?) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value ?? "—").gridColumnAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
