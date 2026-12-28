import Metal
import QuartzCore
import SwiftUI

/// An app icon with its layers apart, over a stage of one colour that fills the view.
///
///     IconStackView(url, camera: camera)
///         .gesture(DragGesture().onChanged { camera.yaw = start.yaw + $0.translation.width / 200 })
///
/// The camera and the light can be animated: from `.flat` to another it takes the icon apart. It is drawn only when something changes.
public struct IconStackView: View, Animatable {
    private let icon: Subject, appearance: Appearance?, tint: Color?, stage: Color
    private var camera: IconStack.Camera, light: Double, rims: Double, through: Double

    public var animatableData: IconStack.Pose {
        get { IconStack.Pose(camera, light, rims, through) }
        set { camera = newValue.camera; light = newValue.values[8]; rims = newValue.values[9]; through = newValue.values[10] }
    }

    @Environment(\.colorScheme) private var scheme

    /// `appearance`: nil follows the app, Default or Dark. `generation`: the look of iOS 26 or the one since. `matching`: whether the light comes
    /// from where it does on the Home Screen or in Icon Composer, which only differ in the look of iOS 26. `fillsShapes`: as in `IconView`. `tint`:
    /// Tinted's colour, its opacity how strong it is. `light`: where the light comes from, clockwise from the top; nil: as that look has it there.
    /// `stage`: what lies behind it all; not see-through. `rimOnLayers`: whether every layer that reaches the icon's edge has its bright rim while
    /// they are apart; if not only the background has it, and it fades in over the others as they come to lie on each other. `glassThroughGlass`:
    /// whether a glass shows another one behind it in its group while they are apart, its edges, its light and what it bends; if not it hides them,
    /// as it does in the flat icon.
    public init(_ icon: URL, camera: IconStack.Camera = .init(), appearance: Appearance? = nil, generation: Generation = .ios27, matching place: IconPlace = .homeScreen, fillsShapes: Bool = false, tint: Color? = nil, light: Angle? = nil, stage: Color = Color(.sRGB, white: 0.36), rimOnLayers: Bool = true, glassThroughGlass: Bool = true) {
        self.init(.file(icon, generation, fillsShapes: fillsShapes && generation == .ios26), camera, appearance, tint, light ?? .radians(generation.light(place)), stage, rimOnLayers, glassThroughGlass)
    }
    /// An SF Symbol on a colour, as in Settings, whose light it always has. (Here its highlights are brighter than white.)
    public init(_ icon: SymbolIcon, camera: IconStack.Camera = .init(), appearance: Appearance? = nil, generation: Generation = .ios27, tint: Color? = nil, light: Angle? = nil, stage: Color = Color(.sRGB, white: 0.36), rimOnLayers: Bool = true, glassThroughGlass: Bool = true) {
        self.init(.symbol(icon, generation), camera, appearance, tint, light ?? .radians(generation.light(.iconComposer)), stage, rimOnLayers, glassThroughGlass)
    }
    private init(_ icon: Subject, _ camera: IconStack.Camera, _ appearance: Appearance?, _ tint: Color?, _ light: Angle, _ stage: Color, _ rimOnLayers: Bool, _ glassThroughGlass: Bool) {
        self.icon = icon; self.camera = camera; self.appearance = appearance; self.tint = tint; self.light = light.radians; self.stage = stage; rims = rimOnLayers ? 1 : 0; through = glassThroughGlass ? 1 : 0
    }

    public var body: some View {
        Stage(scene: .init(icon: icon, appearance: appearance ?? (scheme == .dark ? .dark : .light), camera: camera, light: light, tint: tint.map(numbers) ?? Look.tint, stage: numbers(stage), rims: rims, through: through))
            .background(stage)   // (until its layers are ready)
            .contentShape(Rectangle())
    }

    private func numbers(_ c: Color) -> RGBA {
        var here = EnvironmentValues()
        here.colorScheme = scheme
        let r = c.resolve(in: here)
        return RGBA(Double(r.red), Double(r.green), Double(r.blue), Double(r.opacity))
    }
}

extension IconStack {
    /// A camera, a light, the layers' rims and how much shows through glass, as SwiftUI animates them.
    public struct Pose: VectorArithmetic, Sendable {
        var values = [Double](repeating: 0, count: 11)
        init(_ c: Camera, _ light: Double, _ rims: Double, _ through: Double) { values = [c.yaw, c.pitch, c.open, c.spacing, log(c.distance), c.zoom, c.offset.x, c.offset.y, light, rims, through] }
        var camera: Camera {
            var c = Camera(yaw: values[0], pitch: values[1], open: values[2], zoom: values[5])
            c.spacing = values[3]; c.distance = exp(values[4]); c.offset = CGPoint(x: values[6], y: values[7]); return c
        }
        init() {}
        public static var zero: Pose { Pose() }
        public static func + (a: Pose, b: Pose) -> Pose { var c = a; for i in c.values.indices { c.values[i] += b.values[i] }; return c }
        public static func - (a: Pose, b: Pose) -> Pose { var c = a; for i in c.values.indices { c.values[i] -= b.values[i] }; return c }
        public mutating func scale(by k: Double) { for i in values.indices { values[i] *= k } }
        public var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
    }
}

