import Metal
import QuartzCore
import SwiftUI

/// What a pane shows: an icon on glass over a photo.
struct PaneScene: Equatable {
    var icon: Subject, points: Double?, appearance: Appearance, pixels: Int, density: Double, light: Double, tint: RGBA   // (density: as `Wish.scale`)
    /// The photo, how many pixels wide and high it is on the screen, and where the icon lies on it, in shares of it.
    var photo: CGImage, shown: SIMD2<Int>, place: CGRect
    /// The dark line around it: how wide it is, as a share of the icon's side, and how strong from 0 to 1.
    var line: Double, strength: Double
    /// Whether highlights may be brighter than white, and how much.
    var range: Image.DynamicRange

    static func == (a: Self, b: Self) -> Bool {
        a.icon == b.icon && a.points == b.points && a.appearance == b.appearance && a.pixels == b.pixels && a.density == b.density && a.light == b.light && a.tint == b.tint
            && a.photo === b.photo && a.shown == b.shown && a.place == b.place && a.line == b.line && a.strength == b.strength && a.range == b.range
    }

    /// `photo` fills `area` as `scaledToFill` lays it; `icon`: the icon's frame there, `scale`: a point's pixels. nil: there is nothing to see.
    /// `line`: how strong the line is.
    init?(_ w: Wish, over photo: CGImage, filling area: CGRect, icon at: CGRect, scale: Double, line strength: Double, range: Image.DynamicRange) {
        let k = max(area.width / Double(photo.width), area.height / Double(photo.height)), size = CGSize(width: Double(photo.width) * k, height: Double(photo.height) * k)
        guard w.pixels > 0, k > 0, k.isFinite, at.width > 0 else { return nil }
        icon = w.icon; points = w.points; appearance = w.appearance; pixels = w.pixels; density = w.scale; light = w.light; tint = w.tint; self.photo = photo; self.range = range
        line = Look.line * scale / Double(w.pixels); self.strength = strength
        place = CGRect(x: (at.minX - area.midX) / size.width + 0.5, y: (at.minY - area.midY) / size.height + 0.5, width: at.width / size.width, height: at.height / size.height)
        // (No more pixels than the photo has, or a texture can.)
        let fit = min(1, scale * k, 8192 / Double(max(photo.width, photo.height)))
        shown = SIMD2(max(Int((Double(photo.width) * fit).rounded()), 1), max(Int((Double(photo.height) * fit).rounded()), 1))
    }
}

/// Draws just before Core Animation takes the changes to the screen, once for all of them: of two pictures shown at the same time, only the
/// first would be seen, and SwiftUI may tell of a new light before it does of another icon.
private final class PaneLayer: CAMetalLayer {
    var draw: (@MainActor () -> Void)?
    override func display() { MainActor.assumeIsolated { draw?() } }
}

/// The view behind it: a Metal layer, drawn as SwiftUI moves it, so that what its glass shows never lags behind. The layer reaches a
/// little past the view, as the dark line lies around the icon.
@MainActor final class PaneView: PlatformView {
    private let metal = PaneLayer()
    private var scene: PaneScene?
    private var icon: (key: PaneStore.Icon, flat: IconRenderer.Flat)?, photo: (key: PaneStore.Photo, texture: MTLTexture)?
    /// While the light turns: what the icon is lit anew from.
    private var parts: Store.Kept?, rest: Task<Void, Never>?
    private var getsIcon = false, getsPhoto = false, isEmpty = true
    /// How far the layer reaches past the view on each side, as a share of the view.
    private var reach = 0.0
    /// Told once there is something to see.
    var appeared: (() -> Void)? { didSet { tell() } }

    func show(_ s: PaneScene) {
        guard s != scene else { return }
        let turned = s.light != scene?.light
        scene = s
        // Draws with what is at hand, and gets what is missing.
        let wanted = PaneStore.Icon(s), seen = PaneStore.Photo(s)
        if icon?.key.shape != wanted.shape { parts = nil }
        if icon?.key != wanted, let known = PaneStore.shared.known(wanted) { icon = (wanted, known) }
        if photo?.key != seen, let known = PaneStore.shared.known(seen) { photo = (seen, known) }
        metal.setNeedsDisplay()
        if parts != nil { if turned { settle() } } else if icon?.key != wanted, !getsIcon { getIcon() }
        if photo?.key != seen, !getsPhoto { getPhoto() }
    }

    private func getIcon() {
        getsIcon = true
        Task {
            while let scene, parts == nil {
                let wanted = PaneStore.Icon(scene)
                guard icon?.key != wanted else { break }
                let (flat, parts) = await PaneStore.shared.make(wanted, turns: icon?.key.shape == wanted.shape)
                guard let flat, let now = self.scene.map(PaneStore.Icon.init) else { break }
                if icon?.key != now { icon = (wanted, flat) }
                if now.shape == wanted.shape { self.parts = parts }
                metal.setNeedsDisplay()
            }
            getsIcon = false
            if parts != nil { settle() }
        }
    }

