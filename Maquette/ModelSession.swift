import Foundation
import Observation

/// A single open request owns all publications, including partial results. A
/// cancelled load can never write into the replacement document's state.
@Observable final class ModelSession: Identifiable {
    let url: URL
    private(set) var scene: BuildingScene?
    private(set) var status: LocalizedStringResource? = "Opening model…"
    private(set) var failure: String?
    private(set) var groundTime: Duration?
    private(set) var totalTime: Duration?

    init(_ url: URL) { self.url = url }

    func load() async {
        do {
            try await prepare()
        } catch {
            guard !Task.isCancelled else { return }
            status = nil
            failure = error.localizedDescription
        }
    }

    func prepare(afterStage: ((Building.Stage, BuildingScene) throws -> Void)? = nil) async throws {
        let start = ContinuousClock.now
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let daylight = Daylight.environment
        let manifest = try await BuildingLoader.manifest(at: url)
        try Task.checkCancellation()
        for stage in manifest.openingStages {
            switch stage.id {
            case "ground", "rim": status = "Loading terrain…"
            case "exterior": status = "Loading exterior…"
            case "neighborhood": status = "Loading neighborhood…"
            case "surround": status = "Loading surrounding terrain…"
            case "plants": status = "Loading vegetation…"
            default: status = "Loading building details…"
            }
            let asset = try await BuildingLoader.asset(stage, at: url)
            try Task.checkCancellation()
            #if MAQUETTE_PROFILE
            print("import", stage.id, "peak", FrameMeter.footprint(peak: true) ?? 0)
            #endif
            let model: BuildingScene
            if let scene {
                model = scene
            } else {
                let environment = try await daylight.value
                try Task.checkCancellation()
                model = try BuildingScene(manifest.opening, environment: environment, floors: manifest.floors ?? [],
                                          hasSurround: manifest.stages.contains { $0.id == "surround" })
            }
            try autoreleasepool { try model.attach(asset, stage: stage) }
            if stage.id == "ground" { groundTime = .now - start }
            if scene == nil { scene = model }
            try afterStage?(stage, model)
        }
        totalTime = .now - start
        status = nil
    }
}
