import Foundation
import Metal
import MetalSprockets
import MetalSprocketsPBR
import SceneSprockets
import SceneSprocketsPBR
import Synchronization

/// SceneSprockets owns the depth targets and the light matrices. Its single
/// directional slice fits the scene bounds, not the camera frustum. Replaying
/// depth into its current slot keeps glass, sections and all PBR passes on
/// exactly the same sampling path, including camera-relative coordinates.
final class StaticShadows {
    struct Frame {
        let renderers: [any MaterialRenderer]
        let shadows: Shadows?
        var reused = false
    }

    #if MAQUETTE_PROFILE
    var completedReplays: Int {
        (current?.renderers.first as? ReplayRenderer<StablePBRRenderer>)?.replay.counter.value.withLock { $0 } ?? 0
    }
    #endif
    private let pbr: StablePBRRenderer
    private let resident: ResidentRenderer
    private var revision: SceneGraph.Revision?
    private var recording: ShadowRecording?
    private var current: Frame?

    init(pbr: StablePBRRenderer, resident: ResidentRenderer) {
        self.pbr = pbr
        self.resident = resident
    }

    private func settings() -> Shadows {
        Shadows(intensity: 0.88, color: [0.06, 0.09, 0.15], softness: 3)
    }

    func frame(graph: SceneGraph, moving: Bool, cut: CutMask?) -> Frame {
        if revision != graph.revision {
            revision = graph.revision
            recording = nil
            current = nil
        }
        if moving {
            var surfaces = pbr
            var solids = resident
            surfaces.cut = cut
            solids.cut = cut
            return Frame(renderers: [surfaces, solids], shadows: nil)
        }
        if let current, recording == nil { return current }
        if let recording, let saved = recording.completed.withLock({ $0 }),
           let replay = ShadowReplay(saved: saved) {
            // Never bind the source ring as a render target for a cache hit.
            // Drop the old ring; the saved slice and in-flight work retain
            // their own textures. Late completions belong to the old recording.
            let frame = Frame(renderers: [ReplayRenderer(pbr, replay), ReplayRenderer(resident, replay)],
                              shadows: settings(), reused: true)
            self.recording = nil
            current = frame
            return frame
        }
        if let current { return current }

        let presentation = graph.presentation()
        let frame: Frame
        if Self.canCache(presentation), let caster = presentation.meshes.first(where: { $0.castsShadow }) {
            let recording = ShadowRecording(revision: graph.revision,
                                            owner: ObjectIdentifier(type(of: caster.material)))
            self.recording = recording
            frame = Frame(renderers: [ShadowRenderer(pbr, recording), ShadowRenderer(resident, recording)],
                          shadows: settings())
        } else {
            frame = Frame(renderers: [pbr, resident], shadows: settings())
        }
        current = frame
        return frame
    }

    private static func canCache(_ scene: SceneGraph.Presentation) -> Bool {
        #if MAQUETTE_PROFILE
        if ProcessInfo.processInfo.environment["MAQUETTE_NO_CACHE"] == "1" { return false }
        #endif
        guard scene.lights.count == 1, let sun = scene.lights.first?.light,
              sun.type == .directional, sun.castsShadow, sun.shadowSettings == nil else { return false }
        return scene.meshes.allSatisfy {
            $0.skin == nil && $0.morphTargets.isEmpty && $0.levelsOfDetail.isEmpty
        }
    }
}

private nonisolated final class ShadowRecording: Sendable {
    struct Saved: Sendable {
        let shadows: PBRShadows
        let owner: ObjectIdentifier
    }
    let revision: SceneGraph.Revision
    let owner: ObjectIdentifier
    let completed = Mutex<Saved?>(nil)

    init(revision: SceneGraph.Revision, owner: ObjectIdentifier) {
        self.revision = revision
        self.owner = owner
    }
}

