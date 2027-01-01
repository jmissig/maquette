import Foundation
import MetalSprockets
import QuartzCore
import SceneSprockets
import SwiftUI
import Synchronization
import UniformTypeIdentifiers

/// The callbacks can outlive the view. Keep only timing and numeric identifiers,
/// never a scene, drawable, image, model name or document URL.
nonisolated final class FloorLog: Sendable {
    struct Event: Codable {
        let seconds: Double
        let kind: String
        var floor: Int?
        var structure: Int?
        var renderStructure: Int?
        var frame: UInt64?
        var serial: UInt64?
        var drawable: Int?
        var gpuSeconds: Double?
        var presentedSeconds: Double?
    }

    struct Report: Codable {
        let version: String
        let build: String
        let system: String
        var events: [Event] = []
        var dropped = 0
    }

    let start = CACurrentMediaTime()
    private let report = Mutex(Report(
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
        build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?",
        system: ProcessInfo.processInfo.operatingSystemVersionString
    ))

    func append(_ event: Event) {
        report.withLock { value in
            if value.events.count < 24000 { value.events.append(event) }
            else { value.dropped += 1 }
        }
    }

    func snapshot() -> Report { report.withLock { $0 } }
}

struct FloorTrace {
    let log = FloorLog()
    private let vertex: VertexShader
    private let fragment: FragmentShader

    init(scene: BuildingScene) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw PackageIssue("Metal unavailable.") }
        let library = try ShaderLibrary(bundle: .main, device: device)
        vertex = try library.maquetteTraceVertex
        fragment = try library.maquetteTraceFragment
        mark("start", scene: scene)
    }

    private func ordinal(_ scene: BuildingScene, _ floor: Building.Floor?) -> Int {
        guard let floor, let index = scene.floors.firstIndex(of: floor) else { return 0 }
        return index + 1
    }

    func mark(_ kind: String, scene: BuildingScene, requested: Building.Floor? = nil) {
        log.append(.init(seconds: CACurrentMediaTime() - log.start, kind: kind,
                         floor: ordinal(scene, requested ?? scene.selectedFloor),
                         structure: scene.graph.revision.structure))
    }

    func stamp(scene: BuildingScene, context: RenderContext, size: SIMD2<Float>) -> AnyElement {
        Stamp(log: log, vertex: vertex, fragment: fragment, size: size,
              floor: ordinal(scene, scene.selectedFloor), structure: scene.graph.revision.structure,
              renderStructure: context.revision.structure).eraseToAnyElement()
    }

    private nonisolated struct Stamp: Element {
        @MSEnvironment(\.currentDrawable) var drawable
        @MSEnvironment(\.submissionIndex) var submission
        let log: FloorLog
        let vertex: VertexShader
        let fragment: FragmentShader
        let size: SIMD2<Float>
        let floor: Int
        let structure: Int
        let renderStructure: Int

        var body: some Element {
            get throws {
                let target = drawable
                let frame = submission
                let digits = SIMD2(UInt32(floor % 100), UInt32(frame % 10000))
                return try RenderPipeline(label: "Floor trace", vertexShader: vertex, fragmentShader: fragment) {
                    Draw { encoder in
                        encoder.drawPrimitives(primitiveType: .triangleStrip, vertexStart: 0, vertexCount: 4)
                    }
                    .parameter("viewport", value: size)
                    .parameter("digits", value: digits)
                }
                .depthCompare(function: .always, writes: false)
                .onSubmissionCommitted { [log, floor, structure, renderStructure] serial in
                    log.append(.init(seconds: CACurrentMediaTime() - log.start, kind: "submit",
                                     floor: floor, structure: structure, renderStructure: renderStructure,
                                     frame: frame, serial: serial, drawable: target?.drawableID))
                    target?.addPresentedHandler { drawable in
                        let time = drawable.presentedTime
                        log.append(.init(seconds: CACurrentMediaTime() - log.start, kind: "presentation",
                                         frame: frame, serial: serial, drawable: drawable.drawableID,
                                         presentedSeconds: time > 0 ? time - log.start : nil))
                    }
                }
                .onCommandBufferCompleted { [log] result in
                    log.append(.init(seconds: CACurrentMediaTime() - log.start,
                                     kind: result.isSuccess ? "complete" : "failed",
                                     frame: frame, gpuSeconds: result.gpuDuration))
                }
            }
        }
    }
}

nonisolated struct TraceDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let report: FloorLog.Report

    init(_ report: FloorLog.Report) { self.report = report }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        report = try JSONDecoder().decode(FloorLog.Report.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(regularFileWithContents: JSONEncoder().encode(report))
    }
}

struct FloorTraceMenu: View {
    let session: ModelSession
    @State private var document: TraceDocument?
    @State private var exporting = false
    @State private var failure: String?

    var body: some View {
        Menu("Floor Trace", systemImage: session.floorTrace == nil ? "waveform.path.ecg" : "record.circle") {
            if session.floorTrace != nil {
                Button("Stop and Save Trace…", systemImage: "stop.circle") {
                    if let report = session.stopTrace() {
                        document = TraceDocument(report)
                        exporting = true
                    }
                }
            } else {
                Button("Start Floor Trace", systemImage: "record.circle") {
                    do { try session.startTrace() }
                    catch { failure = error.localizedDescription }
                }
                if document != nil {
                    Button("Save Last Trace Again…", systemImage: "square.and.arrow.up") { exporting = true }
                }
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "Maquette-Floor-Trace-\(Int(Date.now.timeIntervalSince1970))") { result in
            if case .failure(let error) = result { failure = error.localizedDescription }
        }
        .alert("Floor Trace Error", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {} message: { Text(failure ?? "") }
    }
}
