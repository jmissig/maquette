import Foundation
import Observation
import CoreGraphics

private extension OrbitCamera {
    mutating func visit(_ location: Building.Location) {
        visit(eye: location.eye, target: location.target, verticalFOV: location.verticalFOV ?? 60,
              lookInPlace: location.navigation == .look, span: location.span)
    }
}

/// Work units: read, verify/parse GLB, decode, then prepare and attach.
/// Weight by uncompressed geometry size, not time or cloud transfer bytes.
@Observable final class GeometryProgress {
    private let total: Double
    private var completed = 0.0
    private(set) var fraction = 0.0

    init(_ stages: [Building.Stage]) {
        total = max(1, stages.reduce(0.0) { $0 + Double($1.byteCount) })
    }

    func reporter(for stage: Building.Stage) -> @Sendable (Double) -> Void {
        let start = completed, size = Double(stage.byteCount)
        return { [weak self] part in
            Task { @MainActor in
                guard let self else { return }
                // GPU access may retry, and a report can arrive after attachment.
                self.fraction = max(self.fraction, (start + size * part) / self.total)
            }
        }
    }

    func attached(_ stage: Building.Stage) {
        completed += Double(stage.byteCount)
        fraction = min(1, completed / total)
    }
}

/// A single open request owns all publications, including partial results. A
/// cancelled load can never write into the replacement document's state.
@Observable final class ModelSession: Identifiable {
    let url: URL
    var controlsHidden = false
    #if os(iOS)
    var windowActive = true
    #endif
    private var revision: Data?
    private var restoring: ViewerState?
    private var loading = false

    // UIApplication can be active for a different iPad window.
    private func waitForWindow() async throws {
        #if os(iOS)
        while !windowActive { try await Task.sleep(for: .milliseconds(100)) }
        #endif
        try await GPUAccess.waitUntilActive()
    }

    var viewerState: ViewerState? {
        guard let scene else { return restoring }
        return ViewerState(camera: scene.framing.savedPose, floor: displayedFloor?.id,
                           lighting: scene.sunlight.mode.rawValue, time: scene.sunlight.fraction,
                           controlsHidden: controlsHidden, locationID: location?.id,
                           previousCamera: previousCamera?.savedPose)
    }

