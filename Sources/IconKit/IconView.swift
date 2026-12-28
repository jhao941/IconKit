import SwiftUI

/// An app icon, drawn from its `.icon` document as large as the view is.
///
///     IconView(url).frame(width: 60, height: 60)
///     IconView(url, appearance: .tintedDark, tint: .green.opacity(0.6))
///     IconView(url, light: turned ? .degrees(180) : .zero).animation(.smooth, value: turned)
///     IconView(url, generation: .ios26)
///     IconView(SymbolIcon("wifi", on: .blue))
///
/// It is drawn beside the main thread, and again only when something it shows changes. The document is taken as it was first read. Another
/// appearance fades in where the change is animated (`withAnimation`, `animation(_:value:)`), once it is drawn; else it is there at once.
public struct IconView: View, Animatable {
    /// What Clear and Tinted lie on.
    public enum Ground {
        /// The plate of one colour Icon Composer shows them on.
        case plate
        /// The system's Liquid Glass, over whatever is behind the view; the plate where there is none (before iOS 26 and macOS 26). It is always
        /// that of the system the app runs on, whatever the icon's `generation`: on iOS 27 use it only for icons in the look of iOS 27, on
        /// iOS 26 only for those in that of iOS 26. For the other look take `picture`.
        case glass
        /// Glass drawn by IconKit, over a picture that lies behind the view. Its rim is as wide as the system's icons have it, and the light
        /// turns it too. `filling`: the area the picture fills, as `scaledToFill` lays it, in a coordinate space the view is in. The icon can
        /// be moved over it and scaled, but not rotated.
        case picture(CGImage, filling: CGRect, in: CoordinateSpace = .global)
    }

    private let icon: Subject, appearance: Appearance?, tint: Color?, ground: Ground
    private var light: Double, line: Double
    public var animatableData: AnimatablePair<Double, Double> { get { .init(light, line) } set { light = newValue.first; line = newValue.second } }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    @Environment(\.allowedDynamicRange) private var range
    @State private var drawer = Drawer()
    /// The latest on our own glass: it stays as it is there while something else takes its place.
    @State private var latest: PaneScene?

    /// `appearance`: nil follows the app, Default or Dark. `generation`: the look of iOS 26 or the one since. `tint`: Tinted's colour, its
    /// opacity how strong it is. `light`: where the light comes from, clockwise from the top; nil: as that look has it. `matching`:
    /// drawn as on the Home Screen or as in Icon Composer, which differ in the light (iOS 26) and in the glass below Clear and Tinted
    /// (`.picture`). On the Home Screen of iOS 27 that has a thin dark line around it, which lies just outside the view and is strongest at the
    /// sides that the light doesn't face. `fillsShapes`: whether the shapes in SVG files are filled as iOS 26 does it, also those without a fill
    /// and those that can't be seen (see `IconDocument`); only in its look.
    public init(_ icon: URL, appearance: Appearance? = nil, generation: Generation = .ios27, matching place: IconPlace = .homeScreen, fillsShapes: Bool = false, tint: Color? = nil, light: Angle? = nil, on ground: Ground = .plate) {
        self.init(.file(icon, generation, generation == .ios26 ? place : .homeScreen, fillsShapes: fillsShapes && generation == .ios26), appearance, tint, light ?? .radians(generation.light(place)), ground, place)
    }
    /// An SF Symbol on a colour, as in Settings, whose light it always has. `matching` only makes a difference on IconKit's glass.
    public init(_ icon: SymbolIcon, appearance: Appearance? = nil, generation: Generation = .ios27, matching place: IconPlace = .homeScreen, tint: Color? = nil, light: Angle? = nil, on ground: Ground = .plate) {
        self.init(.symbol(icon, generation, generation == .ios26 ? place : .homeScreen), appearance, tint, light ?? .radians(generation.light(.iconComposer)), ground, place)
    }
    private init(_ icon: Subject, _ appearance: Appearance?, _ tint: Color?, _ light: Angle, _ ground: Ground, _ place: IconPlace) {
        self.icon = icon; self.appearance = appearance; self.tint = tint; self.light = light.radians; self.ground = ground; line = place == .homeScreen ? 1 : 0
    }

