import SwiftUI

/// A picture with its controls in an inspector: a column beside it, or a sheet over its lower half where a column has no room.
struct DemoPage<Stage: View, Controls: View>: View {
    @ViewBuilder let stage: Stage
    @ViewBuilder let controls: Controls
    @SceneStorage("showsInspector") private var showsColumn = true
    @State private var showsSheet = false
    @State private var sheetHeight = 0.0
    @State private var height = 0.0
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.colorScheme) private var scheme

    /// An iPhone on its side has room for a column, and a sheet would cover the whole page.
    private var isCompact: Bool { width == .compact && heightClass != .compact }

    var body: some View {
        NavigationStack {
            stage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaPadding(.bottom, showsSheet && isCompact ? min(sheetHeight, height / 2) : 0)
                .animation(.smooth, value: showsSheet)
                .background(Color.stage(scheme), ignoresSafeAreaEdges: .all)
                .ignoresSafeArea(.keyboard)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Inspector", systemImage: isCompact ? "slider.horizontal.3" : "sidebar.trailing") {
                            if isCompact { showsSheet.toggle() } else { showsColumn.toggle() }
                        }
                        .help("Show or hide the inspector")
                    }
                }
                .toolbarBackgroundVisibility(.hidden, for: .automatic)
        }
        .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        // The inspector could be the sheet too, but it stays closed when an iPhone is turned while that sheet is open.
        .inspector(isPresented: Binding { showsColumn && !isCompact } set: { showsColumn = $0 }) {
            Form { controls }
                .formStyle(.grouped)
                .inspectorColumnWidth(min: 300, ideal: 375, max: 440)
        }
        .environment(\.horizontalSizeClass, isCompact ? .compact : .regular)
        .sheet(isPresented: Binding { showsSheet && isCompact } set: { showsSheet = $0 }) {
            Form { controls }
                .formStyle(.grouped)
                .contentMargins(.top, 28, for: .scrollContent)   // (room for the grabber)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { sheetHeight = $0 }
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        .ignoresSafeArea(.container, edges: .vertical)   // (otherwise, the page ends below the status bar of an iPad)
    }
}

extension Color {
    /// The background of a page, the same as a form's. `IconStackView` needs a color that isn't see-through.
    static func stage(_ scheme: ColorScheme) -> Color {
        #if os(macOS)
        Color(.sRGB, white: scheme == .dark ? 0.12 : 0.96)
        #else
        scheme == .dark ? .black : Color(.sRGB, red: 0.949, green: 0.949, blue: 0.969)
        #endif
    }
}
