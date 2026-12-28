import IconKit
import SwiftUI

/// The look that all pages draw their icons in.
struct LookSection: View {
    /// Whether the page shows `.icon` files.
    var hasFiles = true
    @AppStorage(.look) private var look = Generation.ios27
    @AppStorage(.fillsShapes) private var fillsShapes = false

    private var canFill: Bool { hasFiles && look == .ios26 }

    var body: some View {
        Section {
            Picker("Look", selection: $look) {
                Text("iOS 27").tag(Generation.ios27)
                Text("iOS 26").tag(Generation.ios26)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if canFill {
                Toggle("Fill All Shapes", isOn: $fillsShapes)
            }
        } header: {
            Text("Look")
        } footer: {
            if canFill {
                Text("iOS 26 also fills the shapes in SVG files that have no fill. This changes only a few icons.")
            }
        }
    }
}

extension String {
    /// Where the app keeps the look.
    static let look = "look"
    /// Where it keeps whether all shapes are filled in the look of iOS 26.
    static let fillsShapes = "fillsShapes"
}

/// The icons of the library, and a button to open another.
struct IconSection: View {
    @Environment(IconLibrary.self) private var library
    @AppStorage(.look) private var look = Generation.ios27
    @AppStorage(.fillsShapes) private var fillsShapes = false
    @State private var isOpening = false

    var body: some View {
        Section("Icon") {
            ChoiceGrid(minimum: 56) {
                ForEach(library.icons) { icon in
                    Choice(Text(verbatim: icon.name), isSelected: icon == library.selection) {
                        library.selection = icon
                    } picture: {
                        IconView(icon.url, generation: look, fillsShapes: fillsShapes)
                    }
                }
                Choice(Text("Open…"), isSelected: false) {
                    isOpening = true
                } picture: {
                    AddPicture()
                }
                // From here, because these controls can be in a sheet, and the page below it can't show another.
                .opensIcons(in: library, isPresented: $isOpening)
            }
        }
    }
}

/// The appearances of an icon, and the color of Tinted.
struct AppearanceSection<Thumbnail: View>: View {
    @Binding var style: IconStyle
    var choices = Appearance.allCases
    var canFade = true
    @ViewBuilder let thumbnail: (Appearance) -> Thumbnail

    var body: some View {
        Section("Appearance") {
            ChoiceGrid(minimum: choices.count > 4 ? 48 : 64) {
                ForEach(choices, id: \.self) { appearance in
                    Choice(Text(appearance.name), isSelected: appearance == style.appearance) {
                        style.appearance = appearance
                    } picture: {
                        thumbnail(appearance)
                    }
                }
            }
            if style.appearance == .tintedLight || style.appearance == .tintedDark {
                ColorPicker("Tint Color", selection: $style.color, supportsOpacity: false)
                LabeledSlider("Tint Strength", value: $style.strength)
            }
            if canFade {
                Toggle("Fade Between Appearances", isOn: $style.fades)
            }
        }
    }
}

extension Appearance {
    var name: LocalizedStringKey {
        switch self {
        case .light: "Default"
        case .dark: "Dark"
        case .clearLight: "Clear Light"
        case .clearDark: "Clear Dark"
        case .tintedLight: "Tinted Light"
        case .tintedDark: "Tinted Dark"
        }
    }
}

struct ChoiceGrid<Choices: View>: View {
    /// The least width of a choice.
    let minimum: Double
    @ViewBuilder let choices: Choices
    /// Larger text needs wider columns.
    @ScaledMetric(relativeTo: .caption2) private var textScale = 1.0

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum * textScale), spacing: 2, alignment: .top)], spacing: 2) { choices }
    }
}

/// A picture with a name below it, to choose.
struct Choice<Picture: View>: View {
    let name: Text
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let picture: Picture

    init(_ name: Text, isSelected: Bool, action: @escaping () -> Void, @ViewBuilder picture: () -> Picture) {
        self.name = name
        self.isSelected = isSelected
        self.action = action
        self.picture = picture()
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                picture
                    .frame(width: 38, height: 38)
                    .padding(5)
                    .background(isSelected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 13))
                    .accessibilityHidden(true)
                name
                    .font(.caption2)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The picture of a button that adds something of your own.
struct AddPicture: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(.quaternary)
            .overlay { Image(systemName: "plus") }
    }
}

/// A slider with its name and its value, a percentage by default.
struct LabeledSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>
    let reading: (Double) -> Text

    init(
        _ title: LocalizedStringKey,
        value: Binding<Double>,
        in range: ClosedRange<Double> = 0...1,
        reading: @escaping (Double) -> Text = { Text($0, format: .percent.precision(.fractionLength(0))) }
    ) {
        self.title = title
        _value = value
        self.range = range
        self.reading = reading
    }

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range)
                    .frame(maxWidth: 160)
                    .accessibilityValue(reading(value))
                reading(value)
                    .monospacedDigit()
                    .frame(minWidth: 50, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Turns the light. Its angle is measured clockwise from the top.
struct LightDial: View {
    /// nil: at rest.
    @Binding var light: Angle?
    /// Where the light comes from in this look if nobody turns it.
    let rest: Angle
    #if os(macOS)
    private let side = 28.0
    #else
    private let side = 36.0
    #endif

    private var angle: Angle { light ?? rest }

    private var degrees: Int {
        let turn = Int(angle.degrees.rounded()) % 360
        return turn < 0 ? turn + 360 : turn
    }

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(.white)
                .shadow(color: .black.opacity(0.2), radius: 1.5, y: 0.5)
                .overlay(alignment: .top) {
                    Circle().fill(.tint).frame(width: side / 5).padding(.top, side / 9)
                }
                .rotationEffect(angle)
                .frame(width: side, height: side)
                .contentShape(.circle)
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { drag in
                        light = .radians(atan2(drag.location.x - side / 2, side / 2 - drag.location.y))
                    }
                )
            ZStack(alignment: .trailing) {
                Text(verbatim: "359°").hidden()   // (keeps the width the same)
                Text(verbatim: "\(degrees)°")
            }
            .monospacedDigit()
            .padding(.trailing, 10)
        }
        .padding(4)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)   // (larger text would cover the icon)
        .modifier(GlassCapsule())
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            // (The shorter way back.)
            withAnimation(.smooth) { light = rest + .degrees(((angle - rest).degrees / 360).rounded() * 360) }
        })
        .onChange(of: rest) { withAnimation(.smooth) { light = nil } }
        .help("Double-click to reset the light")
        .accessibilityRepresentation {
            Slider(value: Binding { Double(degrees) } set: { light = .degrees($0) }, in: 0...359, step: 1) { Text("Light Angle") }
        }
    }
}

/// Liquid Glass, or a material in earlier versions.
private struct GlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *) {
            content.glassEffect(in: .capsule)
        } else {
            content.background(.regularMaterial, in: .capsule)
        }
    }
}