    /// Once the light has been still for a second the parts are only in the way.
    private func settle() {
        rest?.cancel()
        rest = Task {
            guard (try? await Task.sleep(for: .seconds(1))) != nil, let wanted = scene.map(PaneStore.Icon.init) else { return }
            if icon?.key != wanted {
                guard let flat = await PaneStore.shared.make(wanted, turns: false).0, !Task.isCancelled, scene.map(PaneStore.Icon.init) == wanted else { return }
                icon = (wanted, flat)
            }
            parts = nil
        }
    }

    private func getPhoto() {
        getsPhoto = true
        Task {
            while let scene {
                let wanted = PaneStore.Photo(scene)
                guard photo?.key != wanted else { break }
                // While the window is being resized the one at hand is stretched.
                if photo?.key.image === wanted.image {
                    try? await Task.sleep(for: .milliseconds(120))
                    if self.scene.map(PaneStore.Photo.init) != wanted { continue }
                }
                guard let made = await PaneStore.shared.make(wanted) else { break }
                photo = (wanted, made)
                metal.setNeedsDisplay()
            }
            getsPhoto = false
        }
    }

    private func draw() {
        guard let scene, let flat = icon?.flat, let photo = photo?.texture, let hand = PaneStore.shared.hand(flat.pixels) else { return }
        let line = IconRenderer.Outline(width: scene.line * Double(flat.pixels), strength: flat.document.generation == .ios26 ? 0 : scene.strength)   // (iOS 26 has none)
        let side = flat.pixels + 2 * line.reach, size = CGSize(width: side, height: side)
        if metal.device == nil { metal.device = hand.device }
        if metal.drawableSize != size { metal.drawableSize = size }
        if reach != Double(line.reach) / Double(flat.pixels) { reach = Double(line.reach) / Double(flat.pixels); fit() }
        if #available(iOS 26, macOS 26, *) {
            let range: CALayer.DynamicRange = !flat.document.highDynamicRange ? .standard : scene.range == .high ? .high : scene.range == .constrainedHigh ? .constrainedHigh : .standard
            if metal.preferredDynamicRange != range { metal.preferredDynamicRange = range }
            let brightest = flat.document.generation == .ios26 ? Look.oldHeadroom : 1.2
            if metal.contentsHeadroom != brightest { metal.contentsHeadroom = brightest }
        }
        guard let screen = metal.nextDrawable() else { return }
        let whole = SIMD2(Double(photo.width), Double(photo.height)), from = SIMD2(scene.place.minX, scene.place.minY) * whole, step = SIMD2(scene.place.width, scene.place.height) * whole / Double(flat.pixels)
        guard (try? hand.show(flat, parts?.parts, light: scene.light, tint: scene.tint, over: photo, .init(from: SIMD2<Float>(from), step: SIMD2<Float>(step)), line: line, on: screen)) != nil else { return }
        isEmpty = false
        tell()
    }

    private func tell() { if !isEmpty, let appeared { Task { appeared() } } }   // (not while SwiftUI updates its views)

    private func start() {
        metal.pixelFormat = .rgba16Float; metal.framebufferOnly = false; metal.isOpaque = false
        metal.colorspace = Colors.extendedP3
        metal.presentsWithTransaction = true
        metal.draw = { [weak self] in self?.draw() }
        if #available(iOS 26, macOS 26, *) { metal.contentsHeadroom = 1.2; metal.toneMapMode = .never }   // (as `Bright`)
    }

    private func fit() {
        CATransaction.begin(); defer { CATransaction.commit() }
        CATransaction.setDisableActions(true)
        metal.frame = bounds.insetBy(dx: -reach * bounds.width, dy: -reach * bounds.height)
    }

    #if os(macOS)
    override init(frame: NSRect) { super.init(frame: frame); layer = CALayer(); wantsLayer = true; layer?.addSublayer(metal); start() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); fit() }
    #else
    override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; layer.addSublayer(metal); start() }
    override func layoutSubviews() { super.layoutSubviews(); fit() }
    #endif
    required init?(coder: NSCoder) { nil }
}

/// The pane in a view that moves. As an animation begins SwiftUI says at once that the view is where it will end; so the place on the
/// photo, in its pixels, goes through the same animation. So does the dark line around it.
struct MovingPane: View, Animatable {
    var scene: PaneScene
    let appeared: (() -> Void)?