    @available(*, deprecated, message: "Use matching: .homeScreen, or .iconComposer for no line.")
    public init(_ icon: URL, appearance: Appearance? = nil, generation: Generation = .ios27, tint: Color? = nil, light: Angle? = nil, on ground: Ground = .plate, lineAroundGlass: Bool) {
        self.init(icon, appearance: appearance, generation: generation, matching: lineAroundGlass ? .homeScreen : .iconComposer, tint: tint, light: light, on: ground)
    }
    @available(*, deprecated, message: "Use matching: .homeScreen, or .iconComposer for no line.")
    public init(_ icon: SymbolIcon, appearance: Appearance? = nil, tint: Color? = nil, light: Angle = .zero, on ground: Ground = .plate, lineAroundGlass: Bool) {
        self.init(icon, appearance: appearance, matching: lineAroundGlass ? .homeScreen : .iconComposer, tint: tint, light: light, on: ground)
    }

    public var body: some View {
        GeometryReader { room in
            let side = min(room.size.width, room.size.height), wish = wish(side), pane = pane(wish, side, room), bare = drawer.faces.filter { $0.ground == .bare }
            ZStack {
                if !bare.isEmpty { OnGlass(faces: bare, side: side, tint: wish.tint, generation: icon.generation, appeared: drawer.appeared) { shown($0) }.transition(.identity) }
                ForEach(drawer.faces.filter { $0.ground != .bare }) { face in
                    Group {
                        if let picture = face.picture { shown(picture).onAppear { drawer.appeared(face.id) } }
                        else if let scene = scene(face, pane) { MovingPane(scene: scene, appeared: face.waits ? { drawer.appeared(face.id) } : nil) }
                    }
                    .opacity(face.opacity)
                    .transition(.identity)
                }
                ForEach(drawer.faces) { face in Coming(opacity: face.opacity) { drawer.isWhole(face.id) } }
            }
            .frame(width: side, height: side)
            .contentShape(Rectangle())
            .background { Watch(look: wish.look).transaction { [drawer] in drawer.animation = $0.animation } }
            .onChange(of: pane, initial: true) { _, pane in if let pane { latest = pane } }
            .onChange(of: wish, initial: true) { _, wish in drawer.want(wish) }
            .onAppear { drawer.want(wish) }
            .onDisappear { drawer.leave() }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// What a face on our own glass shows: where the icon is now, under the light as it is now.
    private func scene(_ face: Drawer.Face, _ now: PaneScene?) -> PaneScene? {
        guard var s = now ?? latest else { return nil }
        s.icon = face.icon; s.density = face.icon.density(scale); s.appearance = face.appearance; s.strength *= face.line
        return s
    }

    @ViewBuilder private func shown(_ picture: CGImage) -> some View {
        if #available(iOS 26, macOS 26, *), range != .standard, picture.bitsPerComponent > 8 { Bright(picture: picture, range: range == .constrainedHigh ? .constrainedHigh : .high).accessibilityHidden(true) }
        else { Image(decorative: picture, scale: 1).resizable() }
    }

    private func wish(_ side: Double) -> Wish {
        let look = appearance ?? (scheme == .dark ? .dark : .light)
        var on = Wish.Ground.own
        if look.isMono {   // (Default and Dark have a background of their own)
            switch ground {
            case .plate: break
            case .glass: if #available(iOS 26, macOS 26, *) { on = .bare }
            case .picture: on = .pane
            }
        }
        return Wish(icon: icon, points: icon.step(side), appearance: look, pixels: min(Int((side * scale).rounded()), 2048), scale: icon.density(scale), light: light, tint: color, ground: on)
    }

    /// nil: it isn't on our own glass, or there is no room for it.
    private func pane(_ w: Wish, _ side: Double, _ room: GeometryProxy) -> PaneScene? {
        guard case .picture(let picture, let area, let space) = ground, w.appearance.isMono || drawer.faces.count > 1, side > 0 else { return nil }
        let there = room.frame(in: space), k = there.width / room.size.width   // (scaled along with the view)
        return PaneScene(w, over: picture, filling: area, icon: CGRect(x: there.minX, y: there.minY, width: side * k, height: side * k), scale: scale, line: line, range: range ?? .high)
    }

    private var color: RGBA {
        guard let tint else { return Look.tint }
        var here = EnvironmentValues()
        here.colorScheme = scheme
        let c = tint.resolve(in: here)
        return RGBA(Double(c.red), Double(c.green), Double(c.blue), Double(c.opacity))
    }
}

/// Something that is animated along with another look, for `transaction` to tell how. (It isn't called for a view that nothing in changes.)
private struct Watch: View, Animatable {
    var look: Double
    var animatableData: Double { get { look } set { look = newValue } }
    var body: some View { Color.clear }
}

/// Tells when a face has come in, by what is on the screen. (The completion of an animation comes too early now and then.)
private struct Coming: View, Animatable {
    var opacity: Double
    let isWhole: () -> Void
    var animatableData: Double { get { opacity } set { opacity = newValue } }
    var body: some View { Color.clear.onChange(of: opacity >= 1, initial: true) { _, whole in if whole { isWhole() } } }
}

/// The icon alone on the system's glass, in one appearance or between several. What is half clear can't fade in over another: both would show
/// at once, and its highlights would be cut at white. So the pictures are mixed here, for each frame.
private struct OnGlass<Shown: View>: View, Animatable {
    let faces: [Drawer.Face], side: Double, tint: RGBA, generation: Generation, appeared: (Int) -> Void
    @ViewBuilder let shown: (CGImage) -> Shown
    var animatableData: Shares
    @State private var mixer = Mixer()

    init(faces: [Drawer.Face], side: Double, tint: RGBA, generation: Generation, appeared: @escaping (Int) -> Void, @ViewBuilder shown: @escaping (CGImage) -> Shown) {
        self.faces = faces; self.side = side; self.tint = tint; self.generation = generation; self.appeared = appeared; self.shown = shown
        animatableData = Shares(of: Dictionary(uniqueKeysWithValues: faces.map { ($0.id, $0.opacity) }))
    }
    var body: some View {
        ZStack {
            ForEach(plates, id: \.look) { plate in
                GlassPlate(side: side, appearance: plate.look, tint: tint, generation: generation)
                    .opacity(plate.opacity)
                    .transition(.identity)
            }
            ForEach(faces) { face in Color.clear.onAppear { appeared(face.id) } }
            if let picture = mixer.picture(faces, animatableData.of) { shown(picture) }
        }
    }

    /// A glass doesn't change its look step by step, so there is one for each look. The upper one shows the lower one too, through itself. How
    /// they come closest to a mix of both is measured: on macOS with the light one on top, and the other a little less clear than its share; on
    /// iOS with the dark one on top.
    private var plates: [(look: Appearance, opacity: Double)] {
        var left = 1.0, shares: [Appearance: Double] = [:]
        for f in faces.reversed() {
            let share = f.id == faces[0].id ? 1 : min(max(animatableData.of[f.id, default: 0], 0), 1)
            shares[f.appearance, default: 0] += left * share; left *= 1 - share
        }
        #if os(macOS)
        let darkOnTop = false, power = 0.75
        #else
        let darkOnTop = true, power = 1.0
        #endif
        let looks = Appearance.allCases.filter { shares[$0] != nil }, all = looks.filter { $0.isDark != darkOnTop } + looks.filter { $0.isDark == darkOnTop }
        return all.enumerated().map { i, look in (look, i == all.count - 1 ? shares[look]! : pow(shares[look]!, power)) }
    }
}

private extension Appearance { var isDark: Bool { self == .clearDark || self == .tintedDark } }

/// How much of each face there is, as SwiftUI animates it.
private struct Shares: VectorArithmetic {
    var of: [Int: Double] = [:]
    static var zero: Shares { Shares() }
    static func + (a: Self, b: Self) -> Self { Shares(of: a.of.merging(b.of, uniquingKeysWith: +)) }
    static func - (a: Self, b: Self) -> Self { Shares(of: a.of.merging(b.of.mapValues(-), uniquingKeysWith: +)) }
    static func == (a: Self, b: Self) -> Bool { a.of.allSatisfy { b.of[$0.key, default: 0] == $0.value } && b.of.allSatisfy { a.of[$0.key, default: 0] == $0.value } }
    mutating func scale(by k: Double) { of = of.mapValues { $0 * k } }
    var magnitudeSquared: Double { of.values.reduce(0) { $0 + $1 * $1 } }
}

@MainActor private final class Mixer {
    private var textures: [Int: (of: CGImage, texture: MTLTexture)] = [:]

    func picture(_ faces: [Drawer.Face], _ shares: [Int: Double]) -> CGImage? {
        // (What is whole hides those before it. The first lies on nothing.)
        let first = faces.lastIndex { shares[$0.id, default: 0] >= 1 } ?? 0, seen = faces[first...].filter { $0.id == faces[first].id || shares[$0.id, default: 0] > 0 }
        guard seen.count > 1, let pixels = seen.last?.picture?.width, let hand = PaneStore.shared.hand(pixels) else { if faces.count == 1 { textures = [:] }; return seen.first?.picture }
        let known = seen.compactMap { f -> (MTLTexture, Double)? in
            guard let picture = f.picture else { return nil }
            if textures[f.id]?.of !== picture { textures[f.id] = hand.texture(picture).map { (picture, $0) } }
            return textures[f.id].map { ($0.texture, min(shares[f.id, default: 0], 1)) }
        }
        guard known.count == seen.count else { return seen.last?.picture }
        return (try? hand.crossfade(known[0].0, known.dropFirst().map { ($0.0, $0.1) }, pixels: pixels)) ?? seen.last?.picture
    }
}

/// The system's glass in the icon's shape.
private struct GlassPlate: View {
    let side: Double, appearance: Appearance, tint: RGBA, generation: Generation

    var body: some View {
        if #available(iOS 26, macOS 26, *) {
            Color.clear.glassEffect(glass, in: RoundedRectangle(cornerRadius: side * Look.cornerRadius / IconDocument.canvas, style: .continuous))
                .environment(\.colorScheme, appearance.isDark ? .dark : .light)
        }
    }

    @available(iOS 26, macOS 26, *)
    private var glass: SwiftUI.Glass {
        if generation == .ios26, #unavailable(iOS 27, macOS 27) { return old }
        return switch appearance {
        case .tintedLight: .regular.tint(Color(.sRGB, red: tint.r, green: tint.g, blue: tint.b, opacity: tint.a))
        case .tintedDark: .regular.tint(.black.opacity(0.7))
        case .clearDark: .clear.tint(.black.opacity(0.4))
        default: .clear
        }
    }

    /// iOS 26's own glass is lighter than what its icons lie on. These come closest to that.
    @available(iOS 26, macOS 26, *)
    private var old: SwiftUI.Glass {
        let t = Look.plate(.tintedDark, tint: tint).1
        func deep(_ share: Double) -> Color { Color(.displayP3, red: Double(t.x) * share, green: Double(t.y) * share, blue: Double(t.z) * share) }
        return switch appearance {
        case .tintedLight: .clear.tint(deep(0.5).opacity(0.85))
        case .tintedDark: .clear.tint(deep(0.13).opacity(0.95))
        case .clearDark: .clear.tint(.black.opacity(0.8))
        default: .clear.tint(.black.opacity(0.28))
        }
    }
}

/// The picture with its highlights brighter than white, as the system shows its icons. (`Image` and `UIImageView` don't take ours for
/// HDR, whatever range they are allowed, and cut it at white. A layer shows it once told how bright it gets.)
@available(iOS 26, macOS 26, *)
private struct Bright {
    let picture: CGImage, range: CALayer.DynamicRange

