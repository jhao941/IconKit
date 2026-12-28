import IconKit
import SwiftUI

/// An icon like those in Settings, from an SF Symbol and a color.
struct SymbolPage: View {
    @State private var symbol = "wifi"
    @State private var background = "blue"
    @State private var symbolColor = "blue"
    @State private var weight = SymbolIcon.Weight.regular
    @State private var scale = 1.0
    @State private var style = IconStyle(appearance: .light)
    @AppStorage(.look) private var look = Generation.ios27

    var body: some View {
        DemoPage {
            SymbolStage(icon: icon(symbol), look: look, style: $style)
        } controls: {
            LookSection(hasFiles: false)
            Section("Symbol") {
                SymbolField(symbol: $symbol)
                SymbolGrid(selection: $symbol, look: look, icon: icon)
            }
            Section("Color") {
                ColorGrid(selection: $background)
                if background == "white" {
                    Picker("Symbol Color", selection: $symbolColor) {
                        ForEach(IconColor.names.filter { $0 != "white" }, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                }
            }
            AppearanceSection(style: $style) { appearance in
                IconView(icon(symbol), appearance: appearance, generation: look, tint: style.tint)
            }
            Section {
                Picker("Weight", selection: $weight) {
                    ForEach(SymbolIcon.Weight.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                LabeledSlider("Symbol Size", value: $scale, in: 0.5...1.5)
            }
        }
    }

    private func icon(_ symbol: String) -> SymbolIcon {
        SymbolIcon(symbol, on: IconColor.named(background), color: background == "white" ? IconColor.named(symbolColor) : .white, weight: weight, scale: scale)
    }
}

/// The icon at three sizes. A small one has a larger symbol, like the system's, and in the look of iOS 27 no highlights.
private struct SymbolStage: View {
    let icon: SymbolIcon
    let look: Generation
    @Binding var style: IconStyle

    /// In iOS 26, icons in Settings have the same light as in Icon Composer.
    private var rest: Angle { .radians(look.light(.iconComposer)) }

    var body: some View {
        HStack(alignment: .bottom, spacing: 24) {
            ForEach([128.0, 60, 29], id: \.self) { side in
                VStack(spacing: 10) {
                    IconView(icon, appearance: style.appearance, generation: look, tint: style.tint, light: style.light ?? rest)
                        .animation(style.fade, value: style.appearance)
                        .frame(width: side, height: side)
                    Text("\(Int(side)) pt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) { LightDial(light: $style.light, rest: rest).padding() }
    }
}

private struct SymbolGrid: View {
    @Binding var selection: String
    let look: Generation
    let icon: (String) -> SymbolIcon

    private static let symbols = [
        "wifi", "airplane", "antenna.radiowaves.left.and.right", "battery.100percent", "bell.badge.fill", "speaker.wave.3.fill",
        "moon.fill", "hourglass", "gear", "accessibility", "sun.max.fill", "hand.raised.fill",
        "lock.fill", "key.fill", "photo.fill", "camera.fill", "music.note", "gamecontroller.fill",
        "house.fill", "heart.fill", "cloud.fill", "envelope.fill", "calendar", "magnifyingglass",
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], spacing: 4) {
            ForEach(Self.symbols, id: \.self) { symbol in
                Button { selection = symbol } label: {
                    IconView(icon(symbol), generation: look)
                        .frame(width: 34, height: 34)
                        .padding(5)
                        .background(symbol == selection ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(symbol)
                .accessibilityAddTraits(symbol == selection ? .isSelected : [])
            }
        }
    }
}

/// Takes the name of any symbol, and keeps the last one the system has.
private struct SymbolField: View {
    @Binding var symbol: String
    @State private var text = ""
    @State private var selection: TextSelection?
    @FocusState private var isFocused: Bool

    private var isUnknown: Bool { !text.isEmpty && !SymbolIcon(text, on: .blue).isAvailable }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent("Symbol Name") {
                TextField("Symbol Name", text: $text, selection: $selection)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .focused($isFocused)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.asciiCapable)
                    #endif
            }
            if isUnknown {
                Text("This version of the system doesn’t have this symbol.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: symbol, initial: true) { text = symbol }
        .onChange(of: isFocused) { if isFocused { selection = TextSelection(range: text.startIndex..<text.endIndex) } }
        .onChange(of: text) { if !text.isEmpty, !isUnknown { symbol = text } }
    }
}

private struct ColorGrid: View {
    @Binding var selection: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 4)], spacing: 4) {
            ForEach(IconColor.names, id: \.self) { name in
                Button { selection = name } label: {
                    Circle()
                        .fill(Color(IconColor.named(name), in: scheme))
                        .stroke(.separator)
                        .padding(4)
                        .overlay { Circle().stroke(.tint, lineWidth: 2).opacity(name == selection ? 1 : 0) }
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name.capitalized)
                .accessibilityAddTraits(name == selection ? .isSelected : [])
            }
        }
    }
}

private extension Color {
    init(_ color: IconColor, in scheme: ColorScheme) {
        let c = scheme == .dark ? color.dark : color.light
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }
}

private extension IconColor {
    static let names = presets.map(\.name)

    static func named(_ name: String) -> IconColor { presets.first { $0.name == name }?.color ?? .blue }
}

private extension SymbolIcon.Weight {
    var name: LocalizedStringKey {
        switch self {
        case .ultraLight: "Ultralight"
        case .thin: "Thin"
        case .light: "Light"
        case .regular: "Regular"
        case .medium: "Medium"
        case .semibold: "Semibold"
        case .bold: "Bold"
        case .heavy: "Heavy"
        case .black: "Black"
        }
    }
}

#Preview {
    SymbolPage()
}