private nonisolated struct RecordDepth: Element {
    let content: AnyElement
    let sampling: Shadows.Sampling
    let recording: ShadowRecording
    @MSEnvironment(\.submissionIndex) private var index

    init(_ content: AnyElement, _ sampling: Shadows.Sampling, _ recording: ShadowRecording) {
        self.content = content
        self.sampling = sampling
        self.recording = recording
    }

    var body: some Element {
        let saved = ShadowRecording.Saved(shadows: sampling.pbrShadows(submissionIndex: index), owner: recording.owner)
        content.onCommandBufferCompleted { [recording] result in
            guard result.isSuccess else { return }
            recording.completed.withLock { if $0 == nil { $0 = saved } }
        }
    }
}

private nonisolated class ShadowRenderer<Base: MaterialRenderer>: MaterialRenderer, Equatable {
    let base: Base
    let recording: ShadowRecording?
    init(_ base: Base, _ recording: ShadowRecording?) {
        self.base = base
        self.recording = recording
    }

    static func == (lhs: ShadowRenderer, rhs: ShadowRenderer) -> Bool { lhs === rhs }
    var materialType: any SceneMaterial.Type { base.materialType }

    func makeElement(entries: [SceneGraph.MeshEntry], context: RenderContext) throws -> AnyElement {
        let element = try base.makeElement(entries: entries, context: context)
        guard let recording, recording.owner == ObjectIdentifier(materialType),
              context.revision == recording.revision, !context.outputIsLinear,
              let sampling = context.shadow, sampling.shadowMap.lightViewProjectionMatrices.count == 1
        else { return element }
        return RecordDepth(element, sampling, recording).eraseToAnyElement()
    }
}

extension ShadowRenderer: PrePassRenderer where Base: PrePassRenderer {
    nonisolated func makePrePassElement(entries: [SceneGraph.MeshEntry], context: RenderContext,
                                       viewSize: (width: Int, height: Int),
                                       otherOpaqueContent: () throws -> AnyElement?) throws -> AnyElement? {
        try base.makePrePassElement(entries: entries, context: context, viewSize: viewSize,
                                    otherOpaqueContent: otherOpaqueContent)
    }
}

extension ShadowRenderer: BackgroundRenderer where Base: BackgroundRenderer {
    nonisolated func makeBackgroundElement(context: RenderContext) throws -> AnyElement? {
        try base.makeBackgroundElement(context: context)
    }
}

private nonisolated struct ShadowReplay {
    #if MAQUETTE_PROFILE
    final class Counter: Sendable {
        let value = Mutex(0)
    }
    let counter = Counter()
    #endif
    let saved: ShadowRecording.Saved
    let vertex: VertexShader
    let fragment: FragmentShader

    init?(saved: ShadowRecording.Saved) {
        guard let library = try? ShaderLibrary(bundle: .main, device: saved.shadows.map.device),
              let vertex: VertexShader = try? library.maquetteShadowTriangle,
              let fragment: FragmentShader = try? library.maquetteShadowDepth else { return nil }
        self.saved = saved
        self.vertex = vertex
        self.fragment = fragment
    }
}

private nonisolated final class ReplayRenderer<Base: MaterialRenderer>: ShadowRenderer<Base>, ShadowCasterRenderer {
    let replay: ShadowReplay
    init(_ base: Base, _ replay: ShadowReplay) {
        self.replay = replay
        super.init(base, nil)
    }

    func makeShadowCasterElement(entries: [SceneGraph.MeshEntry], context: ShadowCasterContext) throws -> AnyElement {
        // The original map includes every family. Replay it once, not once per material.
        guard ObjectIdentifier(materialType) == replay.saved.owner else { return EmptyElement().eraseToAnyElement() }
        let pipeline = try RenderPipeline(label: "Reuse static daylight depth", vertexShader: replay.vertex,
                                  fragmentShader: replay.fragment) {
            Draw(.triangle, vertexCount: 3)
                .parameter("savedDepth", texture: replay.saved.shadows.map)
        }
        #if MAQUETTE_PROFILE
        return pipeline.onCommandBufferCompleted { [counter = replay.counter] result in
            if result.isSuccess { counter.value.withLock { $0 += 1 } }
        }.eraseToAnyElement()
        #else
        return pipeline.eraseToAnyElement()
        #endif
    }
}