    @MainActor func show(on layer: CALayer?) {
        guard let layer else { return }
        CATransaction.begin(); defer { CATransaction.commit() }
        CATransaction.setDisableActions(true)
        layer.preferredDynamicRange = range
        // (Generation 26's pictures don't say that they get brighter than white, see `IconRenderer`.)
        let picture = picture.contentHeadroom > 1 ? picture : CGImageCreateCopyWithContentHeadroom(Float(Look.oldHeadroom), picture) ?? picture
        layer.contentsHeadroom = CGFloat(picture.contentHeadroom)
        layer.toneMapMode = .never   // (where the screen has no room above white they are cut, the rest stays as it is)
        layer.contents = picture
    }
}
#if os(macOS)
@available(macOS 26, *)
extension Bright: NSViewRepresentable {
    final class Plain: NSView { override func hitTest(_ p: NSPoint) -> NSView? { nil } }
    func makeNSView(context: Context) -> Plain { let v = Plain(); v.layer = CALayer(); v.wantsLayer = true; return v }
    func updateNSView(_ v: Plain, context: Context) { show(on: v.layer) }
}
#else
@available(iOS 26, *)
extension Bright: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { let v = UIView(); v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: UIView, context: Context) { show(on: v.layer) }
}
#endif

/// What a view shows an icon of.
enum Subject: Hashable, Sendable {
    /// (The place only counts in generation 26. In 27 it changes nothing but the line, which is no part of the icon.)
    case file(URL, Generation = .ios27, IconPlace = .homeScreen, fillsShapes: Bool = false), symbol(SymbolIcon, Generation = .ios27, IconPlace = .homeScreen)

