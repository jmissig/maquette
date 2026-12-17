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

    var body: some View {
        NavigationStack {
            Group {
                if let session, let scene = session.scene {
                    ModelSurface(scene: scene, session: session, showDebug: showDebug)
                        .id(session.id)
                        .overlay(alignment: .top) { loadingStatus(session) }
                } else if let failure = session?.failure ?? pickerError {
                    ContentUnavailableView {
                        Label("Couldn’t Open Model", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(failure)
                    } actions: {
                        if let session {
                            Button("Retry") { open(session.url) }
                        }
                        openButton
                    }
                } else if let status = session?.status {
                    ProgressView { Text(status) }
                } else {
                    ContentUnavailableView {
                        Label("Pocket Maquette", systemImage: "house.lodge.fill")
                    } description: {
                        Text("Choose a .maquette model to explore.")
                    } actions: {
                        openButton.buttonStyle(.borderedProminent)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(session == nil ? "Pocket Maquette" : "")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if let session {
                    ToolbarItem(placement: .navigation) {
                        Button {
                            close()
                            choosing = true
                        } label: {
                            Label("Back to Documents", systemImage: "chevron.backward")
                        }
                        .help("Choose another document")
                        .keyboardShortcut("o")
                    }
                    ToolbarItem(placement: .navigation) {
                        Text(session.url.deletingPathExtension().lastPathComponent)
                            .font(.headline)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .primaryAction) {
                        Toggle("Debug Statistics", systemImage: "ladybug", isOn: $showDebug)
                            .toggleStyle(.button)
                            .help("Show or hide performance statistics")
                            .keyboardShortcut("d", modifiers: [.command, .shift])
                    }
                }
            }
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
