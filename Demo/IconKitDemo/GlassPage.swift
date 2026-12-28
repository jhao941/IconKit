import IconKit
import ImageIO
import PhotosUI
import SwiftUI

/// A clear or tinted icon on glass, to move over a photo.
struct GlassPage: View {
    @Environment(IconLibrary.self) private var library
    @State private var style = IconStyle(appearance: .clearLight)
    @State private var side = 200.0
    @State private var photos = Photo.examples
    @State private var photo = Photo.examples[0]
    @State private var picture: CGImage?
    /// Where the picture lies in the window.
    @State private var area = CGRect.zero
    @State private var glass = GlassKind.homeScreen
    @AppStorage(.look) private var look = Generation.ios27
    @AppStorage(.fillsShapes) private var fillsShapes = false

    var body: some View {
        DemoPage {
            GlassStage(icon: library.selection.url, style: $style, side: side, picture: picture, area: area, glass: glass, look: look, fillsShapes: fillsShapes)
        } controls: {
            LookSection()
            Section {
                Picker("Glass", selection: $glass) {
                    Text("Home Screen").tag(GlassKind.homeScreen)
                    Text("Icon Composer").tag(GlassKind.iconComposer)
                    if #available(iOS 26, macOS 26, *) {
                        Text("System").tag(GlassKind.system)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                Text("Glass")
            } footer: {
                if glass == .system, look != .system {
                    Text("The system’s glass always has the look of the system, so this icon doesn’t match it.")
                }
            }
            IconSection()
            AppearanceSection(style: $style, choices: Appearance.allCases.filter(\.isMono)) { appearance in
                IconView(library.selection.url, appearance: appearance, generation: look, fillsShapes: fillsShapes, tint: style.tint)
            }
            Section("Background") {
                PhotoPicker(photos: $photos, selection: $photo)
            }
            Section {
                LabeledSlider("Icon Size", value: $side, in: 60...320) { Text("\(Int($0)) pt") }
            }
        }
        // Reaches behind the sidebar, which the stage's own can't.
        .background {
            Backdrop(picture: picture)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { area = $0 }
                .ignoresSafeArea()
        }
        .task(id: photo) { picture = await photo.picture() }
    }
}

private enum GlassKind {
    /// Drawn by IconKit as on the Home Screen or as in Icon Composer. In the look of iOS 27, only the first has a thin dark line around it. In
    /// that of iOS 26, the light comes from another side and the glass is another one.
    case homeScreen, iconComposer
    /// The Liquid Glass of the system.
    case system

    var place: IconPlace { self == .iconComposer ? .iconComposer : .homeScreen }
}

private extension Generation {
    /// The look of the system the app runs on.
    static var system: Generation {
        if #available(iOS 27, macOS 27, *) { .ios27 } else { .ios26 }
    }
}

private struct GlassStage: View {
    let icon: URL
    @Binding var style: IconStyle
    let side: Double
    let picture: CGImage?
    let area: CGRect
    let glass: GlassKind
    let look: Generation
    let fillsShapes: Bool
    /// The middle of the icon, as a share of the stage.
    @State private var place = UnitPoint.center
    /// Where it was as a drag began.
    @State private var start: UnitPoint?

    private var rest: Angle { .radians(look.light(glass.place)) }

    var body: some View {
        GeometryReader { stage in
            let size = stage.size
            if let picture {
                IconView(
                    icon,
                    appearance: style.appearance,
                    generation: look,
                    matching: glass.place,
                    fillsShapes: fillsShapes,
                    tint: style.tint,
                    light: style.light ?? rest,
                    on: glass == .system ? .glass : .picture(picture, filling: area)
                )
                .animation(style.fade, value: style.appearance)
                .frame(width: side, height: side)
                .position(x: place.x * size.width, y: place.y * size.height)
                .gesture(
                    DragGesture(coordinateSpace: .named("stage"))
                        .onChanged { drag in
                            let from = start ?? place
                            start = from
                            place.x = min(max(from.x + drag.translation.width / size.width, 0), 1)
                            place.y = min(max(from.y + drag.translation.height / size.height, 0), 1)
                        }
                        .onEnded { _ in start = nil }
                )
                .onTapGesture(count: 2) { withAnimation(.smooth) { place = .center } }
                .accessibilityLabel("Icon on glass")
            }
        }
        .coordinateSpace(.named("stage"))
        .overlay(alignment: .bottomLeading) { LightDial(light: $style.light, rest: rest).padding() }
        .background {
            // The page isn't see-through, so the picture is here once more, in the same place.
            GeometryReader { space in
                let frame = space.frame(in: .global)
                Backdrop(picture: picture)
                    .frame(width: area.width, height: area.height)
                    .position(x: area.midX - frame.minX, y: area.midY - frame.minY)
            }
            .ignoresSafeArea()
        }
        .mask { Rectangle().ignoresSafeArea() }   // (an icon at the edge stays out of the controls)
    }
}

/// The picture under the glass, over all of its space.
private struct Backdrop: View {
    let picture: CGImage?

    var body: some View {
        Color.gray
            .overlay {
                if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFill() }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// A photo for glass to lie on.
struct Photo: Identifiable, Hashable {
    let name: String
    let url: URL
    /// A small copy, for the picker.
    let thumbnail: URL

    var id: URL { url }

    /// The photo the right way up, no larger than a screen can show.
    @concurrent func picture() async -> CGImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
        ] as CFDictionary
        return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
    }

    static let examples = ["Mountains", "Forest", "Clouds", "Gradient"].map { name in
        let file = { Bundle.main.url(forResource: $0, withExtension: "webp", subdirectory: "walls")! }
        return Photo(name: name, url: file(name.lowercased()), thumbnail: file(name.lowercased() + "-small"))
    }
}

/// A small photo that fills the view.
private struct PhotoView: View {
    let url: URL

    var body: some View {
        Color.gray.overlay {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                EmptyView()
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

private struct PhotoPicker: View {
    @Binding var photos: [Photo]
    @Binding var selection: Photo
    @State private var isChoosing = false
    @State private var item: PhotosPickerItem?
    @State private var hasFailed = false

    var body: some View {
        ChoiceGrid(minimum: 56) {
            ForEach(photos) { photo in
                Choice(Text(photo.name), isSelected: photo == selection) {
                    selection = photo
                } picture: {
                    PhotoView(url: photo.thumbnail).clipShape(.rect(cornerRadius: 10))
                }
            }
            Choice(Text("Choose…"), isSelected: false) {
                isChoosing = true
            } picture: {
                AddPicture()
            }
        }
        .photosPicker(isPresented: $isChoosing, selection: $item, matching: .images)
        .onChange(of: item) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
        .alert("The photo couldn’t be loaded.", isPresented: $hasFailed) {
        } message: {
            Text("Check your connection, or choose another photo.")
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadUnknown) }
            let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
            try data.write(to: url)
            let photo = Photo(name: String(localized: "Photo"), url: url, thumbnail: url)
            photos = Photo.examples + [photo]
            selection = photo
        } catch {
            hasFailed = true
        }
        self.item = nil
    }
}

#Preview {
    GlassPage().environment(IconLibrary())
}