    var animatableData: AnimatablePair<AnimatablePair<CGPoint.AnimatableData, CGSize.AnimatableData>, Double> {
        get {
            let p = scene.place, w = Double(scene.shown.x), h = Double(scene.shown.y)
            return .init(.init(CGPoint(x: p.minX * w, y: p.minY * h).animatableData, CGSize(width: p.width * w, height: p.height * h).animatableData), scene.strength)
        }
        set {
            let w = Double(scene.shown.x), h = Double(scene.shown.y); var p = CGPoint.zero, s = CGSize.zero
            p.animatableData = newValue.first.first; s.animatableData = newValue.first.second
            scene.place = CGRect(x: p.x / w, y: p.y / h, width: s.width / w, height: s.height / h)
            scene.strength = min(max(newValue.second, 0), 1)   // (a spring goes beyond)
        }
    }

    var body: some View { Pane(scene: scene, appeared: appeared) }
}

struct Pane { let scene: PaneScene, appeared: (() -> Void)? }
#if os(macOS)
extension Pane: NSViewRepresentable {
    func makeNSView(context: Context) -> PaneView { PaneView(frame: .zero) }
    func updateNSView(_ v: PaneView, context: Context) { v.show(scene); v.appeared = appeared }
}
#else
extension Pane: UIViewRepresentable {
    func makeUIView(context: Context) -> PaneView { PaneView(frame: .zero) }
    func updateUIView(_ v: PaneView, context: Context) { v.show(scene); v.appeared = appeared }
}
#endif

/// Makes what panes are drawn from, beside the main thread, and keeps some of it: many icons lie on the same photo, and a list shows the same icons again.
@MainActor final class PaneStore {
    static let shared = PaneStore()

    /// An icon without its place, tint and glass.
    struct Icon: Hashable, Sendable {
        /// What it is, whatever its light.
        struct Shape: Hashable, Sendable { var icon: Subject, points: Double?, appearance: Appearance, pixels: Int, density: Double }
        var shape: Shape, light: Double
        init(_ s: PaneScene) { shape = Shape(icon: s.icon, points: s.points, appearance: s.appearance, pixels: s.pixels, density: s.density); light = s.light }
    }
    struct Photo: Hashable, @unchecked Sendable {
        let image: CGImage, size: SIMD2<Int>
        init(_ s: PaneScene) { image = s.photo; size = s.shown }
        static func == (a: Self, b: Self) -> Bool { a.image === b.image && a.size == b.size }
        func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(image)); h.combine(size) }
    }
    private final class Key<T: Hashable>: NSObject {
        let of: T
        init(_ t: T) { of = t }
        override var hash: Int { of.hashValue }
        override func isEqual(_ o: Any?) -> Bool { (o as? Key<T>)?.of == of }
    }

    private let icons = NSCache<Key<Icon>, IconRenderer.Flat>(), photos = NSCache<Key<Photo>, AnyObject>()
    private var making: [Photo: Task<MTLTexture?, Never>] = [:]
    private init() { icons.totalCostLimit = 64 << 20; photos.totalCostLimit = 64 << 20 }

    /// The renderers that draw on the main thread, one for each size, until nothing moves for a second.
    private var hands: [Int: IconRenderer] = [:], rest: Task<Void, Never>?
    func hand(_ pixels: Int) -> IconRenderer? {
        if rest == nil {
            rest = Task {
                var seen = -1
                while seen != draws { seen = draws; try? await Task.sleep(for: .seconds(1)) }
                hands = [:]; rest = nil
            }
        }
        draws += 1
        if let h = hands[pixels] { return h }
        hands[pixels] = Store.first.map(IconRenderer.init(like:))
        return hands[pixels]
    }
    private var draws = 0

    func known(_ i: Icon) -> IconRenderer.Flat? { icons.object(forKey: Key(i)) }
    func known(_ p: Photo) -> MTLTexture? { photos.object(forKey: Key(p)) as? MTLTexture }

    /// `turns`: with the parts to light it anew, unless those of other icons fill the memory already.
    func make(_ i: Icon, turns: Bool) async -> (IconRenderer.Flat?, Store.Kept?) {
        let s = i.shape, made = await Store.shared.make(s.pixels) { r -> (IconRenderer.Flat, Store.Kept?) in
            let doc = try s.icon.document(s.appearance, points: s.points)
            let parts = turns && Store.Kept.hasRoom ? Store.Kept(try r.prepare(doc, pixels: s.pixels, scale: s.density)) : nil
            return (try r.flat(doc, parts?.parts, pixels: s.pixels, scale: s.density, light: i.light), parts)
        }
        guard let (flat, parts) = made else { return (nil, nil) }
        if !turns { icons.setObject(flat, forKey: Key(i), cost: flat.size) }
        return (flat, parts)
    }

    func make(_ p: Photo) async -> MTLTexture? {
        if let known = known(p) { return known }
        let task = making[p] ?? Task { await Store.shared.make(nil) { r in try IconRenderer.photo(p.image, width: p.size.x, height: p.size.y, on: r.device) ?? { throw IconRenderer.Failure.noMemory }() } }
        making[p] = task
        let made = await task.value
        making[p] = nil
        if let made { photos.setObject(made, forKey: Key(p), cost: made.allocatedSize) }
        return made
    }
}