    /// The size it looks the same as at `side` points. nil: it doesn't go by that, or it is large.
    func step(_ side: Double) -> Double? {
        guard case .symbol(_, let look, _) = self, side < Look.symbolSteps[2] else { return nil }
        return Look.symbolSteps.dropLast().first { side <= $0 } ?? (look == .ios26 ? nil : Look.symbolSteps[2] - 1)
    }
    /// A point's pixels where the look goes by points (generation 26); 1 elsewhere, for one picture to serve all.
    func density(_ scale: Double) -> Double { generation == .ios26 ? scale : 1 }
    var generation: Generation { switch self { case .file(_, let look, _, _), .symbol(_, let look, _): look } }
    func document(_ appearance: Appearance, points: Double? = nil) throws -> IconDocument {
        switch self {
        case .file(let url, let look, let place, let fills): try IconDocument(contentsOf: url, appearance: appearance, generation: look, matching: place, fillsShapes: fills)
        case .symbol(let icon, let look, let place): IconDocument(icon, appearance: appearance, generation: look, matching: place, points: points)
        }
    }
}

/// Everything a picture depends on.
struct Wish: Hashable, Sendable {
    /// What it lies on: its own background or the plate, the system's glass (then its picture is the icon alone), or our own (which draws itself).
    enum Ground: Int, Sendable { case own, bare, pane }
    var icon: Subject, points: Double?, appearance: Appearance, pixels: Int
    /// See `Subject.density`.
    var scale: Double, light: Double, tint: RGBA, ground: Ground