    // Revalidate a complete document after backgrounding, not every interruption.
    // Keep the live model usable if a provider is offline or mid-replacement.
    func changedOnDisk() async throws -> Bool {
        guard let revision, totalTime != nil else { return false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try await BuildingLoader.manifest(at: url).revision != revision
    }

    private(set) var scene: BuildingScene?
    private(set) var preview: CGImage?
    private(set) var transferFraction: Double?
    private(set) var openingProgress: GeometryProgress?
    private(set) var floorProgress: GeometryProgress?

    func firstFrame() {
        if preview != nil { preview = nil }
    }

    private(set) var status: LocalizedStringResource? = "Opening model…"
    private(set) var failure: String?
    private(set) var groundTime: Duration?
    private(set) var totalTime: Duration?
    private var deferredInterior: Building.Stage?
    private var interiorLoad: Task<Void, Never>?
    private var requestID: UUID?
    private var waiters: [UUID: CheckedContinuation<Void, Error>] = [:]
    private var buildingReady = false
    private var pendingFloor: Building.Floor?
    private(set) var floorRequest: UUID?
    private(set) var floorFailure: String?
    private var failedFloor: Building.Floor?

    var displayedFloor: Building.Floor? { pendingFloor ?? scene?.selectedFloor }

    private(set) var locations: [Building.Location] = []
    private(set) var location: Building.Location?
    private var previousCamera: OrbitCamera?
    private var lastLocationID: String?

    func enterLocations() {
        if let next = locations.first(where: { $0.id == lastLocationID }) ?? locations.first {
            selectLocation(next)
        }
    }

    func stopFlight() {
        scene?.demand.advanceCamera = nil
    }

    @ObservationIgnored private var movementKeys: Set<Character> = []

    func stopWalking() {
        movementKeys.removeAll()
        scene?.demand.walk = nil
    }

    func movementKey(_ key: Character, down: Bool) {
        guard let scene, scene.framing.mode == .perspective else { return }
        if down {
            stopFlight()
            movementKeys.insert(key)
        } else {
            movementKeys.remove(key)
        }
        func held(_ key: Character) -> Float { movementKeys.contains(key) ? 1 : 0 }
        let direction = SIMD2(held("d") - held("a"), held("w") - held("s"))
        let up = held("e") - held("q")
        guard direction != .zero || up != 0 else {
            scene.demand.walk = nil
            return
        }
        // Follow the live heading while dragging. Bound the first frame after an idle display.
        scene.demand.walk = { [weak scene] delta in
            scene?.framing.walk(direction, up: up, metres: 2 * min(delta, 0.05))
        }
        scene.demand.invalidate()
    }

    func selectLocation(_ next: Building.Location, reduceMotion: Bool = false) {
        guard let scene, let floor = scene.floors.first(where: { $0.id == next.floor }) ?? scene.floors.first else { return }
        stopFlight()
        stopWalking()
        let fly = !reduceMotion && location != nil && displayedFloor?.cutY == nil && floor.cutY == nil
        if location == nil { previousCamera = scene.framing }
        location = next
        lastLocationID = next.id
        var camera = scene.initialCamera
        camera.visit(next)
        requestFloor(floor)
        guard fly, let flight = OrbitCamera.Flight(from: scene.framing, to: camera) else {
            scene.framing = camera
            return
        }
        var elapsed: Float = 0
        scene.demand.advanceCamera = { [weak scene] delta in
            guard let scene else { return false }
            elapsed += delta
            scene.framing = flight.camera(at: elapsed)
            return elapsed < flight.duration
        }
        scene.demand.invalidate()
    }

    func selectFloor(_ floor: Building.Floor) {
        guard let scene, scene.floors.contains(floor) else { return }
        stopFlight()
        stopWalking()
        if let previousCamera { scene.framing = previousCamera }
        previousCamera = nil
        location = nil
        requestFloor(floor)
    }

    func changeMode(_ mode: CameraMode) {
        stopFlight()
        stopWalking()
        if scene?.framing.mode == .iso, mode == .perspective, let roof = scene?.floors.first {
            requestFloor(roof)
        }
        if !mode.hasDepth, location != nil, let displayedFloor { selectFloor(displayedFloor) }
        scene?.framing.mode = mode
    }

    func resetFraming() {
        stopWalking()
        guard let scene else { return }
        if location != nil, let floor = scene.floors.first { selectFloor(floor) }
        scene.framing = scene.initialCamera
    }

    private func requestFloor(_ floor: Building.Floor) {
        guard let scene, scene.floors.contains(floor) else { return }
        // Don't refine the opening pivot from a partially sliced building.
        guard buildingReady else {
            pendingFloor = floor
            return
        }
        // Keep the last complete view while the room skin loads. The picker
        // tracks the latest request; don't draw a sliced exterior in between.
        if floor.cutY != nil, deferredInterior != nil {
            pendingFloor = floor
            floorFailure = nil
            failedFloor = nil
            if floorRequest == nil { floorRequest = UUID() }
            return
        }
        pendingFloor = nil
        floorRequest = nil
        scene.selectFloor(floor)
        failedFloor = scene.sectionError == nil ? nil : floor
        floorFailure = scene.sectionError
    }

    func retryFloor() {
        if let floor = failedFloor ?? scene?.selectedFloor { requestFloor(floor) }
    }

    func fulfillFloorRequest(_ id: UUID) async {
        guard floorRequest == id else { return }
        do {
            try await loadInterior()
            guard !Task.isCancelled, floorRequest == id else { return }
            if let pendingFloor { requestFloor(pendingFloor) }
        } catch {
            guard floorRequest == id else { return }
            if !Task.isCancelled {
                failedFloor = pendingFloor
                floorFailure = error.localizedDescription
            }
            pendingFloor = nil
        }
        if floorRequest == id { floorRequest = nil }
    }

    #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
    var holdInteriorForTest = false
    var failInteriorForTest = false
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
                let progress = GeometryProgress([stage])
                floorProgress = progress
                let report = progress.reporter(for: stage)
                interiorLoad = Task { [url] in
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
                        importCount += 1
                        if failInteriorForTest { throw PackageIssue("Simulated interior failure.") }
                        while holdInteriorForTest { try await Task.sleep(for: .milliseconds(2)) }
                        #endif
                        try await waitForWindow()
                        let asset = try await GPUAccess.prepare { [url] in
                            try await BuildingLoader.asset(stage, at: url, progress: report)
                        }
                        try await waitForWindow()
                        guard requestID == token else { return }
                        try autoreleasepool { try scene.attach(asset, stage: stage) }
                        progress.attached(stage)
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
            floorProgress = nil
            interiorLoad?.cancel()
            interiorLoad = nil
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        floorProgress = nil
        let pending = waiters
        waiters.removeAll()
        requestID = nil
        interiorLoad = nil
        for waiter in pending.values { waiter.resume(with: result) }
    }

    init(_ url: URL, restoring state: ViewerState? = nil) {
        self.url = url
        restoring = state
        controlsHidden = state?.controlsHidden ?? false
    }

    func load() async {
        guard !loading, totalTime == nil, failure == nil else { return }
        loading = true
        defer {
            loading = false
            if scene == nil { preview = nil }
            openingProgress = nil
        }
        do {
            try await prepare()
        } catch {
            guard !Task.isCancelled else { return }
            status = nil
            failure = error.localizedDescription
            pendingFloor = nil
            buildingReady = true
        }
    }

    func prepare(afterStage: ((Building.Stage, BuildingScene) throws -> Void)? = nil) async throws {
        let start = ContinuousClock.now
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let availability = await BuildingLoader.availability(at: url)
        status = availability.status
        let source = try await BuildingLoader.manifest(at: url) { [weak self] fraction in
            self?.transferFraction = fraction
            if fraction != nil {
                self?.status = availability.iCloud ? "Downloading from iCloud…" : "Downloading model…"
            } else {
                self?.status = availability.status
            }
        }
        status = "Preparing model…"
        let manifest = source.model
        revision = source.revision
        if let digest = manifest.preview {
            let image = await BuildingLoader.preview(digest, at: url)
            try Task.checkCancellation()
            preview = image
        }
        let stages = manifest.openingStages
        let progress = GeometryProgress(stages)
        openingProgress = progress
        try await waitForWindow()
        async let daylight = Daylight.environment()
        async let skybox = GPUAccess.prepare { [url] in try await BuildingLoader.skybox(manifest, at: url) }
        let lastBuilding = stages.last { $0.id == "shared" || $0.id == "exterior" }
        for stage in stages {
            switch stage.id {
            case "ground", "rim": status = "Loading terrain…"
            case "exterior": status = "Loading exterior…"
            case "neighborhood": status = "Loading neighborhood…"
            case "surround": status = "Loading surrounding terrain…"
            case "plants": status = "Loading vegetation…"
            default: status = "Loading building details…"
            }
            try await waitForWindow()
            let report = progress.reporter(for: stage)
            let asset = try await GPUAccess.prepare { [url] in
                try await BuildingLoader.asset(stage, at: url, progress: report)
            }
            try await waitForWindow()
            #if MAQUETTE_PROFILE
            print("import", stage.id, "peak", FrameMeter.footprint(peak: true) ?? 0)
            #endif
            let model: BuildingScene
            if let scene {
                model = scene
            } else {
                let environment = try await daylight
                let panorama = try await skybox
                try await waitForWindow()
                locations = manifest.locations ?? []
                var floors = manifest.floors ?? []
                if floors.isEmpty && !locations.isEmpty {
                    floors = [Building.Floor(id: "", label: String(localized: "Model"), cutY: nil)]
                }
                model = try BuildingScene(manifest.opening, environment: environment, floors: floors,
                                          hasSurround: manifest.stages.contains { $0.id == "surround" }, solar: manifest.solar,
                                          skybox: panorama, cutaway: manifest.cutaway, choices: manifest.choices ?? [])
            }
            try autoreleasepool { try model.attach(asset, stage: stage) }
            progress.attached(stage)
            if stage.id == "ground" { groundTime = .now - start }
            if scene == nil {
                if let state = restoring {
                    var camera = model.framing
                    if let saved = locations.first(where: { $0.id == state.locationID }) {
                        var previous = model.initialCamera
                        if let pose = state.previousCamera { previous.restore(pose) }
                        previousCamera = previous
                        location = saved
                        lastLocationID = saved.id
                        camera.visit(saved)
                    }
                    if state.locationID == nil || location != nil { camera.restore(state.camera) }
                    model.framing = camera
                    var light = Sunlight(mode: Sunlight.Mode(rawValue: state.lighting) ?? .overcast)
                    light.fraction = state.time
                    model.setSunlight(light)
                    pendingFloor = model.floors.first { $0.id == state.floor }
                    restoring = nil
                }
                scene = model
            }
            if stage.resourceID == lastBuilding?.resourceID {
                deferredInterior = manifest.stages.first { $0.id == "interior" }
                buildingReady = true
                if let pendingFloor { requestFloor(pendingFloor) }
            }
            try afterStage?(stage, model)
        }
        totalTime = .now - start
        status = nil
    }
}
