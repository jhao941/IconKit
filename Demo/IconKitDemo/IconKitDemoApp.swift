import SwiftUI

@main
struct IconKitDemoApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: 1120, height: 720)
        .commands {
            OpenCommands()
            InspectorCommands()
        }
    }
}

struct ContentView: View {
    @State private var library = IconLibrary()
    @State private var isOpening = false

    var body: some View {
        TabView {
            Tab("Icon", systemImage: "square.3.layers.3d") { IconPage() }
            Tab("Glass", systemImage: "drop") { GlassPage() }
            Tab("Symbols", systemImage: "gearshape") { SymbolPage() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .opensIcons(in: library, isPresented: $isOpening)
        .environment(library)
        .focusedSceneValue(\.isOpeningIcon, $isOpening)
        #if os(macOS)
        .frame(minWidth: 860, minHeight: 520)
        #endif
    }
}

/// File > Open…
private struct OpenCommands: Commands {
    @FocusedBinding(\.isOpeningIcon) private var isOpening

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open…") { isOpening = true }
                .keyboardShortcut("o")
                .disabled(isOpening == nil)
        }
    }
}

private extension FocusedValues {
    @Entry var isOpeningIcon: Binding<Bool>?
}
