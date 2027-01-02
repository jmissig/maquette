import SwiftUI
import UniformTypeIdentifiers

private extension UTType {
    static let maquette = UTType(exportedAs: "org.yimmi.maquette.document", conformingTo: .data)
}

struct ContentView: View {
    @State private var session: ModelSession?
    #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
    init(reviewing session: ModelSession? = nil) {
        _session = State(initialValue: session)
    }
    #endif
    @State private var pickerError: String?
    @State private var choosing = false
    @State private var showDebug = false
    #if os(iOS)
    @Environment(\.scenePhase) private var phase
    @SceneStorage("modelWindow") private var windowID: String?
    @State private var resume: DocumentResume?
    @State private var needsRestore = true
    @State private var recheck = false
    @State private var request = UUID()
    private struct Activation: Equatable {
        let phase: ScenePhase
        let request: UUID
    }
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        NavigationStack {
            #if os(iOS)
            // Keep the canvas at the root: both edge and full-width back swipes
            // otherwise compete with the model's horizontal gestures.
            if let session {
                document(session)
            } else {
                documents
            }
            #else
            documents
                .navigationDestination(isPresented: Binding(
                    get: { session != nil },
                    set: { if !$0 { returnToDocuments() } }
                )) {
                    if let session { document(session) }
                }
            #endif
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.maquette]) { result in
            switch result {
            case .success(let url): open(url)
            case .failure(let error):
                pickerError = error.localizedDescription
            }
        }
        .onOpenURL { open($0) }
        #if os(iOS)
        .task(id: session?.id) { [session] in
            if let session { await load(session) }
        }
        .onChange(of: phase) { _, next in
            session?.windowActive = next == .active
            if next != .active { saveView() }
            if next == .background { recheck = true }
        }
        .task(id: Activation(phase: phase, request: request)) {
            guard phase == .active else { return }
            if needsRestore {
                await restore()
            } else if recheck, let session {
                await refresh(session)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            guard phase == .background, session?.totalTime != nil, resume != nil else { return }
            saveView()
            session = nil
            needsRestore = true
        }
        #else
        .task(id: session?.id) { [session] in await session?.load() }
        #endif
        .alert("Couldn’t Open Model", isPresented: Binding(
            get: { session != nil && pickerError != nil },
            set: { if !$0 { pickerError = nil } }
        )) {} message: { Text(pickerError ?? "") }
    }

    private var documents: some View {
        ContentUnavailableView {
            Label("Pocket Maquette", systemImage: "house.lodge.fill")
        } description: {
            Text(pickerError ?? String(localized: "Choose a .maquette model to explore."))
        } actions: {
            #if os(iOS)
            if resume != nil, !needsRestore {
                Button("Reopen Last Model") {
                    resume?.automatic = true
                    needsRestore = true
                    request = UUID()
                }
            }
            #endif
            openButton.buttonStyle(.borderedProminent)
        }
        .navigationTitle("Documents")
    }

    private func returnToDocuments() {
        close()
        choosing = true
    }

    private func document(_ session: ModelSession) -> some View {
        let name = session.url.deletingPathExtension().lastPathComponent
        return ZStack {
            if let scene = session.scene {
                ModelSurface(scene: scene, session: session, showDebug: showDebug)
            } else if let failure = session.failure {
                ContentUnavailableView {
                    Label("Couldn’t Open Model", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(failure)
                } actions: {
                    Button("Retry") { open(session.url) }
                    openButton
                }
            }
            if session.failure == nil {
                ModelPlaceholder(image: session.preview)
                    .allowsHitTesting(false)
            }
        }
        .id(session.id)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: session.scene == nil && session.preview == nil ? .center : .top) {
            loadingStatus(session)
        }
        #if os(iOS)
        .navigationDocument(session.url)
        .toolbarRole(.editor)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("Back to Documents", systemImage: "chevron.backward", action: returnToDocuments)
                    .labelStyle(.iconOnly)
                    .keyboardShortcut("[", modifiers: .command)
            }
            ToolbarItem(placement: .topBarLeading) {
                if sizeClass == .compact {
                    Menu(name, systemImage: "doc") {
                        Section(name) { openButton }
                    }
                } else {
                    Menu(name) { openButton }
                }
            }
        }
        #else
        .navigationTitle(name)
        .navigationDocument(session.url)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle("Debug Statistics", systemImage: "ladybug", isOn: $showDebug)
                    .help("Show or hide performance statistics")
                    .keyboardShortcut("d", modifiers: [.command, .shift])
            }
        }
    }

    @ViewBuilder private func loadingStatus(_ session: ModelSession) -> some View {
        if let failure = session.floorFailure {
            VStack {
                Label(failure, systemImage: "exclamationmark.triangle")
                Button("Retry Floor", systemImage: "arrow.clockwise") { session.retryFloor() }
            }
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding()
        } else if session.floorRequest != nil {
            LoadingPanel(label: "Loading interior…", progress: session.floorProgress)
        } else if let status = session.status {
            LoadingPanel(label: status, progress: session.openingProgress)
        } else if session.scene != nil, let failure = session.failure {
            VStack {
                Label(failure, systemImage: "exclamationmark.triangle")
                Button("Reload Model", systemImage: "arrow.clockwise") { open(session.url) }
            }
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding()
        }
    }

    private var openButton: some View {
        Button("Open Model…", systemImage: "folder") { choosing = true }
            .keyboardShortcut("o")
    }

    private func open(_ url: URL) {
        pickerError = nil
        #if os(iOS)
        choosing = false
        needsRestore = false
        recheck = false
        let same = session?.url == url
        if same, session?.failure == nil {
            recheck = true
            request = UUID()
            return
        }
        let view = same ? session?.viewerState : nil
        if !same {
            resume = nil
            persist()
        }
        session = ModelSession(url, restoring: view)
        #else
        session = ModelSession(url)
        #endif
    }

    private func close() {
        #if os(iOS)
        needsRestore = false
        recheck = false
        resume = nil
        persist()
        #endif
        session = nil
        pickerError = nil
    }

    #if os(iOS)
    private var store: DocumentResume.Store {
        // Phones have one viewer even on a fresh launch. A new iPad window
        // must never adopt the document of an unrelated window.
        let slot: UUID
        if UIApplication.shared.supportsMultipleScenes {
            slot = windowID.flatMap(UUID.init(uuidString:)) ?? UUID()
            if windowID != slot.uuidString { windowID = slot.uuidString }
        } else {
            slot = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
        }
        return .init(directory: URL.applicationSupportDirectory.appending(path: "ViewerWindows"), slot: slot)
    }

    private func persist() {
        do { try store.write(resume) }
        catch { print("Could not save viewer state:", error.localizedDescription) }
    }

    private func saveView() {
        guard let view = session?.viewerState, let resume, view != resume.view else { return }
        self.resume?.view = view
        persist()
    }

    private func load(_ current: ModelSession) async {
        current.windowActive = phase == .active
        let bookmark = try? await DocumentResume.bookmark(for: current.url)
        guard !Task.isCancelled, current === session else { return }
        if let bookmark {
            resume = DocumentResume(bookmark: bookmark, view: current.viewerState, automatic: false)
            persist()
        }
        await current.load()
        guard !Task.isCancelled, current === session, resume != nil else { return }
        resume?.view = current.viewerState
        resume?.automatic = current.totalTime != nil
        persist()
    }

    private func restore() async {
        do {
            if resume == nil { resume = try store.read() }
            guard let record = resume, record.automatic else {
                needsRestore = false
                return
            }
            let url = try await record.resolve()
            guard !Task.isCancelled, session == nil, resume == record else { return }
            guard !choosing else {
                needsRestore = false
                return
            }
            needsRestore = false
            recheck = false
            pickerError = nil
            // Require an explicit retry if we die during this automatic load.
            resume?.automatic = false
            persist()
            session = ModelSession(url, restoring: record.view)
        } catch {
            guard !Task.isCancelled, session == nil, needsRestore else { return }
            needsRestore = false
            pickerError = String(localized: "Couldn’t reopen the last model. Check its availability in Files or choose another model.")
        }
    }

    private func refresh(_ current: ModelSession) async {
        let changed = try? await current.changedOnDisk()
        guard !Task.isCancelled, session === current else { return }
        recheck = false
        if changed == true {
            session = ModelSession(current.url, restoring: current.viewerState)
        }
    }
    #endif
}

private struct ModelPlaceholder: View {
    let image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: image != nil)
    }
}

private struct LoadingPanel: View {
    let label: LocalizedStringResource
    let progress: GeometryProgress?

    var body: some View {
        Group {
            if let progress {
                VStack(spacing: 6) {
                    HStack {
                        Text(label)
                        Spacer(minLength: 8)
                        Text(progress.fraction, format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: progress.fraction)
                        .progressViewStyle(.linear)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: 300)
                .accessibilityElement(children: .combine)
            } else {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(label)
                }
            }
        }
        .font(.callout)
        .padding(.horizontal).padding(.vertical, 10)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .padding()
        .allowsHitTesting(false)
    }
}