    /// A number for how it looks, whatever icon it is.
    var look: Double { Double((Appearance.allCases.firstIndex(of: appearance) ?? 0) * 3 + ground.rawValue) }

    /// Whether the same parts serve both.
    func shares(_ o: Wish) -> Bool { icon == o.icon && points == o.points && appearance == o.appearance && pixels == o.pixels && scale == o.scale }
    func isResized(_ o: Wish) -> Bool { var same = o; same.pixels = pixels; return pixels != o.pixels && same == self }
}

/// Gets one view its pictures: always the newest it wants, leaving out those it has no time for.
@MainActor @Observable
final class Drawer {
    /// The icon in one appearance, on one ground.
    struct Face: Identifiable {
        let id: Int; var icon: Subject, appearance: Appearance, ground: Wish.Ground
        /// nil: on our own glass, which draws itself, or not drawn yet: the system's glass is there before the icon.
        var picture: CGImage?
        var opacity = 1.0
        /// How strong the dark line around our own glass is: two of them, one over the other, would be too dark.
        var line = 1.0
        /// It is to come in, but isn't on the screen yet.
        var waits = false
    }
    /// What the view shows, from the oldest to the newest: most of the time one. Another comes in over those before it, which stay until it is
    /// whole. Only the bare icon on the system's glass lies below the others, so it comes in as they go.
    var faces: [Face] { access(keyPath: \.faces); return all }
    @ObservationIgnored private var all: [Face] = []
    /// How the last change of the look was animated, until the new one is drawn.
    @ObservationIgnored var animation: Animation?
    @ObservationIgnored private var count = 0
    @ObservationIgnored private var wanted: Wish?
    @ObservationIgnored private var shown: Wish?
    @ObservationIgnored private var works = false
    @ObservationIgnored private var job: Store.Job?
    /// Kept while the icon moves.
    @ObservationIgnored private var parts: Store.Kept?
    @ObservationIgnored private var rest: Task<Void, Never>?

