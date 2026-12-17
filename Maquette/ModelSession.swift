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
    private var deferredInterior: Building.Stage?
    private var interiorLoad: Task<Void, Never>?
    private var requestID: UUID?
    private var waiters: [UUID: CheckedContinuation<Void, Error>] = [:]

    #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
    var holdInteriorForTest = false
    var waiterCount: Int { waiters.count }
    private(set) var importCount = 0
    #endif

    // One session-owned import. A caller cancels only its own wait. The last
    // departure cancels the import; an old completion cannot finish a retry.
    func loadInterior() async throws {
        try Task.checkCancellation()
        guard let stage = deferredInterior, let scene else { return }
        let token = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiters[token] = continuation
                guard interiorLoad == nil else { return }
                requestID = token
                interiorLoad = Task { [url] in
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
                        importCount += 1
                        while holdInteriorForTest { try await Task.sleep(for: .milliseconds(2)) }
                        #endif
                        let asset = try await BuildingLoader.asset(stage, at: url)
                        try Task.checkCancellation()
                        guard requestID == token else { return }
                        try autoreleasepool { try scene.attach(asset, stage: stage) }
                        deferredInterior = nil
                        finish(.success(()))
                    } catch {
                        if requestID == token { finish(.failure(error)) }
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancelWaiter(token) }
        }
        try Task.checkCancellation()
    }

    private func cancelWaiter(_ token: UUID) {
        guard let waiter = waiters.removeValue(forKey: token) else { return }
        waiter.resume(throwing: CancellationError())
        if waiters.isEmpty {
            requestID = nil
            interiorLoad?.cancel()
            interiorLoad = nil
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        let pending = waiters
        waiters.removeAll()
        requestID = nil
        interiorLoad = nil
        for waiter in pending.values { waiter.resume(with: result) }
    }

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
        deferredInterior = manifest.stages.first { $0.id == "interior" }
        totalTime = .now - start
        status = nil
    }
}
