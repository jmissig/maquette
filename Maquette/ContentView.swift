import SwiftUI
import UniformTypeIdentifiers

private extension UTType {
    static let maquette = UTType(exportedAs: "org.yimmi.maquette.model", conformingTo: .package)
}

struct ContentView: View {
    private struct Request: Identifiable {
        let id = UUID()
        let url: URL
    }

    @State private var request: Request?
    @State private var document: BuildingScene?
    @State private var failure: String?
    @State private var choosing = false

    var body: some View {
        NavigationStack {
            Group {
                if let failure {
                    ContentUnavailableView {
                        Label("Couldn’t Open Model", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(failure)
                    } actions: {
                        if let request {
                            Button("Retry") { open(request.url) }
                        }
                        openButton
                    }
                } else if let document {
                    ModelSurface(scene: document).id(request?.id)
                } else if request != nil {
                    ProgressView("Opening model…")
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
            .navigationTitle(request?.url.deletingPathExtension().lastPathComponent ?? "Pocket Maquette")
            .toolbar {
                if request != nil {
                    Button("Close Model", systemImage: "xmark") { close() }
                    if failure == nil { openButton }
                }
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.maquette]) { result in
            switch result {
            case .success(let url): open(url)
            case .failure(let error):
                close()
                failure = error.localizedDescription
            }
        }
        .onOpenURL { open($0) }
        .task(id: request?.id) {
            guard let request else { return }
            do {
                let daylight = Daylight.environment
                let loaded = try await BuildingLoader.load(request.url)
                let environment = try await daylight.value
                try Task.checkCancellation()
                guard self.request?.id == request.id else { return }
                document = try BuildingScene(loaded, environment: environment)
            } catch {
                guard !Task.isCancelled, self.request?.id == request.id else { return }
                failure = error.localizedDescription
            }
        }
    }

    private var openButton: some View {
        Button("Open Model…", systemImage: "folder") { choosing = true }
            .keyboardShortcut("o")
    }

    private func open(_ url: URL) {
        close()
        request = Request(url: url)
    }

    private func close() {
        request = nil
        document = nil
        failure = nil
    }
}