/// What a stage shows.
struct StackScene: Equatable, Sendable { var icon: Subject, appearance: Appearance, camera: IconStack.Camera, light: Double, tint: RGBA, stage: RGBA, rims: Double, through: Double }

/// The view behind it: a Metal layer that draws with the screen's refresh as long as something changes.
@MainActor final class StageView: PlatformView {
    private let metal = CAMetalLayer()
    private var scene: StackScene?, stack: IconStack?, wanted: Key?, link: CADisplayLink?, changed = false, idle = 0
    private static let renderer = try? IconRenderer()
    private struct Key: Equatable, Sendable { var icon: Subject, appearance: Appearance, pixels: Int }

    func show(_ s: StackScene) { guard s != scene else { return }; scene = s; refresh() }

    fileprivate func start() {
        guard let r = Self.renderer else { return }
        metal.device = r.device; metal.pixelFormat = .rgba16Float; metal.framebufferOnly = false
        metal.colorspace = CGColorSpace(name: CGColorSpace.extendedSRGB)
        // (Highlights are brighter than white. Where the screen has no room for that they are cut, the rest stays as it is.)
        if #available(iOS 26, macOS 26, *) { metal.preferredDynamicRange = .high; metal.contentsHeadroom = 1.2; metal.toneMapMode = .never } else { metal.wantsExtendedDynamicRangeContent = true }
    }

    /// Something changed: a frame with the next refresh, and the layers of another icon, or for another size, in the background.
    fileprivate func refresh() {
        let scale = pixelScale, size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        guard let scene, size.width >= 1, size.height >= 1, window != nil else { return }
        if metal.drawableSize != size { metal.drawableSize = size; metal.contentsScale = scale }
        changed = true; idle = 0
        link?.isPaused = false
        let side = min(max(Int((min(size.width, size.height) * 0.7 / 256).rounded(.up)) * 256, 256), 1024), key = Key(icon: scene.icon, appearance: scene.appearance, pixels: side)
        guard key != wanted, let first = Self.renderer else { return }
        wanted = key
        Task {
            let made = await Task.detached(priority: .userInitiated) { try? IconStack(key.icon.document(key.appearance), pixels: key.pixels, IconRenderer(like: first)) }.value
            guard wanted == key else { return }
            if #available(iOS 26, macOS 26, *) { metal.contentsHeadroom = key.icon.generation == .ios26 ? Look.oldHeadroom : 1.2 }
            stack = made; refresh()
        }
    }

    fileprivate func attach(_ l: CADisplayLink?) { link?.invalidate(); link = l; l?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120); l?.add(to: .main, forMode: .common); refresh() }

    @objc fileprivate func tick() {
        guard changed else { idle += 1; if idle > 20 { link?.isPaused = true }; return }
        guard let scene, let stack, let next = metal.nextDrawable(), let c = metal.device.flatMap({ _ in stack.commands() }) else { return }
        changed = false
        guard (try? stack.draw(scene.camera, to: next.texture, c, light: scene.light, tint: scene.tint, stage: scene.stage, rims: scene.rims, through: scene.through)) != nil else { return }
        c.present(next); c.commit()
    }

    #if os(macOS)
    override init(frame: NSRect) { super.init(frame: frame); layer = metal; wantsLayer = true; start() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); attach(window == nil ? nil : displayLink(target: self, selector: #selector(tick))) }
    override func layout() { super.layout(); refresh() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); refresh() }
    private var pixelScale: CGFloat { window?.backingScaleFactor ?? 2 }
    #else
    override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; layer.addSublayer(metal); start() }
    override func didMoveToWindow() { super.didMoveToWindow(); attach(window == nil ? nil : CADisplayLink(target: self, selector: #selector(tick))) }
    override func layoutSubviews() { super.layoutSubviews(); CATransaction.begin(); CATransaction.setDisableActions(true); metal.frame = bounds; CATransaction.commit(); refresh() }
    private var pixelScale: CGFloat { traitCollection.displayScale }
    #endif
    required init?(coder: NSCoder) { nil }
}

private struct Stage { let scene: StackScene }
#if os(macOS)
typealias PlatformView = NSView
extension Stage: NSViewRepresentable {
    func makeNSView(context: Context) -> StageView { StageView(frame: .zero) }
    func updateNSView(_ v: StageView, context: Context) { v.show(scene) }
}
#else
typealias PlatformView = UIView
extension Stage: UIViewRepresentable {
    func makeUIView(context: Context) -> StageView { StageView(frame: .zero) }
    func updateUIView(_ v: StageView, context: Context) { v.show(scene) }
}
#endif