    func want(_ wish: Wish) {
        guard wish.pixels > 0, wish != wanted else { return }
        wanted = wish
        if wish.ground == .bare, all.isEmpty { change { $0 = [self.face(wish, nil)] } }
        if wish.ground == .pane { shown = nil; parts = nil; if let job { Store.shared.drop(job) }; return take(wish, nil) }
        guard !works, wish != shown else { return }
        if let p = Store.shared.known(wish) { take(wish, p); shown = wish; return }   // (at once: a view that appears is never empty)
        rest?.cancel(); rest = nil
        works = true
        Task {
            while let next = wanted, next != shown, next.ground != .pane {
                if let p = Store.shared.known(next) { take(next, p); shown = next; break }
                // While it is being resized the picture at hand is stretched.
                if let shown, !all.isEmpty, next.isResized(shown) {
                    try? await Task.sleep(for: .milliseconds(80))
                    if wanted != next { continue }
                }
                let moves = shown.map(next.shares) ?? false
                if !moves { parts = nil }
                let job = Store.Job(next, moves: moves, isEmpty: !all.contains { $0.picture != nil || $0.ground == .pane }, parts)
                self.job = job
                let made = await Store.shared.draw(job)
                self.job = nil
                if job.isDropped { continue }
                if let wanted, wanted.look != next.look { parts = nil; continue }   // (it would come in only to go again)
                parts = wanted == nil ? nil : job.parts; shown = next
                if let made { take(next, made) }
            }
            works = false
            guard parts != nil else { return }
            rest = Task { if (try? await Task.sleep(for: .seconds(1))) != nil { parts = nil } }
        }
    }

    /// The faces change first, and SwiftUI hears of it after: it may run at once what waits for a change of the view, and that
    /// must find them as they are now.
    private func change(_ how: (inout [Face]) -> Void) { how(&all); withMutation(keyPath: \.faces) {} }

