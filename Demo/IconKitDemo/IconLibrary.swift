import IconKit
import SwiftUI
import UniformTypeIdentifiers

/// An `.icon` document.
struct DemoIcon: Identifiable, Hashable {
    let url: URL

    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

/// The example icons, and those opened since. A window has one of its own.
@Observable
final class IconLibrary {
    private(set) var icons: [DemoIcon]
    var selection: DemoIcon

    init() {
        // The folder is copied into the app as it is. Otherwise, Xcode would compile the documents into the asset catalog.
        let examples = ["IconKit", "Vitro", "Glidex", "TwimShelf", "Prism"].map { name in
            DemoIcon(url: Bundle.main.url(forResource: name, withExtension: "icon", subdirectory: "icons")!)
        }
        icons = examples
        selection = examples[0]
    }

    func open(_ url: URL) async throws {
        let icon = DemoIcon(url: try await Self.copy(url))
        icons.append(icon)
        selection = icon
    }

    /// Copies a document, because the app can read the original only for a moment. Every copy has a path of its own, so a document that
    /// has changed since it was last opened is read again.
    @concurrent private static func copy(_ url: URL) async throws -> URL {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        _ = try IconDocument(contentsOf: url, appearance: .light)

        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }
}

extension View {
    /// Opens documents from the Open dialog and from files dragged onto the view.
    func opensIcons(in library: IconLibrary, isPresented: Binding<Bool>) -> some View {
        modifier(IconOpening(library: library, isPresented: isPresented))
    }
}

private struct IconOpening: ViewModifier {
    let library: IconLibrary
    @Binding var isPresented: Bool
    /// The name of a file that couldn't be opened.
    @State private var failure = ""
    @State private var hasFailed = false

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.iconComposerDocument]) { result in
                guard let url = try? result.get() else { return }
                open([url])
            }
            .dropDestination(for: URL.self) { urls, _ in
                open(urls)
                return !urls.isEmpty
            }
            .alert("“\(failure)” couldn’t be opened.", isPresented: $hasFailed) {
            } message: {
                Text("Choose an Icon Composer document (.icon).")
            }
    }

    private func open(_ urls: [URL]) {
        Task {
            for url in urls {
                do {
                    try await library.open(url)
                } catch {
                    failure = url.lastPathComponent
                    hasFailed = true
                }
            }
        }
    }
}

extension UTType {
    /// Declared in Info.plist too, so that iPhone and iPad show a document as one file instead of a folder.
    static let iconComposerDocument = UTType(importedAs: "com.apple.iconcomposer.icon", conformingTo: .package)
}
