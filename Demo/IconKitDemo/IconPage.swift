import IconKit
import SwiftUI

/// What an icon is drawn with.
struct IconStyle: Equatable {
    var appearance: Appearance
    /// nil: as the look has it.
    var light: Angle?
    var color = Color(.sRGB, red: 0.18, green: 0.48, blue: 1)
    var strength = 0.6
    var fades = true

    /// How an `IconView` goes over to another appearance.
    var fade: Animation? { fades ? .easeInOut(duration: 0.3) : nil }
    /// The opacity of the tint sets its strength.
    var tint: Color { color.opacity(strength) }
}

/// An icon in its six appearances, with a light to turn and layers to take apart.
struct IconPage: View {
    @Environment(IconLibrary.self) private var library
    @State private var style = IconStyle(appearance: .light)
    @State private var layers = LayerOptions()
    @AppStorage(.look) private var look = Generation.ios27
    @AppStorage(.fillsShapes) private var fillsShapes = false

    var body: some View {
        DemoPage {
            IconStage(icon: library.selection.url, look: look, fillsShapes: fillsShapes, style: $style, layers: $layers)
        } controls: {
            LookSection()
            IconSection()
            AppearanceSection(style: $style, canFade: false) { appearance in
                IconView(library.selection.url, appearance: appearance, generation: look, fillsShapes: fillsShapes, tint: style.tint)
            }
            if layers.isApart {
                LayerSection(layers: $layers)
            }
        }
    }
}

struct LayerOptions: Equatable {
    var isApart = false
    var camera = IconStack.Camera.start
    var rimOnLayers = true
    var glassThroughGlass = true
}

private struct IconStage: View {
    let icon: URL
    let look: Generation
    let fillsShapes: Bool
    @Binding var style: IconStyle
    @Binding var layers: LayerOptions
    @Environment(\.colorScheme) private var scheme
    /// The camera as a gesture began.
    @State private var start: IconStack.Camera?

    private var rest: Angle { .radians(look.light()) }

    var body: some View {
        stack
            .overlay(alignment: .bottom) {
                HStack {
                    LightDial(light: $style.light, rest: rest)
                    Spacer()
                    Picker("View", selection: $layers.isApart) {
                        Text("2D").tag(false)
                        Text("3D").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .help("Show the icon flat or its layers apart")
                }
                .padding()
            }
    }

    private var stack: some View {
        IconStackView(
            icon,
            camera: layers.isApart ? layers.camera : .front,
            appearance: style.appearance,
            generation: look,
            fillsShapes: fillsShapes,
            tint: style.tint,
            light: style.light ?? rest,
            stage: .stage(scheme),
            rimOnLayers: layers.rimOnLayers,
            glassThroughGlass: layers.glassThroughGlass
        )
        .animation(.smooth(duration: 0.6), value: layers.isApart)
        .gesture(rotation.simultaneously(with: zoom), isEnabled: layers.isApart)
        .onTapGesture(count: 2) {
            withAnimation(.smooth) { layers.camera = .start }
        }
        .accessibilityLabel(layers.isApart ? "Layers of the icon" : "Icon")
    }

    private var rotation: some Gesture {
        DragGesture()
            .onChanged { drag in
                let from = start ?? layers.camera
                start = from
                layers.camera.turn(by: drag.translation, from: from)
            }
            .onEnded { drag in
                guard let from = start else { return }
                withAnimation(.smooth) { layers.camera.turn(by: drag.predictedEndTranslation, from: from) }
                start = nil
            }
    }

    private var zoom: some Gesture {
        MagnifyGesture()
            .onChanged { pinch in
                let from = start ?? layers.camera
                start = from
                layers.camera.zoom = min(max(from.zoom * pinch.magnification, 0.25), 1.5)
            }
            .onEnded { _ in start = nil }
    }
}

private extension IconStack.Camera {
    /// The icon as it usually looks, with some room around it.
    static let front: Self = {
        var camera = flat
        camera.zoom = 0.6
        camera.offset.y = -0.08
        return camera
    }()

    /// The layers apart.
    static let start: Self = {
        var camera = Self()
        camera.offset.y = -0.08
        return camera
    }()

    /// The front layers follow the finger.
    mutating func turn(by drag: CGSize, from start: Self) {
        yaw = start.yaw + drag.width / 150
        pitch = min(max(start.pitch - drag.height / 150, -1.4), 1.4)
    }
}

private struct LayerSection: View {
    @Binding var layers: LayerOptions

    var body: some View {
        Section("Layers") {
            LabeledSlider("Layer Spacing", value: $layers.camera.open)
            Toggle("Rim on Layers", isOn: $layers.rimOnLayers)
            Toggle("Glass Through Glass", isOn: $layers.glassThroughGlass)
        }
    }
}

#Preview {
    IconPage().environment(IconLibrary())
}