    /// The view shows this from now on: in place of the last if it looks the same or there is nothing to fade, else as a face of its own.
    private func take(_ w: Wish, _ picture: CGImage?) {
        if let last = all.last, last.picture == nil, picture == nil, last.icon == w.icon, last.appearance == w.appearance, last.ground == w.ground { return }
        change { faces in
            func isSame(_ f: Face) -> Bool { f.appearance == w.appearance && f.ground == w.ground }
            faces.removeAll { $0.waits && !isSame($0) }   // (what it shows may be on its way to the screen already)
            var new = face(w, picture)
            guard let last = faces.last else { return faces = [new] }
            if isSame(last) || (animation == nil && last.ground == w.ground && faces.count == 1) {
                let i = faces.count - 1
                faces[i].icon = w.icon; faces[i].appearance = w.appearance; faces[i].picture = picture
            } else {
                new.opacity = 0; new.waits = true
                faces.append(new)
            }
        }
    }
    private func face(_ w: Wish, _ picture: CGImage?) -> Face { count += 1; return Face(id: count, icon: w.icon, appearance: w.appearance, ground: w.ground, picture: picture) }

    /// A face is on the screen, still clear or below the others: now it comes in.
    func appeared(_ id: Int) {
        guard all.contains(where: { $0.id == id && $0.waits }) else { return }
        withAnimation(animation) {
            change { faces in
                guard let i = faces.firstIndex(where: { $0.id == id }) else { return }
                faces[i].waits = false; faces[i].opacity = 1
                for k in 0..<i { faces[k].line = 0; if faces[i].ground == .bare, faces[k].ground != .bare { faces[k].opacity = 0 } }
            }
        }
        animation = nil
    }
    /// A face has come in: nothing before it is seen any more.
    func isWhole(_ id: Int) { if let i = all.firstIndex(where: { $0.id == id }), i > 0, !all[i].waits { change { $0.removeFirst(i) } } }

    /// The view is gone from the screen: whatever it waits for would only keep the others waiting.
    func leave() {
        wanted = nil
        parts = nil
        animation = nil
        if all.count > 1 { change { faces in faces.removeAll(where: \.waits); if faces.count > 1 { faces.removeFirst(faces.count - 1); faces[0].opacity = 1 } } }
        if let job { Store.shared.drop(job) }
    }
}

/// Draws for all views, a few pictures side by side, beside the main thread.
final class Store: @unchecked Sendable {
    static let shared = Store()

    /// A picture a view waits for.
    final class Job: @unchecked Sendable {   // (all that changes is guarded by the store's lock until it is done)
        let wish: Wish, moves: Bool, isEmpty: Bool
        fileprivate(set) var parts: Kept?, isDropped = false
        fileprivate var done: ((CGImage?) -> Void)?
        /// `moves`: with the parts to draw the next with. `isEmpty`: the view shows nothing yet.
        init(_ w: Wish, moves: Bool, isEmpty: Bool = true, _ parts: Kept? = nil) { wish = w; self.moves = moves; self.isEmpty = isEmpty; self.parts = parts }
    }
    /// The parts of an icon that moves, and what they take together.
    final class Kept: Sendable {
        let parts: IconRenderer.Prepared
        private let size: Int
        private static let lock = NSLock()
        nonisolated(unsafe) private static var sum = 0
        static var hasRoom: Bool { lock.withLock { sum } < 192 << 20 }
        init(_ p: IconRenderer.Prepared) { parts = p; let size = p.size; self.size = size; Self.lock.withLock { Self.sum += size } }
        deinit { let size = size; Self.lock.withLock { Self.sum -= size } }
    }

    private let lock = NSLock(), queue = DispatchQueue(label: "IconKit", qos: .userInitiated, attributes: .concurrent)
    private let others: OperationQueue = { let q = OperationQueue(); q.qualityOfService = .userInitiated; q.maxConcurrentOperationCount = 2; return q }()
    private let hands = min(max(ProcessInfo.processInfo.activeProcessorCount / 2, 1), 4)
    private var waiting: [Job] = [], idle: [IconRenderer] = [], busy = 0, count = 0   // (under the lock)
    static let first = try? IconRenderer()
    private let pictures: NSCache<Key, CGImage> = { let c = NSCache<Key, CGImage>(); c.totalCostLimit = 64 << 20; return c }()

