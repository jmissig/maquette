import SwiftUI
import UniformTypeIdentifiers

private extension UTType {
    static let maquette = UTType(exportedAs: "org.yimmi.maquette.model", conformingTo: .package)
}

struct ContentView: View {
    @State private var session: ModelSession?
    @State private var pickerError: String?
    @State private var choosing = false
    @State private var showDebug = false
    #if os(iOS)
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
                close()
                pickerError = error.localizedDescription
            }
        }
        .onOpenURL { open($0) }
        .task(id: session?.id) { [session] in await session?.load() }
    }

    private var documents: some View {
        ContentUnavailableView {
            Label("Pocket Maquette", systemImage: "house.lodge.fill")
        } description: {
            Text(pickerError ?? String(localized: "Choose a .maquette model to explore."))
        } actions: {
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
        return Group {
            if let scene = session.scene {
                ModelSurface(scene: scene, session: session, showDebug: showDebug)
                    .id(session.id)
                    .overlay(alignment: .top) { loadingStatus(session) }
            } else if let failure = session.failure {
                ContentUnavailableView {
                    Label("Couldn’t Open Model", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(failure)
                } actions: {
                    Button("Retry") { open(session.url) }
                    openButton
                }
            } else if let status = session.status {
                ProgressView { Text(status) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if os(iOS)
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
        } else if let status = session.floorRequest != nil ? LocalizedStringResource("Loading interior…") : session.status {
            HStack {
                ProgressView().controlSize(.small)
                Text(status)
            }
            .font(.callout)
            .padding(.horizontal).padding(.vertical, 8)
            .background(.regularMaterial, in: .capsule)
            .padding()
            .allowsHitTesting(false)
        } else if let failure = session.failure {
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
        session = ModelSession(url)
    }

    private func close() {
        session = nil
        pickerError = nil
    }
}