    private final class Key: NSObject {
        let wish: Wish
        init(_ w: Wish) { wish = w }
        override var hash: Int { wish.hashValue }
        override func isEqual(_ o: Any?) -> Bool { (o as? Key)?.wish == wish }
    }

    func known(_ w: Wish) -> CGImage? { pictures.object(forKey: Key(w)) }

    func draw(_ job: Job) async -> CGImage? {
        await withCheckedContinuation { c in
            let starts = lock.withLock { () -> Bool in
                job.done = { c.resume(returning: $0) }
                waiting.append(job)
                guard busy < hands else { return false }
                busy += 1
                return true
            }
            if starts { queue.async { [self] in work() } }
        }
    }

    /// No longer needed, unless it is being drawn already.
    func drop(_ job: Job) {
        let was = lock.withLock { () -> Bool in
            guard let i = waiting.firstIndex(where: { $0 === job }) else { return false }
            waiting.remove(at: i)
            job.isDropped = true
            return true
        }
        if was { job.done?(nil) }
    }

    /// The newest view that is still empty, as those that came before it may be on their way out; then, in turn, those with a picture
    /// that changes. (The newest of these would always be the same few.)
    private func next() -> Job? {
        lock.withLock {
            if let i = waiting.lastIndex(where: \.isEmpty) { return waiting.remove(at: i) }
            if !waiting.isEmpty { return waiting.removeFirst() }
            busy -= 1
            tidy()
            return nil
        }
    }

    /// Nothing to draw for a second: the memory isn't needed. (Under the lock.)
    private func tidy() {
        count += 1
        let now = count
        queue.asyncAfter(deadline: .now() + 1) { [self] in lock.withLock { if count == now, busy == 0 { idle.forEach { $0.clear() } } } }
    }

    /// Anything else that takes a renderer, `pixels` a side if that matters. nil: it failed.
    func make<T>(_ pixels: Int?, _ make: @escaping (IconRenderer) throws -> T) async -> T? {
        await withCheckedContinuation { c in
            others.addOperation { [self] in
                nonisolated(unsafe) let made: T? = autoreleasepool {
                    guard let r = renderer(pixels ?? 0) else { return nil }
                    defer { lock.withLock { idle.append(r); tidy() } }
                    return try? make(r)
                }
                c.resume(returning: made)
            }
        }
    }

    private func work() {
        while let job = next() {
            job.done?(autoreleasepool {
                let w = job.wish
                if !job.moves, let p = known(w) { return p }   // (another view had it drawn meanwhile)
                guard let r = renderer(w.pixels) else { return nil }
                defer { lock.withLock { idle.append(r) } }
                return try? picture(w, job, r)
            })
        }
    }

    private func picture(_ w: Wish, _ job: Job, _ r: IconRenderer) throws -> CGImage {
        let behind: IconRenderer.Behind = w.ground == .bare ? .nothing : .plate
        func document() throws -> IconDocument { try w.icon.document(w.appearance, points: w.points) }
        // (Many icons that move at once: some are drawn whole each time, or their parts would take hundreds of megabytes.)
        if job.moves, job.parts != nil || Kept.hasRoom {
            let kept = try job.parts ?? Kept(r.prepare(document(), pixels: w.pixels, scale: w.scale))
            job.parts = kept
            return try r.render(kept.parts, light: w.light, tint: w.tint, behind: behind)
        }
        let made = try r.render(document(), pixels: w.pixels, scale: w.scale, light: w.light, tint: w.tint, behind: behind)
        if !job.moves { pictures.setObject(made, forKey: Key(w), cost: made.bytesPerRow * made.height) }
        return made
    }

    /// One that isn't drawing, best with textures of that size at hand.
    private func renderer(_ n: Int) -> IconRenderer? {
        let r = lock.withLock { (idle.lastIndex { $0.n == n } ?? idle.indices.last).map { idle.remove(at: $0) } }
        return r ?? Self.first.map(IconRenderer.init(like:))
    }
}
